# Sealos Package Repository

[简体中文](README.zh-CN.md)

This repository currently maintains one distribution: `platform`. Other
distributions and packages will be added after the Sealos distribution
workflow is stable.

## Repository Layout

```text
sealos-package-repository/
├── distributions/
│   └── platform/
│       └── v0.1.0.yaml
└── packages/
    ├── cilium/
    │   ├── v1.17.1.yaml
    │   └── v1.17.1/              # build context
    ├── containerd/
    │   ├── v1.yaml
    │   └── v1/                   # build context
    ├── kubernetes/
    │   ├── v1.28.15.yaml
    │   └── v1.28.15/             # build context
    └── registry/
        ├── v1.yaml
        └── v1/                   # build context
```

The `platform@v0.1.0` manifest selects these exact package references and
assigns their remote images. Package manifests contain only package metadata
and dependency constraints. Build contexts remain next to their package
metadata and contain the `Kubefile` and lifecycle assets.

The installation order is determined by the dependency graph:

```text
containerd -> registry -> kubernetes -> cilium
```

The package repository URL is recorded in the distribution manifest as
`packageRepo`. Remote package installation uses the images selected by the
distribution; source-mode builds use the package build contexts. The current
source-mode resolver should be given a local checkout of this repository;
remote Git source cloning is not part of the stable workflow yet.

## Distribution Manifest

The current manifest follows the distribution-level acquisition model:

```yaml
name: platform
version: v0.1.0
packageRepo: https://github.com/dinoallo/sealos-package-repository.git
packages:
  - ref: containerd@v1
    remote:
      image: ghcr.io/dinoallo/sealos-platform/containerd:v1
```

Package versions are immutable. Publish a new package version when its
metadata or build context changes, and publish a new distribution version when
the selected package set or remote image mapping changes.

The platform build contexts include package initialization and cleanup hooks.
Build and publish the four remote images before using remote installation
mode; local builds alone do not publish images to GHCR.

## GitHub Package Workflows

Each platform package has a GitHub Actions workflow. A push to `master` that
changes a package build context, or a manual workflow dispatch, builds the
package for `amd64` and `arm64`, pushes architecture-specific images, and
publishes the multi-architecture image selected by the distribution manifest.

The workflows publish to:

```text
ghcr.io/<repository-owner>/sealos-platform/<package>:<version>
```

After the first publish, set each GHCR package to public in its package
settings so users can pull it during remote installation. The workflows use
the repository `GITHUB_TOKEN` with `packages: write` and do not change package
visibility.
