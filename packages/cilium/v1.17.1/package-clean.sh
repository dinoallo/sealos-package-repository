#!/bin/sh
set -eu

if command -v helm >/dev/null 2>&1; then
  helm uninstall cilium --namespace kube-system --wait --timeout 5m >/dev/null 2>&1 || true
fi

rm -rf /var/lib/cilium /var/run/cilium /run/cilium
rm -f /etc/cni/net.d/*cilium* /etc/cni/net.d/*cilium*.conflist
rm -f /usr/bin/helm
