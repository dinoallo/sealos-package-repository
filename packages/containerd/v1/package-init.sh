#!/usr/bin/env bash
set -euo pipefail

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
bin_dir=${BIN_DIR:-/usr/bin}
registry_domain=${registryDomain:-sealos.hub}
registry_port=${registryPort:-5000}

install -d "${bin_dir}" /etc/containerd/certs.d /etc/cni/net.d
install -m 0755 "${package_dir}/payload/usr/bin/"* "${bin_dir}/"
install -d /opt/cni/bin
install -m 0755 "${package_dir}/payload/opt/cni/bin/"* /opt/cni/bin/
if [ -d "${package_dir}/payload/opt/containerd/lib" ]; then
  install -d /opt/containerd/lib
  cp -a "${package_dir}/payload/opt/containerd/lib/." /opt/containerd/lib/
  install -d /etc/ld.so.conf.d
  printf '%s\n' /opt/containerd/lib > /etc/ld.so.conf.d/containerd.conf
  ldconfig
fi

install -D -m 0644 "${rootfs}/etc/containerd.service" /etc/systemd/system/containerd.service
install -D -m 0644 "${rootfs}/etc/containerd/config.toml" /etc/containerd/config.toml
install -D -m 0644 "${rootfs}/etc/crictl.yaml" /etc/crictl.yaml
install -D -m 0644 "${rootfs}/etc/containerd/hosts.toml" \
  "/etc/containerd/certs.d/${registry_domain}:${registry_port}/hosts.toml"
if [ -f "${rootfs}/etc/cni/net.d/10-containerd-net.conflist" ]; then
  install -D -m 0644 "${rootfs}/etc/cni/net.d/10-containerd-net.conflist" \
    /etc/cni/net.d/10-containerd-net.conflist
fi

systemctl daemon-reload
systemctl enable --now containerd.service
systemctl is-active --quiet containerd.service
echo "containerd 1.6.16 initialized"
