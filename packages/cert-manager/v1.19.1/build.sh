#!/bin/sh
set -eu

helm_version=3.16.2
crane_version=v0.20.2
registry_version=2.8.3
case "${TARGETARCH}" in
  amd64)
    helm_checksum=9318379b847e333460d33d291d4c088156299a26cd93d570a7f5d0c36e50b5bb
    crane_archive=go-containerregistry_Linux_x86_64.tar.gz
    crane_sha256=c14340087103ba9dadf61d45acd20675490fd0ccbd56ac7901fc1b502137f44b
    registry_archive=registry_2.8.3_linux_amd64.tar.gz
    registry_sha256=b1f750ecbe09f38e2143e22c61a25e3da2afe1510d9522859230b480e642ceff
    ;;
  arm64)
    helm_checksum=1888301aeb7d08a03b6d9f4d2b73dcd09b89c41577e80e3455c113629fc657a4
    crane_archive=go-containerregistry_Linux_arm64.tar.gz
    crane_sha256=aff0db48825124c9331ea310057214bd4e92c01aa2e414d539e9659841d9422a
    registry_archive=registry_2.8.3_linux_arm64.tar.gz
    registry_sha256=7d2252eeeac97dd60fb9b36bebd15b95d7f847c4c82b8e0824cb55233ece9cd0
    ;;
  *)
    echo "unsupported TARGETARCH: ${TARGETARCH}" >&2
    exit 1
    ;;
esac

apk add --no-cache ca-certificates curl tar gzip

bundle=/tmp/image-bundle
mkdir -p "${bundle}" /tmp/helm /tmp/registry-data

helm_archive="helm-v${helm_version}-linux-${TARGETARCH}.tar.gz"
curl -fsSL --retry 3 "https://get.helm.sh/${helm_archive}" -o "/tmp/${helm_archive}"
printf '%s  %s\n' "${helm_checksum}" "/tmp/${helm_archive}" | sha256sum -c -
tar -xzf "/tmp/${helm_archive}" -C /tmp/helm
install -m 0755 "/tmp/helm/linux-${TARGETARCH}/helm" "${bundle}/helm"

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

# Render the chart with the package values so template breakage fails the
# build instead of the first install.
"${bundle}/helm" template cert-manager /helm/cert-manager \
  --namespace cert-manager -f /values/cert-manager-values.yaml \
  --set crds.enabled=true >/dev/null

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

# Copy the images into the registry layout that package-init.sh seeds into
# the in-cluster registry. The destination names match what image-cri-shim
# asks for after rewriting the chart's docker.io and quay.io references.
while read -r source target; do
  case "${source}" in
    ""|\#*) continue ;;
  esac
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
done < /images.txt

mkdir -p /payload/opt/sealos/payload
cp -a /tmp/registry-data /payload/opt/sealos/payload/registry
