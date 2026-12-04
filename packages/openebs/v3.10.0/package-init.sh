#!/usr/bin/env bash
set -euo pipefail

# The image is rootfs-typed, so this hook runs on every host. The host behind
# sealos.hub seeds the bundled images into the shared registry, and only the
# first control-plane node (by name) touches the API server so multi-master
# clusters never run Helm concurrently.
#
# Storage mode is selected with environment variables:
#   OPENEBS_LVM_VG_NAME          LVM volume group used by the fixed StorageClasses
#                                openebs-backup and openebs-vg-lvm (the default
#                                class). Empty (default) installs the hostpath
#                                localpv provisioner with openebs-hostpath as
#                                the default class instead.
#   OPENEBS_LVM_VOLUME_GROUPS    Extra LVM StorageClasses as a comma separated
#                                list of <storageClassName>:<volumeGroup>.
#                                Requires OPENEBS_LVM_VG_NAME.
#   OPENEBS_STORAGE_PREFIX       Host directory used by the hostpath classes.
#   OPENEBS_NFS_CSI              Set to "false" to skip the csi-driver-nfs release.
#   HELM_OPTS                    Extra arguments appended to both Helm commands.
#
# The CSI snapshot CRDs are shared with other components (KubeBlocks installs
# them too). They are created from manifests/ only when missing and marked as
# package-created, never owned by a Helm release, so install order does not
# matter and the clean hook removes only the ones created here.

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
chart_dir=${rootfs}/charts/openebs
nfs_chart_dir=${rootfs}/charts/csi-driver-nfs
values_file=${rootfs}/values/openebs-values.yaml
nfs_values_file=${rootfs}/values/csi-driver-nfs-values.yaml
snapshot_crds_file=${rootfs}/manifests/crd-csi-snapshot.yaml
registry_domain=${registryDomain:-sealos.hub}
registry_data=${registryData:-/var/lib/registry}
namespace=${OPENEBS_NAMESPACE:-openebs}
storage_prefix=${OPENEBS_STORAGE_PREFIX:-/data/openebs}
lvm_vg_name=${OPENEBS_LVM_VG_NAME:-}
lvm_volume_groups=${OPENEBS_LVM_VOLUME_GROUPS:-}
nfs_csi=${OPENEBS_NFS_CSI:-true}
sc_label=openebs.sealos.io/package
timeout=${OPENEBS_TIMEOUT:-10m}

fail() {
  echo "openebs: $*" >&2
  exit 1
}

seed_registry() {
  local source="${package_dir}/payload/registry/docker"
  [ -d "${source}" ] || return 0
  install -d "${registry_data}/docker"
  cp -a "${source}/." "${registry_data}/docker/"
  systemctl try-restart registry.service >/dev/null 2>&1 || true
}

# sealos.hub always points at the node that serves the shared registry.
is_registry_host() {
  local ip
  ip=$(getent hosts "${registry_domain}" 2>/dev/null | awk '{print $1; exit}') || true
  [ -n "${ip}" ] || return 1
  ip -o addr show 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | grep -qx "${ip}"
}

# Every master computes the same control-plane leader: the first node name in
# sort order. Only that node is allowed to change cluster state.
is_cluster_leader() {
  command -v kubectl >/dev/null 2>&1 || return 1
  local leader
  leader=$(kubectl --request-timeout=20s get nodes \
    --selector node-role.kubernetes.io/control-plane \
    --no-headers -o custom-columns=:metadata.name 2>/dev/null | sort | head -n 1) || true
  [ -n "${leader}" ] && [ "${leader}" = "$(hostname | tr 'A-Z' 'a-z')" ]
}

valid_object_name() {
  printf '%s' "$1" | grep -Eq '^[a-z0-9]([-a-z0-9]*[a-z0-9])?$'
}

valid_vg_name() {
  printf '%s' "$1" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9_.+-]*$'
}

# StorageClasses created here carry a label so package-clean.sh can remove
# exactly the ones it created, whatever names the extra LVM classes have.
# A StorageClass provisioner is immutable. A class this package created in the
# other storage mode is replaced so the hook can switch modes; a foreign class
# with the same name is left alone and reported.
prepare_storage_class() {
  local name=$1 provisioner=$2 existing
  existing=$(kubectl get storageclass "${name}" \
    -o jsonpath='{.provisioner}{" "}{.metadata.labels.openebs\.sealos\.io/package}' 2>/dev/null) || return 0
  [ -n "${existing}" ] || return 0
  [ "${existing}" = "${provisioner} openebs" ] && return 0
  case "${existing}" in
    *" openebs") kubectl delete storageclass "${name}" >/dev/null ;;
    *) fail "StorageClass ${name} exists but is not managed by this package (${existing% *})" ;;
  esac
}

