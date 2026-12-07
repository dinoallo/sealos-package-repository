#!/usr/bin/env bash
set -euo pipefail

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
payload_dir=${package_dir}/payload/higress
chart_dir=${payload_dir}/chart
overlays_dir=${payload_dir}/overlays
images_env=${payload_dir}/images.env
helm_bin=${package_dir}/payload/usr/bin/helm
values_file=${rootfs}/etc/higress/higress-values.yaml
user_values=${HIGRESS_USER_VALUES:-/root/.sealos/cloud/values/default/higress/higress-values.yaml}
global_values=${SEALOS_GLOBAL_VALUES_FILE:-/root/.sealos/cloud/values/global.yaml}
yq_candidates=("${package_dir}/payload/usr/bin/yq" "${YQ_BIN:-}" /root/.sealos/cloud/bin/yq)

release_name=${RELEASE_NAME:-higress}
release_namespace=${RELEASE_NAMESPACE:-higress-system}
system_namespace=${SEALOS_SYSTEM_NAMESPACE:-sealos-system}
registry_secret=${HIGRESS_REGISTRY_SECRET:-higress-registry-secret}
registry_domain=${registryDomain:-sealos.hub}
registry_port=${registryPort:-5000}
registry_username=${registryUsername:-admin}
registry_password=${registryPassword:-passw0rd}
registry_data=${registryData:-/var/lib/registry}
registry="${registry_domain}:${registry_port}"

for required in "${chart_dir}/Chart.yaml" "${chart_dir}/charts/higress-core/Chart.yaml" \
  "${values_file}" "${images_env}" "${helm_bin}" \
  "${overlays_dir}/higress-core/https.yaml" "${overlays_dir}/higress-core/https-offline.yaml"; do
  if [ ! -e "${required}" ]; then
    echo "Higress package payload is incomplete: missing ${required}" >&2
    exit 1
  fi
done
# shellcheck source=/dev/null
. "${images_env}"
for variable in HIGRESS_IMAGE_REPOSITORY HIGRESS_IMAGE_TAG HIGRESS_WASM_BASIC_AUTH_IMAGE \
  HIGRESS_WASM_REQUEST_BLOCK_IMAGE HIGRESS_WASM_CSP_FRAME_ANCESTORS_IMAGE \
  HIGRESS_WASM_CLUSTER_RATE_LIMIT_IMAGE; do
  if [ -z "${!variable:-}" ]; then
    echo "${variable} is missing from ${images_env}" >&2
    exit 1
  fi
done

# Seed the local registry with the bundled images before Helm creates any
# workload, so the gateway, controller, pilot and wasm plugins resolve from
# sealos.hub:<port> instead of the upstream registries. Every host runs its own
# registry (see the registry and kubernetes packages), so this happens wherever
# the hook runs.
registry_source="${rootfs}/registry/docker"
if [ ! -d "${registry_source}" ]; then
  echo "Higress bundled image registry data is missing from package payload" >&2
  exit 1
fi
install -d "${registry_data}/docker"
cp -a "${registry_source}/." "${registry_data}/docker/"
systemctl try-restart registry.service >/dev/null 2>&1 || true

# The image is rootfs-typed, so sealos runs this hook on every host of the
# cluster. Only the first control-plane node by name may change cluster state;
# workers have no kubeconfig and stop here.
if [ -z "${KUBECONFIG:-}" ]; then
  if [ -f /root/.kube/config ]; then
    KUBECONFIG=/root/.kube/config
  elif [ -f /etc/kubernetes/admin.conf ]; then
    KUBECONFIG=/etc/kubernetes/admin.conf
  else
    echo "Higress: $(hostname) has no kubeconfig; only the local registry was seeded"
    exit 0
  fi
fi
export KUBECONFIG

