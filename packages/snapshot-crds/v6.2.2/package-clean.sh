#!/bin/sh
set -eu

# Removes the CSI volume snapshot CRDs and, with them, every snapshot object.
# The distribution reset runs the cleanup hooks in reverse dependency order,
# so the packages that use the CRDs (kubeblocks, openebs) are gone by now. It
# runs on every host; only the first control-plane node (by name) changes
# cluster state.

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

# The snapshot controller removes the finalizers it sets on snapshot objects;
# it is gone at this point, so strip them to keep the CRDs from hanging.
for resource in volumesnapshots volumesnapshotcontents volumesnapshotclasses; do
  kubectl --request-timeout=20s get "${resource}.snapshot.storage.k8s.io" --all-namespaces \
    -o jsonpath='{range .items[?(@.metadata.finalizers)]}{.metadata.namespace}{"|"}{.metadata.name}{"\n"}{end}' 2>/dev/null \
    | while IFS='|' read -r namespace name; do
        [ -n "${name}" ] || continue
        if [ -n "${namespace}" ]; then
          kubectl patch "${resource}.snapshot.storage.k8s.io" --namespace "${namespace}" "${name}" --type=merge \
            -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
        else
          kubectl patch "${resource}.snapshot.storage.k8s.io" "${name}" --type=merge \
            -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
        fi
      done
done

kubectl delete crd \
  volumesnapshots.snapshot.storage.k8s.io \
  volumesnapshotclasses.snapshot.storage.k8s.io \
  volumesnapshotcontents.snapshot.storage.k8s.io \
  --wait=true --timeout=120s >/dev/null 2>&1 || true

echo "snapshot-crds v6.2.2 removed"