# LVM classes left behind by a previous LVM-mode install would stay default
# next to openebs-hostpath while their driver is disabled.
remove_lvm_classes() {
  kubectl get storageclass --selector "${sc_label}=openebs" \
    -o jsonpath='{range .items[?(@.provisioner=="local.csi.openebs.io")]}{.metadata.name}{"\n"}{end}' 2>/dev/null \
    | while IFS= read -r name; do
        [ -n "${name}" ] && kubectl delete storageclass "${name}" >/dev/null
      done
}

apply_hostpath_backup_class() {
  kubectl apply -f - >/dev/null <<EOF2
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: openebs-backup
  labels:
    ${sc_label}: openebs
  annotations:
    cas.openebs.io/config: |
      - name: StorageType
        value: "hostpath"
      - name: BasePath
        value: "${storage_prefix}/backup"
provisioner: openebs.io/local
reclaimPolicy: Delete
volumeBindingMode: WaitForFirstConsumer
EOF2
}

# Helm installs a chart's crds/ directory only on a fresh install. Switching
# an existing install from hostpath to LVM mode is an upgrade, so the LVM
# CRDs are created here when missing; like Helm, the clean hook keeps them.
ensure_lvm_crds() {
  local crd_dir="${chart_dir}/charts/lvm-localpv/crds"
  if kubectl get crd lvmvolumes.local.openebs.io >/dev/null 2>&1; then
    return 0
  fi
  [ -d "${crd_dir}" ] || fail "lvm-localpv CRDs are missing from the package rootfs"
  kubectl create --filename "${crd_dir}/" >/dev/null
  kubectl wait --for=condition=Established --timeout=180s --filename "${crd_dir}/"
}

ensure_snapshot_crds() {
  [ -f "${snapshot_crds_file}" ] || fail "CSI snapshot CRDs are missing from the package rootfs"
  if kubectl get crd volumesnapshots.snapshot.storage.k8s.io >/dev/null 2>&1; then
    return 0
  fi
  kubectl create --filename "${snapshot_crds_file}" >/dev/null
  kubectl annotate crd volumesnapshots.snapshot.storage.k8s.io \
    volumesnapshotclasses.snapshot.storage.k8s.io volumesnapshotcontents.snapshot.storage.k8s.io \
    "${sc_label}=openebs" >/dev/null
  kubectl wait --for=condition=Established --timeout=180s --filename "${snapshot_crds_file}"
}

apply_lvm_class() {
  local name=$1 vg_name=$2 is_default=$3
  {
    cat <<EOF2
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: ${name}
  labels:
    ${sc_label}: openebs
EOF2
    if [ "${is_default}" = "true" ]; then
      cat <<EOF2
  annotations:
    storageclass.kubernetes.io/is-default-class: "true"
EOF2
    fi
    cat <<EOF2
parameters:
  shared: "yes"
  storage: lvm
  volgroup: "${vg_name}"
provisioner: local.csi.openebs.io
reclaimPolicy: Delete
volumeBindingMode: WaitForFirstConsumer
EOF2
  } | kubectl apply -f - >/dev/null
}

if [ -z "${KUBECONFIG:-}" ]; then
  if [ -f /root/.kube/config ]; then
    KUBECONFIG=/root/.kube/config
  elif [ -f /etc/kubernetes/admin.conf ]; then
    KUBECONFIG=/etc/kubernetes/admin.conf
  fi
fi
export KUBECONFIG

if is_registry_host; then
  seed_registry
fi

if ! is_cluster_leader; then
  echo "openebs: $(hostname) does not seed cluster resources"
  exit 0
fi

[ -f "${chart_dir}/Chart.yaml" ] || fail "OpenEBS chart is missing from the package rootfs"
[ -f "${values_file}" ] || fail "OpenEBS values file is missing from the package rootfs"
command -v helm >/dev/null 2>&1 || fail "helm is required (provided by the cilium package)"
printf '%s' "${storage_prefix}" | grep -Eq '^/[A-Za-z0-9._/-]+$' \
  || fail "OPENEBS_STORAGE_PREFIX must be an absolute path made of letters, digits, '.', '_', '-' and '/'"

