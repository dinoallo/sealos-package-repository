#!/bin/sh
set -eu

# Registry serving the fork's control-plane images (default: where the fork's
# release-image.yml workflow publishes them). Must match the prefix used in
# images.txt so the rewrite below stays a no-op when unset.
fork_image_repo=${FORK_IMAGE_REPO:-ghcr.io/dinoallo}

crane_version=v0.20.2
registry_version=2.8.3
kbcli_version=0.9.3
case "${TARGETARCH}" in
  amd64)
    crane_archive=go-containerregistry_Linux_x86_64.tar.gz
    crane_sha256=c14340087103ba9dadf61d45acd20675490fd0ccbd56ac7901fc1b502137f44b
    registry_archive=registry_2.8.3_linux_amd64.tar.gz
    registry_sha256=b1f750ecbe09f38e2143e22c61a25e3da2afe1510d9522859230b480e642ceff
    kbcli_archive=kbcli-linux-amd64-v${kbcli_version}.tar.gz
    kbcli_sha256=959cb96a152d0382866615d701a41d5015c010584a312185d562c9e89c11ae0a
    kbcli_dir=linux-amd64
    ;;
  arm64)
    crane_archive=go-containerregistry_Linux_arm64.tar.gz
    crane_sha256=aff0db48825124c9331ea310057214bd4e92c01aa2e414d539e9659841d9422a
    registry_archive=registry_2.8.3_linux_arm64.tar.gz
    registry_sha256=7d2252eeeac97dd60fb9b36bebd15b95d7f947c4c82b8e0824cb55233ece9cd0
    kbcli_archive=kbcli-linux-arm64-v${kbcli_version}.tar.gz
    kbcli_sha256=0c80c385f51e8b1ac3a97073baa302fdbecce6c0b9cc4b56888f2b19ff7d0ff1
    kbcli_dir=linux-arm64
    ;;
  *)
    echo "unsupported TARGETARCH: ${TARGETARCH}" >&2
    exit 1
    ;;
esac

apk add --no-cache ca-certificates curl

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

# kbcli is installed on the control-plane node by package-init.sh. The
# upstream v0.9.3 release binary is used; its sha256 is pinned from the
# release's kbcli-checksums.txt.
curl -fsSL --retry 3 \
  "https://github.com/apecloud/kbcli/releases/download/v${kbcli_version}/${kbcli_archive}" \
  -o "${bundle}/kbcli.tgz"
printf '%s  %s\n' "${kbcli_sha256}" "${bundle}/kbcli.tgz" | sha256sum -c -
mkdir -p /payload/opt
tar -xzf "${bundle}/kbcli.tgz" -C "${bundle}" "${kbcli_dir}/kbcli"
install -m 0755 "${bundle}/${kbcli_dir}/kbcli" /payload/opt/kbcli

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

# Copy the KubeBlocks control-plane images into the registry layout that
# package-init.sh seeds into the in-cluster registry. The destination names
# match what image-cri-shim asks for after rewriting the chart's ghcr.io and
# docker.io references to sealos.hub:<port>.
sed "s|^ghcr.io/dinoallo|${fork_image_repo}|" /images.txt > "${bundle}/images.txt"
while read -r source target; do
  case "${source}" in
    ""|\#*) continue ;;
  esac
  # GHCR occasionally answers anonymous token requests with a redirect loop;
  # retry a few times before giving up.
  attempt=1
  until "${bundle}/crane" copy "${source}" "127.0.0.1:5055/${target}" \
    --insecure --platform "linux/${TARGETARCH}" </dev/null; do
    if [ "${attempt}" -ge 5 ]; then
      echo "copying ${source} failed after ${attempt} attempts" >&2
      exit 1
    fi
    sleep $((attempt * 10))
    attempt=$((attempt + 1))
  done
done < "${bundle}/images.txt"

mkdir -p /payload/opt/sealos/payload
cp -a /tmp/registry-data /payload/opt/sealos/payload/registry
