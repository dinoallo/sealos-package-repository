#!/usr/bin/env bash
set -euo pipefail

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(CDPATH= cd -- "${package_dir}/../.." && pwd)
registry_data=${registryData:-/var/lib/registry}
source_dir="${rootfs}/registry/docker"

if [ -d "${source_dir}" ]; then
  install -d "${registry_data}/docker"
  cp -a "${source_dir}/." "${registry_data}/docker/"
  systemctl try-restart registry.service >/dev/null 2>&1 || true
fi

echo "pause 3.9 image initialized"
