#!/bin/sh
set -eu

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
release_name=${RELEASE_NAME:-higress}
release_namespace=${RELEASE_NAMESPACE:-higress-system}
system_namespace=${SEALOS_SYSTEM_NAMESPACE:-sealos-system}
registry_secret=${HIGRESS_REGISTRY_SECRET:-higress-registry-secret}

# The cleanup hook also runs on workers, which have no kubeconfig. Everything
# below is cluster-scoped and only needs to run once from a control-plane host.
if ! kubectl get nodes >/dev/null 2>&1; then
  echo "kubectl cannot reach the API server; skipping Higress release cleanup"
  exit 0
fi

if [ -x "${package_dir}/payload/usr/bin/helm" ]; then
  helm_bin=${package_dir}/payload/usr/bin/helm
elif command -v helm >/dev/null 2>&1; then
  helm_bin=$(command -v helm)
else
  helm_bin=""
fi
if [ -n "${helm_bin}" ] && \
  "${helm_bin}" status "${release_name}" --namespace "${release_namespace}" >/dev/null 2>&1; then
  "${helm_bin}" uninstall "${release_name}" --namespace "${release_namespace}" \
    --wait --timeout 5m >/dev/null 2>&1 || true
fi

kubectl delete secret "${registry_secret}" --namespace "${release_namespace}" \
  --ignore-not-found --wait=true --timeout=2m >/dev/null 2>&1 || true
kubectl delete configmap higress-config --namespace "${system_namespace}" \
  --ignore-not-found >/dev/null 2>&1 || true
# The release namespace was created by package-init; removing it also drops the
# WasmPlugin and McpBridge resources Sealos Cloud registered for this gateway.
kubectl delete namespace "${release_namespace}" --ignore-not-found \
  --wait=true --timeout=5m >/dev/null 2>&1 || true

# The chart ships the Higress CRDs in its crds/ directory and marks them
# helm.sh/resource-policy=keep, so Helm leaves them behind. They belong to this
# package; with the custom objects gone, remove the definitions as well.
for crd in $(kubectl --request-timeout=20s get crd --no-headers \
  -o custom-columns=:metadata.name 2>/dev/null | grep -E '\.higress\.io$' || true); do
  kubectl delete crd "${crd}" --wait=true --timeout=120s >/dev/null 2>&1 || true
done

# The bundled images stay in the shared registry: other packages or a reinstall
# may still depend on them.
echo "Higress 2.1.3 cleaned up; bundled images left in the shared registry"
