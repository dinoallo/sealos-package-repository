# Package Repository Example

[简体中文](README.zh-CN.md)

This directory is a documentation-only example of the repository layout used by Sealos. It is not embedded in the
Sealos binary and is not used as a runtime fallback.

```text
package-repository/
├── distributions/
│   ├── demo/
│   │   └── v0.1.0.yaml
│   ├── platform/
│   │   └── v0.1.0.yaml
│   └── cloud-pro/
│       └── v5.1.2-rc6.yaml
└── packages/
    ├── cilium/
    │   └── v1.17.1.yaml
    ├── containerd/
    │   └── v1.yaml
    ├── demo-web/
    │   └── v0.1.0.yaml
    ├── kubernetes/
    │   └── v1.28.15.yaml
    └── registry/
        └── v1.yaml
```

## Architecture

The repository has two layers:

### Package manifests (`packages/<name>/<version>.yaml`)

Package manifests are **pure metadata** — they only describe the package identity and its dependencies.
They no longer contain `remote`, `source`, or `sources` fields. The decision of _how_ to obtain a package
(remote image vs. source build) is made at the distribution level.

```yaml
name: kubernetes
version: v1.28.15
dependsOn:
  - slot: containerd
    version: ">=v1 <v2"
  - slot: registry
    version: ">=v1 <v2"
```

### Distribution manifests (`distributions/<name>/<version>.yaml`)

Distribution manifests select which packages to include and, optionally, which pre-built images to use.
The `packageRepo` field points to the Git repository (or local path) where the package definitions live.
Each package entry is either a plain reference (source build) or a reference with a `remote.image`
(pre-built image).

```yaml
name: platform
version: v0.1.0
description: Example distribution with independently owned system packages
packageRepo: https://github.com/dinoallo/sealos-package-repository.git
packages:
  - ref: containerd@v1
  - ref: registry@v1
  - ref: kubernetes@v1.28.15
  - ref: cilium@v1.17.1
```

For remote-only distributions (e.g., `cloud-pro@v5.1.2-rc6`), each package entry includes a
`remote.image` that references the pre-built OCI image:

```yaml
packages:
  - ref: cilium@v1.16.9
    remote:
      image: ghcr.io/sealos-apps/sealos-pro:cilium-v1.16.9
  - ref: kubernetes@v1.28.15-sealos-pro
    remote:
      image: ghcr.io/sealos-apps/sealos-pro:kubernetes-v1.28.15
```

### Resolution modes

The CLI supports three resolution modes:

- **`source`** — builds all packages from source (requires `packageRepo`)
- **`remote`** — pulls all packages from their `remote.image` (no `packageRepo` needed)
- **`hybrid`** — uses `remote.image` when available, falls back to source build

## Build context

Package build contexts live alongside their metadata in `packages/<name>/<version>/`. For example,
`packages/cilium/v1.17.1/` contains the `Kubefile` and any other files needed to build the package
image. The source build system uses these directories when `packageRepo` is provided.

## Usage

Use this repository directly as the package repository:

```shell
sealos distribution list \
  --repo https://github.com/dinoallo/sealos-package-repository.git

sealos distribution show demo@v0.1.0 \
  --repo https://github.com/dinoallo/sealos-package-repository.git
```

The Sealos Pro rc6 SOTW is available as `cloud-pro@v5.1.2-rc6` and is the default distribution for the native installer:

```shell
sealos distribution validate cloud-pro@v5.1.2-rc6 \
  --repo https://github.com/dinoallo/sealos-package-repository.git
```

For an integration environment with a local registry mirror, edit the distribution manifest's
`remote.image` fields in a private repository cache or use a separate local repository; the canonical
fixture remains portable.

The image and Git URL are placeholders. Replace them with images and source repositories that exist
in the target environment before installing or building from this example.
