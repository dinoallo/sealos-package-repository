#!/bin/sh
set -eu

if command -v kubeadm >/dev/null 2>&1; then
  kubeadm reset --force >/dev/null 2>&1 || true
fi

systemctl stop kubelet 2>/dev/null || true
systemctl disable kubelet 2>/dev/null || true
systemctl stop image-cri-shim 2>/dev/null || true
systemctl disable image-cri-shim 2>/dev/null || true
systemctl daemon-reload 2>/dev/null || true

rm -f /etc/systemd/system/kubelet.service /etc/systemd/system/image-cri-shim.service
rm -rf /etc/systemd/system/kubelet.service.d
rm -f /etc/image-cri-shim.yaml /etc/crictl.yaml
rm -f /usr/bin/image-cri-shim /usr/bin/kubelet-pre-start.sh /usr/bin/kubelet-post-stop.sh
rm -f /etc/sysctl.d/sealos-k8s.conf /etc/security/limits.d/sealos-k8s.conf
rm -rf /etc/kubernetes /var/lib/kubelet /var/lib/etcd /var/lib/image-cri-shim
rm -f /usr/bin/conntrack /usr/bin/kubeadm /usr/bin/kubectl /usr/bin/kubelet
rm -f /lib/ld-musl-*.so.1 /lib/libmnl.so* /lib/libnfnetlink.so*
rm -f /lib/libnetfilter_conntrack.so* /lib/libnetfilter_cthelper.so*
rm -f /lib/libnetfilter_cttimeout.so* /lib/libnetfilter_queue.so*
