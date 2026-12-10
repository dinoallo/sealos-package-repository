#!/bin/sh
set -eu

# Runs on every host through `sealos exec`; only the first control-plane node
# (by name) removes the release and the CRDs the chart owns. The namespace and
# bundled images are kept: the namespace may hold user secrets, and a reinstall
# or another package may still use the images.
namespace=${CERT_MANAGER_NAMESPACE:-cert-manager}
release=${CERT_MANAGER_RELEASE:-cert-manager}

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
  helm uninstall "${release}" --namespace "${namespace}" --wait=false >/dev/null 2>&1 || true
fi

# The chart keeps its CRDs on uninstall. Remove them so a reinstall can apply
# the CRDs from the package again. Deleting the CRDs also deletes the
# cert-manager custom resources in the cluster, which is the intended cleanup.
for crd in \
  certificates.cert-manager.io \
  certificaterequests.cert-manager.io \
  issuers.cert-manager.io \
  clusterissuers.cert-manager.io \
  orders.acme.cert-manager.io \
  challenges.acme.cert-manager.io; do
  kubectl delete crd "${crd}" --wait=false >/dev/null 2>&1 || true
done
