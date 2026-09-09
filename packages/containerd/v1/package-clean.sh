#!/bin/sh
set -eu

systemctl stop containerd 2>/dev/null || true
systemctl disable containerd 2>/dev/null || true
systemctl daemon-reload 2>/dev/null || true

cri_data=${criData:-/var/lib/containerd}
case "$cri_data" in
  ""|/) echo "refusing to remove invalid containerd data path: $cri_data" >&2; exit 1 ;;
esac

if command -v pgrep >/dev/null 2>&1; then
  for pid in $(pgrep -f '/usr/bin/containerd-shim' || true); do
    kill "${pid}" 2>/dev/null || true
  done
  sleep 1
  for pid in $(pgrep -f '/usr/bin/containerd-shim' || true); do
    kill -KILL "${pid}" 2>/dev/null || true
  done
fi

# Kubernetes normally removes these mounts during its package cleanup. Lazy
# unmounting here keeps containerd cleanup idempotent when a prior cleanup was
# interrupted or a runtime shim survived the service stop.
if command -v umount >/dev/null 2>&1 && [ -r /proc/self/mountinfo ]; then
  for mount_root in /run/containerd "${cri_data}"; do
    awk '{print $5}' /proc/self/mountinfo | \
      sed -e 's/\\\\040/ /g' -e 's/\\\\011/\t/g' | \
      while IFS= read -r mount_point; do
        case "${mount_point}" in
          "${mount_root}"|"${mount_root}"/*) umount -l "${mount_point}" 2>/dev/null || true ;;
        esac
      done
  done
fi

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
