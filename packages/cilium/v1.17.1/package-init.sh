#!/usr/bin/env bash
set -euo pipefail

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
pod_cidr=${KUBEADM_POD_SUBNET:-10.0.0.0/10}
node_port_range=${KUBEADM_SERVICE_RANGE:-30000-50000}
mask_size=${CILIUM_MASKSIZE:-24}
native=${CILIUM_NATIVE:-false}
registry_domain=${registryDomain:-sealos.hub}
registry_port=${registryPort:-5000}
registry_data=${registryData:-/var/lib/registry}
chart_dir=${package_dir}/payload/cilium/chart
values_file=${rootfs}/etc/cilium/cilium-values.yaml
images_env=${package_dir}/payload/cilium/images.env

install -D -m 0755 "${package_dir}/payload/usr/bin/helm" /usr/bin/helm
if [ ! -d "${chart_dir}" ] || [ ! -f "${chart_dir}/Chart.yaml" ]; then
  echo "Cilium chart is missing from package payload" >&2
  exit 1
fi
if [ ! -f "${values_file}" ]; then
  echo "Cilium values file is missing from package payload" >&2
  exit 1
fi
if [ ! -f "${images_env}" ]; then
  echo "Cilium bundled image list is missing from package payload" >&2
  exit 1
fi
# shellcheck source=/dev/null
. "${images_env}"

# Seed the in-cluster registry with the bundled images before Helm creates
# any workload, so kubelet pulls the agent, operator and envoy from
# sealos.hub:<port> instead of quay.io.
registry_source="${rootfs}/registry/docker"
if [ -d "${registry_source}" ]; then
  install -d "${registry_data}/docker"
  cp -a "${registry_source}/." "${registry_data}/docker/"
  systemctl try-restart registry.service >/dev/null 2>&1 || true
fi
registry="${registry_domain}:${registry_port}"

node_port_range=$(printf '%s' "${node_port_range}" | sed 's/-/,/')
# Helm treats commas in --set values as separators. Escape the comma so the
# chart receives the complete NodePort range as one string value.
node_port_range=${node_port_range//,/\\,}
helm_args=(
  upgrade --install cilium "${chart_dir}"
  --namespace kube-system
  --create-namespace
  --wait
  --timeout 10m
  -f "${values_file}"
  --set-string "ipam.operator.clusterPoolIPv4PodCIDRList=${pod_cidr}"
  --set "ipam.operator.clusterPoolIPv4MaskSize=${mask_size}"
  --set-string "nodePort.range=${node_port_range}"
  --set hubble.enabled=false
  --set hubble.relay.enabled=false
  --set hubble.ui.enabled=false
  --set-string "image.override=${registry}/${CILIUM_AGENT_IMAGE}"
  --set-string "operator.image.override=${registry}/${CILIUM_OPERATOR_IMAGE}"
  --set-string "envoy.image.override=${registry}/${CILIUM_ENVOY_IMAGE}"
)
if [ "${native}" = "true" ]; then
  helm_args+=(--set routingMode=native --set gke.enabled=true --set tunnelProtocol=)
  helm_args+=(--set-string "ipv4NativeRoutingCIDR=${pod_cidr}")
fi

/usr/bin/helm "${helm_args[@]}"
if [ -x "${package_dir}/dns.sh" ]; then
  bash "${package_dir}/dns.sh"
fi
echo "Cilium 1.17.1 initialized"
