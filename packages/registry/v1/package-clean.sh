#!/bin/sh
set -eu

systemctl stop registry 2>/dev/null || true
systemctl disable registry 2>/dev/null || true
systemctl daemon-reload 2>/dev/null || true

data_dir=${registryData:-/var/lib/registry}
config_dir=${registryConfig:-/etc/registry}
case "$data_dir:$config_dir" in
  *:/|/:*) echo "refusing to remove an unsafe registry path" >&2; exit 1 ;;
esac

rm -f /etc/systemd/system/registry.service /usr/bin/registry /etc/registry.yml
rm -rf -- "$data_dir" "$config_dir"