# Every control-plane node computes the same leader: the first control-plane
# node by name (sorted in a fixed locale). A node that can reach the API server
# but is not the leader has nothing else to do. Failing to list the nodes, or
# finding none, is an error so a broken kubeconfig or selector never turns
# into a silent no-op.
if ! control_plane_nodes=$(kubectl --request-timeout=20s get nodes \
  --selector node-role.kubernetes.io/control-plane \
  --no-headers -o custom-columns=:metadata.name | LC_ALL=C sort); then
  echo "Higress: cannot list the control-plane nodes from $(hostname)" >&2
  exit 1
fi
if [ -z "${control_plane_nodes}" ]; then
  echo "Higress: no node carries the node-role.kubernetes.io/control-plane label" >&2
  exit 1
fi
node_name=$(hostname | tr '[:upper:]' '[:lower:]')
control_plane_leader=$(head -n 1 <<< "${control_plane_nodes}")
if [ "${control_plane_leader}" != "${node_name}" ]; then
  echo "Higress: cluster resources are applied by ${control_plane_leader}; nothing to do on ${node_name}"
  exit 0
fi

# Sealos exposes its HTTP and TLS settings through global.yaml (Sealos Pro and
# the distribution installer) or the sealos-config ConfigMap (Sealos Cloud).
# Explicit environment variables win so the package can also be run directly.
# Prefer the yq bundled with the package, then YQ_BIN, the Sealos Pro
# location and finally PATH.
yq_cmd=""
for candidate in "${yq_candidates[@]}" "$(command -v yq 2>/dev/null || true)"; do
  if [ -n "${candidate}" ] && [ -x "${candidate}" ]; then
    yq_cmd=${candidate}
    break
  fi
done
if [ -f "${global_values}" ] && [ -z "${yq_cmd}" ]; then
  echo "yq not found; ignoring ${global_values}" >&2
fi

read_global_value() {
  local value
  if [ -z "${yq_cmd}" ]; then
    return 0
  fi
  value=$("${yq_cmd}" e -r "$1" "${global_values}" 2>/dev/null) || return 0
  case "${value}" in
    ""|null|~) return 0 ;;
  esac
  printf '%s' "${value}"
}

read_sealos_config() {
  kubectl get configmap sealos-config --namespace "${system_namespace}" \
    -o "jsonpath={.data.$1}" 2>/dev/null || true
}

is_true() {
  case "$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')" in
    true|yes|y|1|on) return 0 ;;
    *) return 1 ;;
  esac
}

cloud_domain=${SEALOS_CLOUD_DOMAIN:-$(read_global_value .global.http.domain)}
cloud_domain=${cloud_domain:-$(read_sealos_config cloudDomain)}
if [ -z "${cloud_domain}" ]; then
  echo "Cannot determine the Sealos cloud domain. Set SEALOS_CLOUD_DOMAIN, define global.http.domain in ${global_values} or create the ${system_namespace}/sealos-config ConfigMap." >&2
  exit 1
fi
http_port=${SEALOS_HTTP_PORT:-$(read_global_value .global.http.httpPort)}
http_port=${http_port:-$(read_sealos_config httpPort)}
http_port=${http_port:-80}
https_port=${SEALOS_HTTPS_PORT:-$(read_global_value .global.http.httpsPort)}
https_port=${https_port:-$(read_sealos_config cloudPort)}
https_port=${https_port:-443}
disable_https=${SEALOS_DISABLE_HTTPS:-$(read_global_value .global.http.disableHttps)}
disable_https=${disable_https:-$(read_sealos_config disableHttps)}
cert_mode=${SEALOS_CERT_MODE:-$(read_global_value .global.cert.mode)}

