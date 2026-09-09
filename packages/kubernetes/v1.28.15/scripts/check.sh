#!/usr/bin/env bash
set -euo pipefail

systemctl is-active --quiet containerd.service
systemctl is-active --quiet registry.service
