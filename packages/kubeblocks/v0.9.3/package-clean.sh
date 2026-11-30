#!/bin/sh
set -eu

# Runs on every host through `sealos exec`. Every host drops kbcli; only the
# first control-plane node (by name) removes cluster state.
namespace=kb-system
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

# KubeBlocks CRDs plus the CSI snapshot CRDs applied by package-init.sh.
crd_names() {
  kubectl --request-timeout=20s get crd --no-headers -o custom-columns=:metadata.name 2>/dev/null \
    | grep -E '\.kubeblocks\.io$|^volumesnapshot(classes|contents|s)\.snapshot\.storage\.k8s\.io$' || true
}

# Both plural and group are needed: storageproviders exists in two groups.
resource_of() {
  kubectl --request-timeout=20s get "crd/$1" \
    -o jsonpath='{.spec.names.plural}.{.spec.group}' 2>/dev/null || true
}

# Objects as namespace|name pairs; "|" keeps cluster-scoped objects (empty
# namespace) parseable by read. list_objects covers every custom resource of a
# CRD, list_ns_objects the objects of one resource type matching a label
# selector in a namespace.
list_objects() {
  kubectl --request-timeout=20s get "$1" --all-namespaces \
    -o jsonpath='{range .items[*]}{.metadata.namespace}{"|"}{.metadata.name}{"\n"}{end}' 2>/dev/null || true
}

list_ns_objects() {
  kubectl --request-timeout=20s get "$1" --namespace "$2" --selector "$3" \
    -o jsonpath='{range .items[*]}{.metadata.namespace}{"|"}{.metadata.name}{"\n"}{end}' 2>/dev/null || true
}

# KubeBlocks finalizers are removed by the operator, which is gone at this
# point. Strip them so the custom resources go away instead of hanging, which
# in turn lets Helm and the CRD deletes finish quickly.
strip_finalizers() {
  list_objects "$1" | while IFS='|' read -r object_namespace name; do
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

strip_ns_finalizers() {
  list_ns_objects "$@" | while IFS='|' read -r object_namespace name; do
    [ -n "${name}" ] || continue
    kubectl patch "$1" --namespace "$2" "${name}" --type=merge \
      -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
  done
}

if command -v helm >/dev/null 2>&1; then
  # Never wait on these uninstalls: the release keeps resources annotated
  # with helm.sh/resource-policy: keep, and its custom resources keep their
  # finalizers until the operator is gone, so `--wait` always runs into its
  # timeout. The steps below make sure everything is removed.
  helm uninstall kubeblocks --namespace "${namespace}" --wait=false >/dev/null 2>&1 || true
  # The chart uninstalls its addons through a pre-delete job only when
  # keepAddons is false; with the default (true) the kb-addon-* releases and
  # the Addon objects are left behind and handled below either way.
fi
kubectl wait --for=delete pod --namespace "${namespace}" \
  --selector app.kubernetes.io/instance=kubeblocks --timeout=120s >/dev/null 2>&1 || true

for crd in $(crd_names); do
  strip_finalizers "$(resource_of "${crd}")"
done

if command -v helm >/dev/null 2>&1; then
  for release in $(helm list --namespace "${namespace}" --short 2>/dev/null | grep '^kb-addon-' || true); do
    helm uninstall "${release}" --namespace "${namespace}" --wait=false >/dev/null 2>&1 || true
  done
fi
kubectl delete addons.extensions.kubeblocks.io --all --wait=false >/dev/null 2>&1 || true

# The chart does not label every CRD, hence the name-based match in crd_names.
for crd in $(crd_names); do
  resource=$(resource_of "${crd}")
  strip_finalizers "${resource}"
  kubectl delete crd "${crd}" --wait=true --timeout=120s >/dev/null 2>&1 || true
done
# Sweep what is left of the releases in the namespace: resources annotated
# with helm.sh/resource-policy: keep (addon values configmaps) outlive the
# release, and config templates keep an operator finalizer.
kubectl delete cm,secret,sa,svc --namespace "${namespace}" \
  --selector app.kubernetes.io/managed-by=Helm --wait=false >/dev/null 2>&1 || true
for resource in cm secret sa svc; do
  strip_ns_finalizers "${resource}" "${namespace}" app.kubernetes.io/managed-by=Helm
done
# Bundled images stay in the shared registry for other packages or a reinstall.