# The in-cluster registry credentials are authoritative in image-cri-shim.yaml;
# the package environment only provides the fallback defaults.
shim_config=${IMAGE_CRI_SHIM_CONFIG:-/etc/image-cri-shim.yaml}
if [ -f "${shim_config}" ]; then
  auth_line=$(sed -n 's/^[[:space:]]*auth:[[:space:]]*//p' "${shim_config}" | head -n 1 || true)
  auth_line=${auth_line%%[[:space:]]*}
  if [ -n "${auth_line}" ]; then
    registry_username=${auth_line%%:*}
    registry_password=${auth_line#*:}
  fi
fi

# The static higress-https ConfigMap is selected by the certificate mode:
# offline mode additionally trusts the wildcard certificate for
# code.visualstudio.com.
if [ "${cert_mode}" = "offline" ]; then
  https_overlay=https-offline.yaml
else
  https_overlay=https.yaml
fi
cp "${overlays_dir}/higress-core/${https_overlay}" \
  "${chart_dir}/charts/higress-core/templates/https.yaml"

# Persistent user overrides: seed the file from the package defaults on the
# first install, then always pass it so edits survive package re-installs.
if [ ! -f "${user_values}" ]; then
  install -D -m 0644 "${values_file}" "${user_values}"
fi

kubectl create namespace "${release_namespace}" --dry-run=client -o yaml | kubectl apply -f -
kubectl create secret docker-registry "${registry_secret}" --namespace "${release_namespace}" \
  --docker-server="${registry}" \
  --docker-username="${registry_username}" \
  --docker-password="${registry_password}" \
  --dry-run=client -o yaml | kubectl apply -f -

helm_args=(
  upgrade --install "${release_name}" "${chart_dir}"
  --namespace "${release_namespace}"
  --create-namespace
  --render-subchart-notes
  --wait
  --timeout 10m
  -f "${user_values}"
  --set "higress-core.gateway.httpPort=${http_port}"
  --set "higress-core.gateway.httpsPort=${https_port}"
  --set-string "higress-core.gateway.domain=${cloud_domain}"
  --set-string "higress-core.gateway.hub=${registry}/${HIGRESS_IMAGE_REPOSITORY}"
  --set-string "higress-core.gateway.tag=${HIGRESS_IMAGE_TAG}"
  --set-string "higress-core.controller.hub=${registry}/${HIGRESS_IMAGE_REPOSITORY}"
  --set-string "higress-core.controller.tag=${HIGRESS_IMAGE_TAG}"
  --set-string "higress-core.pilot.hub=${registry}/${HIGRESS_IMAGE_REPOSITORY}"
  --set-string "higress-core.pilot.tag=${HIGRESS_IMAGE_TAG}"
)
if is_true "${disable_https}"; then
  helm_args+=(--set-string "higress-console.ingress.sslRedirect=false")
  helm_args+=(--set-string "higress-console.ingress.tlsSecretName=")
fi
if [ -n "${HELM_OPTS:-}" ]; then
  # Extra Helm arguments, split on whitespace like the Sealos Pro installer.
  read -r -a extra_helm_opts <<< "${HELM_OPTS}"
  helm_args+=("${extra_helm_opts[@]}")
fi
"${helm_bin}" "${helm_args[@]}"

# Sealos Cloud reads the wasm plugin image references from this ConfigMap and
# creates WasmPlugin resources that pull them with the registry secret above.
kubectl create namespace "${system_namespace}" --dry-run=client -o yaml | kubectl apply -f -
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: higress-config
  namespace: ${system_namespace}
data:
  wasmSecretName: "${registry_secret}"
  basicAuthPluginName: "${registry}/${HIGRESS_WASM_BASIC_AUTH_IMAGE}"
  requestBlockPluginName: "${registry}/${HIGRESS_WASM_REQUEST_BLOCK_IMAGE}"
  cspFrameAncestorsPluginName: "${registry}/${HIGRESS_WASM_CSP_FRAME_ANCESTORS_IMAGE}"
  clusterRateLimitPluginName: "${registry}/${HIGRESS_WASM_CLUSTER_RATE_LIMIT_IMAGE}"
EOF

echo "Higress ${HIGRESS_IMAGE_TAG} initialized"
