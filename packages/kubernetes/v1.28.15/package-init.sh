#!/usr/bin/env bash
set -euo pipefail

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
payload_dir=${package_dir}/payload
bin_dir=${BIN_DIR:-/usr/bin}
registry_domain=${registryDomain:-sealos.hub}
registry_port=${registryPort:-5000}
registry_username=${registryUsername:-admin}
registry_password=${registryPassword:-passw0rd}
sandbox_image=${sandboxImage:-pause:3.9}
registry_data=${registryData:-/var/lib/registry}

install -D -m 0755 "${payload_dir}/usr/bin/kubeadm" "${bin_dir}/kubeadm"
install -D -m 0755 "${payload_dir}/usr/bin/kubectl" "${bin_dir}/kubectl"
install -D -m 0755 "${payload_dir}/usr/bin/kubelet" "${bin_dir}/kubelet"
install -D -m 0755 "${payload_dir}/usr/bin/crictl" "${bin_dir}/crictl"
install -D -m 0755 "${payload_dir}/usr/bin/conntrack" "${bin_dir}/conntrack"
install -D -m 0755 "${payload_dir}/usr/bin/image-cri-shim" "${bin_dir}/image-cri-shim"
install -D -m 0755 "${package_dir}/package-assets/kubelet-pre-start.sh" "${bin_dir}/kubelet-pre-start.sh"
install -D -m 0755 "${package_dir}/package-assets/kubelet-post-stop.sh" "${bin_dir}/kubelet-post-stop.sh"

install -D -m 0644 "${package_dir}/package-assets/image-cri-shim.service" /etc/systemd/system/image-cri-shim.service
install -D -m 0644 "${package_dir}/package-assets/kubelet.service" /etc/systemd/system/kubelet.service
install -D -m 0644 "${package_dir}/package-assets/10-kubeadm.conf" \
  /etc/systemd/system/kubelet.service.d/10-kubeadm.conf
install -D -m 0644 "${package_dir}/package-assets/crictl.yaml" /etc/crictl.yaml
install -D -m 0644 "${package_dir}/package-assets/sealos-k8s-sysctl.conf" /etc/sysctl.d/sealos-k8s.conf
install -D -m 0644 "${package_dir}/package-assets/sealos-k8s-limits.conf" /etc/security/limits.d/sealos-k8s.conf
install -D -m 0644 "${package_dir}/package-assets/audit-policy.yml" /etc/kubernetes/audit-policy.yml

cat > /etc/image-cri-shim.yaml <<EOF
shim: /var/run/image-cri-shim.sock
cri: /var/run/containerd/containerd.sock
address: http://${registry_domain}:${registry_port}
force: true
debug: false
timeout: 15m
auth: ${registry_username}:${registry_password}
EOF

if command -v swapoff >/dev/null 2>&1; then
  swapoff --all || true
fi
if command -v modprobe >/dev/null 2>&1; then
  for module in bridge br_netfilter ip_vs ip_vs_rr ip_vs_wrr ip_vs_sh nf_conntrack nf_conntrack_ipv4; do
    modprobe "${module}" >/dev/null 2>&1 || true
  done
fi
if command -v sysctl >/dev/null 2>&1; then
  sysctl --system >/dev/null 2>&1 || true
fi
if command -v ufw >/dev/null 2>&1; then
  ufw disable >/dev/null 2>&1 || true
fi
systemctl stop firewalld >/dev/null 2>&1 || true
systemctl disable firewalld >/dev/null 2>&1 || true

systemctl daemon-reload
systemctl enable image-cri-shim.service
systemctl restart image-cri-shim.service
systemctl is-active --quiet image-cri-shim.service

registry_source="${rootfs}/registry/docker"
if [ -d "${registry_source}" ]; then
  mkdir -p "${registry_data}/docker"
  cp -a "${registry_source}/." "${registry_data}/docker/"
  systemctl restart registry
fi

crictl pull "${registry_domain}:${registry_port}/${sandbox_image}"
systemctl enable kubelet.service
echo "Kubernetes 1.28.15 runtime initialized"
