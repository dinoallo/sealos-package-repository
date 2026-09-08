# Package Repository Example

[简体中文](README.zh-CN.md)

This directory is a documentation-only example of the repository layout used by Sealos. It is not embedded in the
Sealos binary and is not used as a runtime fallback.

```text
package-repository/
├── distributions/
│   ├── demo/
│   │   └── v0.1.0.yaml
│   └── platform/
│       └── v0.1.0.yaml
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

The distribution manifest selects exact package references. The package manifest under `packages/` is the source of
truth for the image, dependencies, and build sources. Package versions should be immutable; publish a new version
when a package definition changes.

The `platform@v0.1.0` manifest is a minimal example where `containerd`, `registry`, `kubernetes`, and `cilium` are
separate packages. Their reusable package definitions are stored under `packages/`. `dependsOn` controls their
installation and reverse cleanup order; omitting it means that a package has no dependencies.

The platform package build contexts include an executable cleanup hook at
`/opt/sealos/package-clean.sh` and the OCI label `sealos.io/package-clean`. The `remote.image` values use
`ghcr.io/dinoallo/sealos-platform/...` as their publication targets. Build and publish these images before using the
remote installation mode; local builds alone do not make them available from GHCR.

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

The rc6 manifest follows the official image references from the Sealos Pro v5.1.2-rc6 bundle. Cloud application
packages also point to their source contexts in the `v5.1.2-rc6` Git tag of `labring/sealos`; the infrastructure
packages remain remote-only because the bundle does not publish their source trees. Use `--package-mode hybrid` to
build source-backed Cloud packages while using the bundle images for the remaining packages.

For an integration environment with a local registry mirror, edit the manifest's `remote.image` fields in a private
repository cache or use a separate local repository; the canonical fixture remains portable.

The image and Git URL are placeholders. Replace them with images and source repositories that exist in the target
environment before installing or building from this example.
