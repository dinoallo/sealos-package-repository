# KubeBlocks v0.9.3 (core)

This package installs the KubeBlocks v0.9.3 operator and its control-plane
addons on a cluster provisioned by the `platform` distribution. Like the
`v0.8.2` package it only ships the KubeBlocks core; none of the database addon
images are bundled.

## Source

The chart and the control-plane images come from the `fix/v0.9.3` branch of
`github.com/dinoallo/kubeblocks` (upstream v0.9.3 plus operator fixes for
`controllers/apps`, `pkg/controller`, `pkg/lorry`, data protection and a
manual `cmd/upgrader` for v0.8.x to v0.9.3 upgrades):

| Artifact | Source | Pinned at |
| --- | --- | --- |
| Helm chart (`charts/kubeblocks`) | `deploy/helm` of the fork | commit `f165b4fe45c413d94ab0f86001eb2c6a433d338d`, `version`/`appVersion` set to `0.9.3` as the upstream release flow does |
| `kubeblocks`, `kubeblocks-tools`, `kubeblocks-datascript`, `kubeblocks-dataprotection` | `docker/Dockerfile*` of the fork, built by its `release-image.yml` workflow | tag `v0.9.3` |
| `kbcli` | upstream `apecloud/kbcli` v0.9.3 release | sha256 from `kbcli-checksums.txt` in `build.sh` |
| `kubeblocks-charts`, `snapshot-controller`, `datasafed` | upstream `apecloud/*` images | `0.9.3`, `v6.2.1`, `0.2.0` |

The fork images are expected at `ghcr.io/dinoallo/<name>:v0.9.3`, which is
where the fork's `release-image.yml` workflow publishes them. The workflow
builds all four images for `linux/amd64` and `linux/arm64`, tags them with its
`release_version` input and passes `VERSION`/`GIT_VERSION`/`GIT_COMMIT` to the
Dockerfiles. To publish them: push the `fix/v0.9.3` branch (it has to contain
the commit that adds `kubeblocks-dataprotection` to the workflow), dispatch
`release-image.yml` with `release_version=v0.9.3`, and make the four GHCR
packages public: `build.sh` copies them anonymously, so the CI workflow for
this package fails until they are. For a local build against a private registry
that serves the same tags, pass
`--build-arg FORK_IMAGE_REPO=<registry>/<namespace>`; it only rewrites the
`ghcr.io/dinoallo` prefix of `images.txt`.

## What gets installed

- KubeBlocks CRDs (`charts/kubeblocks/crds`, one file per CRD), applied
  explicitly before Helm because Helm only installs `crds/` on a fresh
  install. The CSI snapshot CRDs the chart also carries under
  `crds/snapshot/` are not applied here: they come from the `snapshot-crds`
  package this package depends on, which shares them with `openebs`.
- The `kubeblocks` Helm release in `kb-system` with
  `values/kubeblocks-values.yaml` applied for tolerations and resources.
- The built-in `snapshot-controller` addon, enabled by the chart and waited for.
- `kbcli` v0.9.3, installed as `/usr/bin/kbcli` on the control-plane node
  that runs the hook.

## Bundled images

`images.txt` lists the images copied into the package at build time. They are
served from the in-cluster registry after `image-cri-shim` rewrites the chart's
upstream references to `sealos.hub:<port>`:

| Upstream reference | Repository served by `sealos.hub` |
| --- | --- |
| `ghcr.io/dinoallo/kubeblocks:v0.9.3` | `dinoallo/kubeblocks` |
| `ghcr.io/dinoallo/kubeblocks-tools:v0.9.3` | `dinoallo/kubeblocks-tools` |
| `ghcr.io/dinoallo/kubeblocks-datascript:v0.9.3` | `dinoallo/kubeblocks-datascript` |
| `ghcr.io/dinoallo/kubeblocks-dataprotection:v0.9.3` | `dinoallo/kubeblocks-dataprotection` |
| `docker.io/apecloud/kubeblocks-charts:0.9.3` | `apecloud/kubeblocks-charts` |
| `docker.io/apecloud/snapshot-controller:v6.2.1` | `apecloud/snapshot-controller` |
| `docker.io/apecloud/datasafed:0.2.0` | `apecloud/datasafed` |

The registry payload is stored under `opt/sealos/payload/registry` instead of
`/registry` so sealos does not mirror the bundle into the cluster rootfs a
second time. `package-init.sh` copies it into `registryData` (default
`/var/lib/registry`) on the node that `sealos.hub` resolves to.

`.sealignore` lists the chart's default `image.*` references (the upstream
images on the Aliyun registry, tagged with the chart `appVersion`). `sealos
build` parses `charts/` in the build context and would otherwise pull those
unrelated upstream images into a `registry/` directory in the context. Keep it
in sync when the chart `appVersion` or `image.repository` values change.

## Differences from the v0.8.2 package

- The chart ships CRDs as one file per CRD under `crds/` (including the CSI
  snapshot CRDs in `crds/snapshot/`), so the hook iterates over the files
  instead of applying a single `kubeblocks_crds.yaml`. Both versions now leave
  the snapshot CRDs to the `snapshot-crds` package.
- `kbcli` is downloaded from the upstream release in `build.sh` rather than
  copied from a prebuilt KubeBlocks image, because the fork does not publish
  such an image.
- `dataProtection` is enabled by default and its image plus `datasafed` are
  bundled. The chart's `keepAddons` default is `true`: Addon custom resources
  and the `*-chart-kubeblocks-values` configmaps are annotated with
  `helm.sh/resource-policy: keep`, so they survive `helm uninstall` and there
  is no pre-delete job that disables the addons.
- Upgrading an existing v0.8.x release in place is not done by this package:
  the fork ships a manual `cmd/upgrader` for that (`./upgrader -modules
  core,dbfix`, see `cmd/upgrader/docs/upgrader.md`). To move a cluster that has
  the v0.8.2 package installed to v0.9.3 without it, run the v0.8.2 clean hook
  first and then install this package.

## Not included

Database addons and their runtime images are intentionally left out, matching
the `sealos-pro` layout where each addon is its own cluster image. The addon
chart archive shipped in `apecloud/kubeblocks-charts` registers every built-in
addon, and the addon controller auto-enables the ones listed in
`autoInstalledAddons`. Those releases only contain custom resources such as
ClusterDefinitions; creating a database cluster from one of them pulls its
runtime images, which this package does not provide, so an offline cluster
needs internet access or the matching addon images first. Add addons as
separate packages that `dependsOn` this one and bundle their images.

## Hooks

- `package-init.sh` (`init` label and image `CMD`) runs on every host because
  the image is rootfs-typed. The node behind `sealos.hub` seeds the registry,
  the first control-plane node by name applies CRDs and Helm, and waits for the
  `snapshot-controller` addon. Other hosts exit immediately.
- `package-clean.sh` uninstalls the release and the `kb-addon-*` releases
  without waiting (Helm would block on the kept resources until its timeout),
  waits for the operator pods to go away, strips the operator finalizers from
  every custom resource, deletes the Addon objects, the KubeBlocks CRDs and
  finally the Helm-managed leftovers in `kb-system`. The CSI snapshot CRDs
  stay: they belong to the `snapshot-crds` package, whose cleanup hook the
  reset runs afterwards.
  Persistent volumes of database clusters are left in place. Bundled images
  stay in the shared registry.

## License

The vendored chart is distributed under the AGPL-3.0 (`LICENSE.md`, copied
from the fork).
