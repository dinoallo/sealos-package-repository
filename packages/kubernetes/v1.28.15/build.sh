#!/bin/sh
set -eu

version=1.28.15
case "${TARGETARCH}" in
  amd64)
    kubeadm_sha512=45c9fa55c6e0f5f1d7a2d121713f04e58db6ae076613bb7886cb9055514eb00b5a968e6a8964c03ea2e7a683956c2660ef69b805226729a6c815f10eceb42ec8
    kubelet_sha512=2d943f9902c17c7ae3eb8f1bbc9d2d880a6c4c66ae2051fa64350bbfcb536fed733f8b96e78345712e1ade4914e31c6e17bfda0105e928f7fbe80afa695923ad
    kubectl_sha512=22939e66f49323d6c505380844c677ddeba759c0f940635c84f9584a9bd3edde54c2fe2abed490e4cb6e5f4b48d87153adead077d4f800434b99d660ea77634d
    shim_sha256=3fd2ab4e646c1fe585dc58b21a856cf1146d4839bfaff6e9bbcea7d818551e74
    crictl_sha256=8dc78774f7cbeaf787994d386eec663f0a3cf24de1ea4893598096cb39ef2508
    ;;
  arm64)
    kubeadm_sha512=e3b1cc6b169a1e4515524c7021324a3e0bf19b9cb5d3f7f79c4b97d7dc4ad606c9dc6195b10ccdfab6d170e9b915c46467b28c49ed63c4f8d1c3996399309cec
    kubelet_sha512=673507fa0958eef14ce51b4ac690f1a12aba3207f20230eebfec014e9f0dc5410f8ffba472e1ba557ddc3297507c7408e6f6738880d6ac50305ab18eee034259
    kubectl_sha512=5cb89e741a371a4690436f20f7f130798d6729949004f4cadbc384a283f10a9469536bbac3acb8077a456c6a34faf7e151e2ca1216853436d5470e63691e3078
    shim_sha256=d198c7d5c8352abe68242c46cc69ca8d91d189b84d410e59b8240942a0276bb3
    crictl_sha256=06e9224e42bc5e23085751e93cccdac89f7930ba6f7a45b8f8fc70ef663c37c4
    ;;
  *)
    echo "unsupported TARGETARCH: ${TARGETARCH}" >&2
    exit 1
    ;;
esac

apk add --no-cache ca-certificates conntrack-tools=1.4.8-r0 curl gzip tar

mkdir -p /tmp/kubernetes /tmp/shim /payload/opt/sealos/payload/usr/bin /payload/opt/sealos/payload/lib
for binary in kubeadm kubelet kubectl; do
  url="https://dl.k8s.io/release/v${version}/bin/linux/${TARGETARCH}/${binary}"
  rm -f "/tmp/kubernetes/${binary}"
  curl -fsSL --retry 3 "${url}" -o "/tmp/kubernetes/${binary}"
  case "${binary}" in
    kubeadm) checksum="${kubeadm_sha512}" ;;
    kubelet) checksum="${kubelet_sha512}" ;;
    kubectl) checksum="${kubectl_sha512}" ;;
  esac
  printf '%s  %s\n' "${checksum}" "/tmp/kubernetes/${binary}" | sha512sum -c -
  install -m 0755 "/tmp/kubernetes/${binary}" "/payload/opt/sealos/payload/usr/bin/${binary}"
done

shim_archive="image-cri-shim_0.0.8_linux_${TARGETARCH}.tar.gz"
shim_url="https://github.com/labring-sigs/image-cri-shim/releases/download/v0.0.8/${shim_archive}"
rm -f "/tmp/${shim_archive}"
curl -fsSL --retry 3 "${shim_url}" -o "/tmp/${shim_archive}"
printf '%s  %s\n' "${shim_sha256}" "/tmp/${shim_archive}" | sha256sum -c -
tar -xzf "/tmp/${shim_archive}" -C /tmp/shim
install -m 0755 /tmp/shim/image-cri-shim /payload/opt/sealos/payload/usr/bin/image-cri-shim
crictl_archive="crictl-v1.28.0-linux-${TARGETARCH}.tar.gz"
crictl_url="https://github.com/kubernetes-sigs/cri-tools/releases/download/v1.28.0/${crictl_archive}"
rm -f /tmp/crictl.tar.gz
curl -fsSL --retry 3 "${crictl_url}" -o /tmp/crictl.tar.gz
printf '%s  /tmp/crictl.tar.gz\n' "${crictl_sha256}" | sha256sum -c -
tar -xzf /tmp/crictl.tar.gz -C /tmp
install -m 0755 /tmp/crictl /payload/opt/sealos/payload/usr/bin/crictl

install -m 0755 "$(command -v conntrack)" /payload/opt/sealos/payload/usr/bin/conntrack

# conntrack-tools is linked against musl on Alpine. Keep its loader and
# netfilter libraries in the package so it can run on glibc-based hosts.
for library in \
  /lib/ld-musl-*.so.1 \
  /usr/lib/libmnl.so* \
  /usr/lib/libnfnetlink.so* \
  /usr/lib/libnetfilter_conntrack.so* \
  /usr/lib/libnetfilter_cthelper.so* \
  /usr/lib/libnetfilter_cttimeout.so* \
  /usr/lib/libnetfilter_queue.so*; do
  [ -e "${library}" ] || continue
  cp -a "${library}" /payload/opt/sealos/payload/lib/
done
