#!/bin/sh
set -eu

# Runs on every host through `sealos exec`. Every host drops kbcli; only the
# first control-plane node (by name) removes cluster state.
rm -f /usr/bin/kbcli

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
  # The chart's pre-delete hook removes the addon objects it created while the
  # controller is still running, so the kb-addon-* releases are uninstalled.
  helm uninstall kubeblocks --namespace kb-system --wait --timeout 5m >/dev/null 2>&1 || true
  for release in $(helm list --namespace kb-system --short 2>/dev/null | grep '^kb-addon-' || true); do
    helm uninstall "${release}" --namespace kb-system --wait --timeout 3m >/dev/null 2>&1 || true
  done
fi
kubectl delete addons.extensions.kubeblocks.io --all --wait=false >/dev/null 2>&1 || true
# KubeBlocks finalizers are removed by the operator, which is gone at this
# point. Strip them so the CRs go away and the CRDs terminate instead of
# hanging. The chart does not label every CRD, so match on the API group suffix.
for crd in $(kubectl --request-timeout=20s get crd --no-headers -o custom-columns=:metadata.name 2>/dev/null | grep -E '\.kubeblocks\.io$' || true); do
  resource=$(kubectl --request-timeout=20s get "crd/${crd}" -o jsonpath='{.spec.names.plural}' 2>/dev/null || true)
  [ -n "${resource}" ] || continue
  # "|" keeps cluster-scoped objects (empty namespace) parseable by read.
  kubectl --request-timeout=20s get "${resource}" --all-namespaces \
    -o jsonpath='{range .items[*]}{.metadata.namespace}{"|"}{.metadata.name}{"\n"}{end}' 2>/dev/null \
    | while IFS='|' read -r namespace name; do
        if [ -n "${namespace}" ]; then
          kubectl patch "${resource}" --namespace "${namespace}" "${name}" --type=merge \
            -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
        else
          kubectl patch "${resource}" "${name}" --type=merge \
            -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
        fi
      done
  kubectl delete crd "${crd}" --wait=true --timeout=120s >/dev/null 2>&1 || true
done
# Bundled images stay in the shared registry for other packages or a reinstall.
