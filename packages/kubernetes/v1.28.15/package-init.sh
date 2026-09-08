#!/usr/bin/env bash
set -euo pipefail

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
bin_dir=${BIN_DIR:-/usr/bin}

install -d "${bin_dir}" /etc/systemd/system /etc/systemd/system/kubelet.service.d
install -m 0755 "${package_dir}/payload/usr/bin/"* "${bin_dir}/"
if [ -d "${package_dir}/payload/lib" ]; then
  install -d /lib
  cp -a "${package_dir}/payload/lib/." /lib/
fi
install -m 0755 "${rootfs}/etc/kubelet-pre-start.sh" "${bin_dir}/kubelet-pre-start.sh"
install -m 0755 "${rootfs}/etc/kubelet-post-stop.sh" "${bin_dir}/kubelet-post-stop.sh"
install -m 0644 "${rootfs}/etc/image-cri-shim.service" /etc/systemd/system/image-cri-shim.service
install -m 0644 "${rootfs}/etc/image-cri-shim.yaml" /etc/image-cri-shim.yaml
install -m 0644 "${rootfs}/etc/kubelet.service" /etc/systemd/system/kubelet.service
install -D -m 0644 "${rootfs}/etc/systemd/system/kubelet.service.d/10-kubeadm.conf" \
  /etc/systemd/system/kubelet.service.d/10-kubeadm.conf
install -m 0644 "${rootfs}/etc/crictl.yaml" /etc/crictl.yaml
install -D -m 0644 "${rootfs}/etc/sysctl.d/sealos-k8s.conf" /etc/sysctl.d/sealos-k8s.conf
install -D -m 0644 "${rootfs}/etc/security/limits.d/sealos-k8s.conf" /etc/security/limits.d/sealos-k8s.conf
install -D -m 0644 "${rootfs}/etc/kubernetes/audit-policy.yml" /etc/kubernetes/audit-policy.yml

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
systemctl enable --now image-cri-shim.service
systemctl is-active --quiet image-cri-shim.service
systemctl enable kubelet.service
echo "Kubernetes 1.28.15 runtime initialized"
