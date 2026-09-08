#!/bin/sh
set -eu

systemctl stop containerd 2>/dev/null || true
systemctl disable containerd 2>/dev/null || true
systemctl daemon-reload 2>/dev/null || true

cri_data=${criData:-/var/lib/containerd}
case "$cri_data" in
  ""|/) echo "refusing to remove invalid containerd data path: $cri_data" >&2; exit 1 ;;
esac

rm -rf /etc/containerd /etc/systemd/system/containerd.service
rm -rf /run/containerd /var/lib/nerdctl /opt/containerd
rm -f /etc/ld.so.conf.d/containerd.conf
ldconfig 2>/dev/null || true
rm -rf -- "$cri_data"
rm -rf /opt/cni/bin
rm -f /etc/cni/net.d/10-containerd-net.conflist
rm -f /usr/bin/containerd /usr/bin/containerd-stress
rm -f /usr/bin/containerd-shim /usr/bin/containerd-shim-runc-v1 /usr/bin/containerd-shim-runc-v2
rm -f /usr/bin/crictl /usr/bin/ctr /usr/bin/runc /usr/bin/crun /usr/bin/nerdctl
rm -f /usr/bin/ctd-decoder /etc/crictl.yaml
