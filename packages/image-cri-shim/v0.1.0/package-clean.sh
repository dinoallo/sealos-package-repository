#!/bin/sh
set -eu

systemctl stop image-cri-shim 2>/dev/null || true
systemctl disable image-cri-shim 2>/dev/null || true
systemctl daemon-reload 2>/dev/null || true

rm -f /etc/systemd/system/image-cri-shim.service
rm -f /etc/image-cri-shim.yaml
rm -f /usr/bin/image-cri-shim
rm -f /var/run/image-cri-shim.sock
rm -rf /var/lib/image-cri-shim
