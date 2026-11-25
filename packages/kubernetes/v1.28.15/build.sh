#!/bin/sh
set -eu

version=1.28.15
case "${TARGETARCH}" in
  amd64)
    kubeadm_sha512=45c9fa55c6e0f5f1d7a2d121713f04e58db6ae076613bb7886cb9055514eb00b5a968e6a8964c03ea2e7a683956c2660ef69b805226729a6c815f10eceb42ec8
    kubelet_sha512=2d943f9902c17c7ae3eb8f1bbc9d2d880a6c4c66ae2051fa64350bbfcb536fed733f8b96e78345712e1ade4914e31c6e17bfda0105e928f7fbe80afa695923ad
    kubectl_sha512=22939e66f49323d6c505380844c677ddeba759c0f940635c84f9584a9bd3edde54c2fe2abed490e4cb6e5f4b48d87153adead077d4f800434b99d660ea77634d
    crictl_sha256=8dc78774f7cbeaf787994d386eec663f0a3cf24de1ea4893598096cb39ef2508
    sealos_sha256=8437466aa34bb54f6de70ca141a891a24f9e6b64fc8e40a85b177682bb312ff2
    ;;
  arm64)
    kubeadm_sha512=e3b1cc6b169a1e4515524c7021324a3e0bf19b9cb5d3f7f79c4b97d7dc4ad606c9dc6195b10ccdfab6d170e9b915c46467b28c49ed63c4f8d1c3996399309cec
    kubelet_sha512=673507fa0958eef14ce51b4ac690f1a12aba3207f20230eebfec014e9f0dc5410f8ffba472e1ba557ddc3297507c7408e6f6738880d6ac50305ab18eee034259
    kubectl_sha512=5cb89e741a371a4690436f20f7f130798d6729949004f4cadbc384a283f10a9469536bbac3acb8077a456c6a34faf7e151e2ca1216853436d5470e63691e3078
    crictl_sha256=06e9224e42bc5e23085751e93cccdac89f7930ba6f7a45b8f8fc70ef663c37c4
    sealos_sha256=0d57dc0a6bf9cadbe98e9c014ccf12ff3b172477815815e685ebead874ecba5b
    ;;
  *)
    echo "unsupported TARGETARCH: ${TARGETARCH}" >&2
    exit 1
    ;;
esac

apk add --no-cache ca-certificates conntrack-tools=1.4.8-r0 curl gzip tar

mkdir -p /tmp/kubernetes /payload/opt/sealos/payload/usr/bin /payload/opt/sealos/payload/lib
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

crictl_archive="crictl-v1.28.0-linux-${TARGETARCH}.tar.gz"
crictl_url="https://github.com/kubernetes-sigs/cri-tools/releases/download/v1.28.0/${crictl_archive}"
rm -f /tmp/crictl.tar.gz
curl -fsSL --retry 3 "${crictl_url}" -o /tmp/crictl.tar.gz
printf '%s  /tmp/crictl.tar.gz\n' "${crictl_sha256}" | sha256sum -c -
tar -xzf /tmp/crictl.tar.gz -C /tmp
install -m 0755 /tmp/crictl /payload/opt/sealos/payload/usr/bin/crictl

install -m 0755 "$(command -v conntrack)" /payload/opt/sealos/payload/usr/bin/conntrack

# The cluster bootstrap runs sealctl from the mounted rootfs to manage hosts
# entries and serve the temporary registry used for image mirroring.
sealos_version=5.1.1
sealos_archive="sealos_${sealos_version}_linux_${TARGETARCH}.tar.gz"
sealos_url="https://github.com/labring/sealos/releases/download/v${sealos_version}/${sealos_archive}"
rm -f "/tmp/${sealos_archive}"
curl -fsSL --retry 3 "${sealos_url}" -o "/tmp/${sealos_archive}"
printf '%s  %s\n' "${sealos_sha256}" "/tmp/${sealos_archive}" | sha256sum -c -
tar -xzf "/tmp/${sealos_archive}" -C /tmp sealctl
install -m 0755 /tmp/sealctl /payload/opt/sealctl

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

