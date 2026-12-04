#!/usr/bin/env bash
set -euo pipefail

# Applies the CSI volume snapshot CRDs (snapshot.storage.k8s.io) shared by the
# packages that depend on this one, such as kubeblocks and openebs. The image
# is rootfs-typed, so the hook runs on every host; only the first control-plane
# node by name touches the API server.
#
# kubectl apply is used on purpose: it leaves the labels and annotations other
# installers put on the CRDs alone and never drops schema fields, so existing
# objects keep working when the package is re-applied or a newer version of it
# widens the schema.

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
manifests_dir=${rootfs}/manifests

fail() {
  echo "snapshot-crds: $*" >&2
  exit 1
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

if [ -z "${KUBECONFIG:-}" ]; then
  if [ -f /root/.kube/config ]; then
    KUBECONFIG=/root/.kube/config
  elif [ -f /etc/kubernetes/admin.conf ]; then
    KUBECONFIG=/etc/kubernetes/admin.conf
  fi
fi
export KUBECONFIG

if ! is_cluster_leader; then
  echo "snapshot-crds: $(hostname) does not apply cluster resources"
  exit 0
fi

[ -d "${manifests_dir}" ] || fail "snapshot CRDs are missing from the package rootfs"
file_count=$(find "${manifests_dir}" -maxdepth 1 -type f -name '*.yaml' | wc -l)
[ "${file_count}" -eq 3 ] || fail "expected the 3 snapshot CRDs under ${manifests_dir}, found ${file_count}"

kubectl apply --filename "${manifests_dir}/"
kubectl wait --for=condition=Established --timeout=180s --filename "${manifests_dir}/"

echo "snapshot-crds v6.2.2 initialized"
