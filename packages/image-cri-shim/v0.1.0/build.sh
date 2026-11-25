#!/bin/sh
set -eu

# Current sealos releases validate the CRI v1 image service, but the published
# image-cri-shim release archive only implements the legacy v1alpha2 API.
# Build the shim from a pinned public sealos commit that contains the CRI v1
# implementation instead of relying on a release binary.
sealos_repo=${SEALOS_REPO:-https://github.com/labring/sealos.git}
sealos_ref=${SEALOS_REF:-fe2f81d7382502b4b0c835fe26ddf230f1465f38}
src_dir=${SEALOS_SRC_DIR:-/src/sealos}

if [ ! -f "${src_dir}/lifecycle/go.mod" ]; then
  apk add --no-cache ca-certificates git
  mkdir -p "${src_dir}"
  git init -q "${src_dir}"
  git -C "${src_dir}" remote add origin "${sealos_repo}"
  git -C "${src_dir}" sparse-checkout init --cone
  git -C "${src_dir}" sparse-checkout set lifecycle
  git -C "${src_dir}" fetch --depth 1 --filter=blob:none origin "${sealos_ref}"
  git -C "${src_dir}" checkout --detach FETCH_HEAD
fi

mkdir -p /payload
cd "${src_dir}/lifecycle"
GOWORK=off CGO_ENABLED=0 GOOS=linux GOARCH="${TARGETARCH}" \
  go build -buildvcs=false -trimpath -ldflags='-s -w' \
  -o /payload/image-cri-shim ./cmd/image-cri-shim
