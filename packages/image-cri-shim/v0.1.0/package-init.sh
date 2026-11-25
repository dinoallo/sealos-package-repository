#!/usr/bin/env bash
set -euo pipefail

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
bin_dir=${BIN_DIR:-/usr/bin}
registry_domain=${registryDomain:-sealos.hub}
registry_port=${registryPort:-5000}
registry_username=${registryUsername:-admin}
registry_password=${registryPassword:-passw0rd}
cri_socket=${criSocket:-/var/run/containerd/containerd.sock}
shim_socket=${shimSocket:-/var/run/image-cri-shim.sock}

install -D -m 0755 "${package_dir}/payload/usr/bin/image-cri-shim" "${bin_dir}/image-cri-shim"
install -D -m 0644 "${rootfs}/etc/image-cri-shim.service" \
  /etc/systemd/system/image-cri-shim.service

cat > /etc/image-cri-shim.yaml <<EOF2
shim: ${shim_socket}
cri: ${cri_socket}
address: http://${registry_domain}:${registry_port}
force: true
debug: false
timeout: 15m
auth: ${registry_username}:${registry_password}
EOF2
chmod 0600 /etc/image-cri-shim.yaml

systemctl daemon-reload
systemctl enable image-cri-shim.service
systemctl restart image-cri-shim.service
systemctl is-active --quiet image-cri-shim.service

attempts=0
while [ ! -S "${shim_socket}" ] && [ "${attempts}" -lt 30 ]; do
  sleep 1
  attempts=$((attempts + 1))
done
if [ ! -S "${shim_socket}" ]; then
  echo "image-cri-shim socket did not appear: ${shim_socket}" >&2
  exit 1
fi

echo "image-cri-shim 0.1.0 initialized"
