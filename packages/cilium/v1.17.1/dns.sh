#!/usr/bin/env bash
set -euo pipefail

values_file=${SEALOS_GLOBAL_VALUES_FILE:-/root/.sealos/cloud/values/global.yaml}
yq_bin=${YQ_BIN:-/root/.sealos/cloud/bin/yq}
if [ ! -x "${yq_bin}" ]; then
  yq_bin=$(command -v yq || true)
fi
if [ ! -f "${values_file}" ] || [ -z "${yq_bin}" ]; then
  exit 0
fi

dnsmasq_ip=$(${yq_bin} e -r '.global.dnsmasqIP // ""' "${values_file}" 2>/dev/null || true)
dnsmasq_ip=$(printf '%s' "${dnsmasq_ip}" | xargs)
if [ -z "${dnsmasq_ip}" ]; then
  exit 0
fi

cert_mode=$(${yq_bin} e -r '.global.cert.mode // ""' "${values_file}" 2>/dev/null || true)
cert_mode=$(printf '%s' "${cert_mode}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')
hub_domain=${SEALOS_HUB_DOMAIN:-sealos.hub}
hub_ip=$(kubectl get nodes -o jsonpath='{range .items[*]}{range .status.addresses[?(@.type=="InternalIP")]}{.address}{"\n"}{end}{end}' | awk 'NF {print; exit}')

hosts_block=""
if [ "${cert_mode}" = "offline" ] || [ "${cert_mode}" = "self-signed" ]; then
  if [ -n "${hub_ip}" ]; then
    hosts_block=$(printf '\n        hosts {\n           %s %s\n           fallthrough\n        }\n' "${hub_ip}" "${hub_domain}")
  fi
fi
forward_line=$(printf '%s' "${dnsmasq_ip}" | sed 's/^/forward . /')
cat <<EOF | kubectl apply -f -
apiVersion: v1
data:
  Corefile: |
    .:53 {
        errors
        health { lameduck 5s }
        ready
        kubernetes cluster.local in-addr.arpa ip6.arpa {
           pods insecure
           fallthrough in-addr.arpa ip6.arpa
           ttl 30
        }${hosts_block}
        prometheus :9153
        ${forward_line} {
           max_concurrent 1000
        }
        cache 30
        loop
        reload
        loadbalance
    }
kind: ConfigMap
metadata:
  name: coredns
  namespace: kube-system
EOF
kubectl -n kube-system rollout restart deployment coredns