# Bundle the images kubeadm pulls for this version into the in-cluster
# registry layout (<rootfs>/registry). package-init copies /registry/docker
# into the registry data directory, so kubeadm and the control plane pull
# every image from sealos.hub:<port> without reaching registry.k8s.io.
crane_version=v0.20.2
registry_version=2.8.3
case "${TARGETARCH}" in
  amd64)
    crane_archive=go-containerregistry_Linux_x86_64.tar.gz
    crane_sha256=c14340087103ba9dadf61d45acd20675490fd0ccbd56ac7901fc1b502137f44b
    registry_archive=registry_2.8.3_linux_amd64.tar.gz
    registry_sha256=b1f750ecbe09f38e2143e22c61a25e3da2afe1510d9522859230b480e642ceff
    ;;
  arm64)
    crane_archive=go-containerregistry_Linux_arm64.tar.gz
    crane_sha256=aff0db48825124c9331ea310057214bd4e92c01aa2e414d539e9659841d9422a
    registry_archive=registry_2.8.3_linux_arm64.tar.gz
    registry_sha256=7d2252eeeac97dd60fb9b36bebd15b95d7f947c4c82b8e0824cb55233ece9cd0
    ;;
  *)
    echo "unsupported TARGETARCH: ${TARGETARCH}" >&2
    exit 1
    ;;
esac

bundle=/tmp/image-bundle
mkdir -p "${bundle}" /tmp/registry-data
curl -fsSL --retry 3 \
  "https://github.com/google/go-containerregistry/releases/download/${crane_version}/${crane_archive}" \
  -o "${bundle}/crane.tgz"
printf '%s  %s\n' "${crane_sha256}" "${bundle}/crane.tgz" | sha256sum -c -
tar -xzf "${bundle}/crane.tgz" -C "${bundle}" crane

curl -fsSL --retry 3 \
  "https://github.com/distribution/distribution/releases/download/v${registry_version}/${registry_archive}" \
  -o "${bundle}/registry.tgz"
printf '%s  %s\n' "${registry_sha256}" "${bundle}/registry.tgz" | sha256sum -c -
tar -xzf "${bundle}/registry.tgz" -C "${bundle}" registry

cat > "${bundle}/config.yml" <<EOF2
version: 0.1
log:
  fields:
    service: registry
storage:
  cache:
    blobdescriptor: inmemory
  filesystem:
    rootdirectory: /tmp/registry-data
http:
  addr: 127.0.0.1:5055
EOF2

"${bundle}/registry" serve "${bundle}/config.yml" >"${bundle}/registry.log" 2>&1 &
registry_pid=$!
trap 'kill "${registry_pid}" 2>/dev/null || true' EXIT
attempts=0
until curl -fsS http://127.0.0.1:5055/v2/ >/dev/null 2>&1; do
  attempts=$((attempts + 1))
  if [ "${attempts}" -ge 30 ]; then
    cat "${bundle}/registry.log" >&2
    exit 1
  fi
  sleep 1
done

# Ask kubeadm for the exact image set it will pull for this version. The
# cluster runtime rewrites the registry.k8s.io prefix to sealos.hub:<port>, so
# the bundled repositories are the names without that prefix.
/payload/opt/sealos/payload/usr/bin/kubeadm config images list \
  --kubernetes-version "v${version}" > "${bundle}/kubeadm-images.txt"
while IFS= read -r image; do
  [ -n "${image}" ] || continue
  case "${image}" in
    # The sandbox image ships in its own package.
    registry.k8s.io/pause:*) continue ;;
    registry.k8s.io/*) repository=${image#registry.k8s.io/} ;;
    *)
      echo "unexpected kubeadm image repository: ${image}" >&2
      exit 1
      ;;
  esac
  "${bundle}/crane" copy "${image}" "127.0.0.1:5055/${repository}" \
    --insecure --platform "linux/${TARGETARCH}"
done < "${bundle}/kubeadm-images.txt"

mkdir -p /payload
cp -a /tmp/registry-data /payload/registry