# Extra LVM classes: "class:vg,class:vg". Reserved names and duplicates are
# rejected the same way the sealos-pro cluster image does.
extra_sc_names=()
extra_vg_names=()
if [ -n "${lvm_volume_groups}" ]; then
  [ -n "${lvm_vg_name}" ] || fail "OPENEBS_LVM_VG_NAME is required when OPENEBS_LVM_VOLUME_GROUPS is set"
  IFS=',' read -ra groups <<<"${lvm_volume_groups}"
  for entry in "${groups[@]}"; do
    sc_name=${entry%%:*}
    vg_name=${entry#*:}
    [ -n "${sc_name}" ] && [ -n "${vg_name}" ] && [ "${sc_name}" != "${entry}" ] \
      || fail "OPENEBS_LVM_VOLUME_GROUPS entries must look like <storageClassName>:<volumeGroup> (${entry})"
    valid_object_name "${sc_name}" || fail "invalid StorageClass name in OPENEBS_LVM_VOLUME_GROUPS: ${sc_name}"
    valid_vg_name "${vg_name}" || fail "invalid volume group name in OPENEBS_LVM_VOLUME_GROUPS: ${vg_name}"
    case "${sc_name}" in
      openebs-backup|openebs-vg-lvm) fail "OPENEBS_LVM_VOLUME_GROUPS cannot use the fixed StorageClass name ${sc_name}" ;;
    esac
    for seen in "${extra_sc_names[@]}"; do
      [ "${seen}" != "${sc_name}" ] || fail "duplicate StorageClass name in OPENEBS_LVM_VOLUME_GROUPS: ${sc_name}"
    done
    extra_sc_names+=("${sc_name}")
    extra_vg_names+=("${vg_name}")
  done
fi

helm_extra_args=()
if [ -n "${HELM_OPTS:-}" ]; then
  read -ra helm_extra_args <<<"${HELM_OPTS}"
fi

# Image references keep their upstream registries; image-cri-shim rewrites them
# to sealos.hub:<port>, where the bundled copies are served from.
if [ -n "${lvm_vg_name}" ]; then
  valid_vg_name "${lvm_vg_name}" || fail "invalid OPENEBS_LVM_VG_NAME: ${lvm_vg_name}"
  echo "openebs: LVM storage enabled, all data on volume group ${lvm_vg_name} is managed by OpenEBS"
  mode_args=(
    --set localprovisioner.enabled=false
    --set lvm-localpv.enabled=true
    --set localprovisioner.hostpathClass.isDefaultClass=false
  )
else
  mode_args=(
    --set localprovisioner.enabled=true
    --set lvm-localpv.enabled=false
    --set localprovisioner.hostpathClass.isDefaultClass=true
  )
fi

# Both the LVM controller and nfs-csi run a csi-snapshotter sidecar, which
# needs the snapshot CRDs; the charts are configured not to manage them.
if [ -n "${lvm_vg_name}" ]; then
  ensure_lvm_crds
fi
if [ -n "${lvm_vg_name}" ] || [ "${nfs_csi}" = "true" ]; then
  ensure_snapshot_crds
fi

helm upgrade --install openebs "${chart_dir}" \
  --namespace "${namespace}" --create-namespace \
  --wait --timeout "${timeout}" \
  --values "${values_file}" \
  --set "varDirectoryPath.baseDir=${storage_prefix}" \
  --set "localprovisioner.basePath=${storage_prefix}/local" \
  "${mode_args[@]}" \
  ${helm_extra_args[@]+"${helm_extra_args[@]}"}

if [ -z "${lvm_vg_name}" ]; then
  remove_lvm_classes
  prepare_storage_class openebs-backup openebs.io/local
  apply_hostpath_backup_class
else
  prepare_storage_class openebs-backup local.csi.openebs.io
  apply_lvm_class openebs-backup "${lvm_vg_name}" false
  apply_lvm_class openebs-vg-lvm "${lvm_vg_name}" true
  for index in "${!extra_sc_names[@]}"; do
    prepare_storage_class "${extra_sc_names[${index}]}" local.csi.openebs.io
    apply_lvm_class "${extra_sc_names[${index}]}" "${extra_vg_names[${index}]}" false
  done
fi

if [ "${nfs_csi}" = "true" ]; then
  [ -f "${nfs_chart_dir}/Chart.yaml" ] || fail "csi-driver-nfs chart is missing from the package rootfs"
  [ -f "${nfs_values_file}" ] || fail "csi-driver-nfs values file is missing from the package rootfs"
  helm upgrade --install nfs-csi "${nfs_chart_dir}" \
    --namespace "${namespace}" --create-namespace \
    --wait --timeout "${timeout}" \
    --values "${nfs_values_file}" \
    --set storageClass.create=false \
    ${helm_extra_args[@]+"${helm_extra_args[@]}"}
fi

echo "openebs v3.10.0 initialized"
