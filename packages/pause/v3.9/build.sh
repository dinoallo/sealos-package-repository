#!/bin/sh
set -eu

# Build a registry-data tree containing only the pause image. The package init
# copies this tree into the in-cluster registry so kubelet can resolve the
# sandbox image without reaching an external registry.
image_version=3.9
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

apk add --no-cache ca-certificates curl tar
workdir=/tmp/pause
mkdir -p "${workdir}" /tmp/registry-data

curl -fsSL --retry 3 \
  "https://github.com/google/go-containerregistry/releases/download/${crane_version}/${crane_archive}" \
  -o "${workdir}/crane.tgz"
printf '%s  %s\n' "${crane_sha256}" "${workdir}/crane.tgz" | sha256sum -c -
tar -xzf "${workdir}/crane.tgz" -C "${workdir}" crane

curl -fsSL --retry 3 \
  "https://github.com/distribution/distribution/releases/download/v${registry_version}/${registry_archive}" \
  -o "${workdir}/registry.tgz"
printf '%s  %s\n' "${registry_sha256}" "${workdir}/registry.tgz" | sha256sum -c -
tar -xzf "${workdir}/registry.tgz" -C "${workdir}" registry

cat > "${workdir}/config.yml" <<EOF2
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

"${workdir}/registry" serve "${workdir}/config.yml" >"${workdir}/registry.log" 2>&1 &
registry_pid=$!
trap 'kill "${registry_pid}" 2>/dev/null || true' EXIT
attempts=0
until curl -fsS http://127.0.0.1:5055/v2/ >/dev/null 2>&1; do
  attempts=$((attempts + 1))
  if [ "${attempts}" -ge 30 ]; then
    cat "${workdir}/registry.log" >&2
    exit 1
  fi
  sleep 1
done

"${workdir}/crane" copy "registry.k8s.io/pause:${image_version}" \
  "127.0.0.1:5055/pause:${image_version}" --insecure --platform "linux/${TARGETARCH}"

mkdir -p /payload
cp -a /tmp/registry-data /payload/registry
