# KubeBlocks v0.8.2 (core)

This package installs the KubeBlocks operator and its control-plane addons on a
cluster provisioned by the `platform` distribution. It is the package-repository
counterpart of the `kubeblocks/v0.8.2` cluster image in `sealos-pro`, reduced to
the KubeBlocks core: none of the database addon images are bundled.

## What gets installed

- KubeBlocks CRDs (`charts/kubeblocks/crds`). The CSI snapshot CRDs the
  `snapshot-controller` addon needs come from the `snapshot-crds` package this
  package depends on.
- The `kubeblocks` Helm release in `kb-system` (chart 0.8.2 from
  `docker.io/labring/kubeblocks:v0.8.2`, operator images from the
  `ghcr.io/labring/*:polardb-pg-ha-0.8.4` fork), with `values/kubeblocks-values.yaml`
  applied for tolerations and resources.
- The built-in `snapshot-controller` addon, enabled by the chart and waited for.
- `kbcli` from the upstream image, installed as `/usr/bin/kbcli` on the
  control-plane node that runs the hook.

## Bundled images

`images.txt` lists the images copied into the package at build time. They are
served from the in-cluster registry after `image-cri-shim` rewrites the chart's
upstream references to `sealos.hub:<port>`:

| Upstream reference | Repository served by `sealos.hub` |
| --- | --- |
| `ghcr.io/labring/kubeblocks:polardb-pg-ha-0.8.4` | `labring/kubeblocks` |
| `ghcr.io/labring/kubeblocks-tools:polardb-pg-ha-0.8.4` | `labring/kubeblocks-tools` |
| `ghcr.io/labring/kubeblocks-datascript:polardb-pg-ha-0.8.4` | `labring/kubeblocks-datascript` |
| `ghcr.io/labring/kubeblocks-dataprotection:polardb-pg-ha-0.8.4` | `labring/kubeblocks-dataprotection` |
| `docker.io/apecloud/kubeblocks-charts:0.8.2` | `apecloud/kubeblocks-charts` |
| `docker.io/apecloud/snapshot-controller:v6.2.1` | `apecloud/snapshot-controller` |
| `docker.io/apecloud/datasafed:0.1.0` | `apecloud/datasafed` |

The registry payload is stored under `opt/sealos/payload/registry` instead of
`/registry` so sealos does not mirror the bundle into the cluster rootfs a
second time. `package-init.sh` copies it into `registryData` (default
`/var/lib/registry`) on the node that `sealos.hub` resolves to.

## Not included

Database addons and their runtime images are intentionally left out, matching
the `sealos-pro` layout where each addon is its own cluster image:
`apecloud-mysql`, `postgresql`, `mongodb`, `redis`, `csi-s3`, the PolarDB and
FerretDB addons, `migration` (`dt-platform`), and the `kubeblocks-kafka`,
`kubeblocks-clickhouse`, `kubeblocks-milvus`, `kubeblocks-weaviate` and
`kubeblocks-polardbx` packages. The addon chart archive shipped in
`apecloud/kubeblocks-charts` still registers every built-in addon, and the
addon controller auto-enables the ones marked `autoInstall` (apecloud-mysql,
postgresql, redis, mongodb, kafka, pulsar, clickhouse). Those releases only
contain custom resources such as ClusterDefinitions; creating a database
cluster from one of them pulls its runtime images, which this package does not
provide, so an offline cluster needs internet access or the matching addon
images first. Add addons as separate packages that `dependsOn` this one and
bundle their images; the addons are already enabled, so no extra `kbcli addon
enable` step is needed unless an addon is disabled on purpose.

## Hooks

- `package-init.sh` (`init` label and image `CMD`) runs on every host because
  the image is rootfs-typed. The node behind `sealos.hub` seeds the registry,
  the first control-plane node by name applies CRDs and Helm, and waits for the
  `snapshot-controller` addon. Other hosts exit immediately.
- `package-clean.sh` uninstalls the release and the addon releases, then deletes
  the KubeBlocks CRDs with all custom resources. The CSI snapshot CRDs stay;
  they belong to the `snapshot-crds` package. Persistent volumes of database
  clusters are left in place. Bundled images stay in the shared registry.
