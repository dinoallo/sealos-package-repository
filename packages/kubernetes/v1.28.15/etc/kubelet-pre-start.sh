#!/usr/bin/env bash
set -eu

for module in bridge br_netfilter ip_vs ip_vs_rr ip_vs_wrr ip_vs_sh nf_conntrack nf_conntrack_ipv4; do
  modprobe "${module}" >/dev/null 2>&1 || true
done
sysctl --system >/dev/null 2>&1 || true
swapoff --all >/dev/null 2>&1 || true
