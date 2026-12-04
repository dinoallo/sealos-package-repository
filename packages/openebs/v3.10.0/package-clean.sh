#!/bin/sh
set -eu

# Runs on every host through `sealos exec`; only the first control-plane node
# (by name) removes cluster state. Persistent volumes, the data on the host and
# the LVM volumes themselves are left in place.
namespace=openebs

command -v kubectl >/dev/null 2>&1 || exit 0
if [ -z "${KUBECONFIG:-}" ]; then
  if [ -f /root/.kube/config ]; then
    KUBECONFIG=/root/.kube/config
  elif [ -f /etc/kubernetes/admin.conf ]; then
    KUBECONFIG=/etc/kubernetes/admin.conf
  else
    exit 0
  fi
fi
export KUBECONFIG

leader=$(kubectl --request-timeout=20s get nodes \
  --selector node-role.kubernetes.io/control-plane \
  --no-headers -o custom-columns=:metadata.name 2>/dev/null | sort | head -n 1 || true)
[ -n "${leader}" ] && [ "${leader}" = "$(hostname | tr 'A-Z' 'a-z')" ] || exit 0

if command -v helm >/dev/null 2>&1; then
  # Both uninstalls run without waiting: the LVM custom resources keep their
  # finalizers once the operator is gone.
  helm uninstall nfs-csi --namespace "${namespace}" --wait=false >/dev/null 2>&1 || true
  helm uninstall openebs --namespace "${namespace}" --wait=false >/dev/null 2>&1 || true
fi

# LVM finalizers are removed by the operator, which is gone at this point.
# Only objects that are already being deleted are patched: the LVMVolume
# objects of the volumes that stay keep their finalizers, so a reinstalled
# operator still processes their deletion later.
strip_finalizers() {
  kubectl --request-timeout=20s get "$1" --all-namespaces \
    -o jsonpath='{range .items[?(@.metadata.deletionTimestamp)]}{.metadata.namespace}{"|"}{.metadata.name}{"\n"}{end}' 2>/dev/null \
    | while IFS='|' read -r object_namespace name; do
        [ -n "${name}" ] || continue
        if [ -n "${object_namespace}" ]; then
          kubectl patch "$1" --namespace "${object_namespace}" "${name}" --type=merge \
            -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
        else
          kubectl patch "$1" "${name}" --type=merge \
            -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
        fi
      done
}
for resource in lvmvolumes.local.openebs.io lvmnodes.local.openebs.io lvmsnapshots.local.openebs.io; do
  strip_finalizers "${resource}"
done

# StorageClasses created by package-init.sh (the chart-managed ones are gone
# with the release). The NDM CRDs come from the chart's crds/ directory, which
# Helm never deletes; nothing uses them in this package. The LVM CRDs are
# left alone: the LVMVolume objects of the PVs that stay are still recorded
# in them. The CSI snapshot CRDs belong to the snapshot-crds package and are
# not touched. The namespace is kept as well.
kubectl delete storageclass --selector openebs.sealos.io/package=openebs --wait=false >/dev/null 2>&1 || true
kubectl delete crd blockdevices.openebs.io blockdeviceclaims.openebs.io --wait=false >/dev/null 2>&1 || true
# Bundled images stay in the shared registry for other packages or a reinstall.
