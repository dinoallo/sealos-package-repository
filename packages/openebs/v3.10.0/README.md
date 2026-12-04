# OpenEBS v3.10.0

This package installs OpenEBS 3.10.0 from the `sealos-pro` `openebs` cluster
image onto a cluster provisioned by the `platform` distribution. It offers the
same two storage modes as the cluster image: the hostpath localpv provisioner
(default) or the LVM local PV driver, plus the `csi-driver-nfs` release without
a StorageClass for external NFS servers.

## Source

The charts are the ones vendored in `sealos-pro` at commit `473f4d6b`
(`openebs/v3.10.0/charts`): the OpenEBS 3.10.0 umbrella chart with its
subcharts (localpv-provisioner 3.5.0, lvm-localpv 1.4.0, openebs-ndm 2.1.0,
cstor, jiva, zfs-localpv, nfs-provisioner) and csi-driver-nfs 4.12.1. The
`fix-charts` patch of the cluster image is applied to the vendored
`lvm-localpv` templates: `priorityClassName` is set unconditionally, so the LVM
node DaemonSet and controller StatefulSet run with `system-node-critical` even
though the chart does not create that PriorityClass. Only `localpv-provisioner`,
`lvm-localpv` and `csi-driver-nfs` are ever enabled; the other engines are
kept because the umbrella chart lists them as dependencies.

## Storage modes

The mode is selected with environment variables instead of the `global.yaml`
of the sealos-pro installer:

| Variable | Default | Meaning |
| --- | --- | --- |
| `OPENEBS_LVM_VG_NAME` | empty | LVM volume group behind the fixed StorageClasses `openebs-backup` and `openebs-vg-lvm` (default class). Empty selects the hostpath mode. |
| `OPENEBS_LVM_VOLUME_GROUPS` | empty | Extra LVM StorageClasses, comma separated `<storageClassName>:<volumeGroup>`. Requires `OPENEBS_LVM_VG_NAME`; `openebs-backup` and `openebs-vg-lvm` are reserved. |
| `OPENEBS_STORAGE_PREFIX` | `/data/openebs` | Base directory of the hostpath provisioner (`<prefix>/local`) and of the `openebs-backup` hostpath class (`<prefix>/backup`). |
| `OPENEBS_NFS_CSI` | `true` | Set to `false` to skip the `nfs-csi` release. |
| `OPENEBS_NAMESPACE` | `openebs` | Namespace of both releases. |
| `HELM_OPTS` | empty | Extra arguments appended to both Helm commands. |

Hostpath mode enables `localprovisioner` with `openebs-hostpath` as the default
StorageClass and adds the `openebs-backup` hostpath class. LVM mode disables
`localprovisioner`, enables `lvm-localpv` and creates the LVM StorageClasses
with `provisioner: local.csi.openebs.io`, `storage: lvm` and `shared: "yes"`.
As in sealos-pro, the volume group must already exist on the nodes; all data on
it is managed by OpenEBS and LVM volumes are erased together with their PVs.
The mode can be switched on an existing install: the hook replaces the
StorageClasses it created for the other mode and creates the LVM CRDs, which
Helm only installs on a fresh install.

## Bundled images

`images.txt` lists the images copied into the package at build time; they cover
both storage modes and the `nfs-csi` release, and are served from the in-cluster
registry after `image-cri-shim` rewrites the chart references to
`sealos.hub:<port>`:

| Upstream reference | Repository served by `sealos.hub` |
| --- | --- |
| `docker.io/openebs/provisioner-localpv:3.5.0` (hostpath mode) | `openebs/provisioner-localpv` |
| `docker.io/openebs/linux-utils:3.5.0` (hostpath helper pod) | `openebs/linux-utils` |
| `docker.io/openebs/lvm-driver:1.4.0` (LVM node, controller, plugin) | `openebs/lvm-driver` |
| `registry.k8s.io/sig-storage/{csi-node-driver-registrar:v2.8.0, csi-provisioner:v3.5.0, csi-resizer:v1.8.0, csi-snapshotter:v6.2.2, snapshot-controller:v6.2.2}` (LVM CSI sidecars) | `sig-storage/*` |
| `registry.k8s.io/sig-storage/nfsplugin:v4.12.1`, `livenessprobe:v2.17.0`, `csi-node-driver-registrar:v2.15.0`, `csi-provisioner:v5.3.0`, `csi-resizer:v1.14.0`, `csi-snapshotter:v8.3.0` (`nfs-csi`) | `sig-storage/*` |

The registry payload is stored under `opt/sealos/payload/registry` instead of
`/registry` so sealos does not mirror the bundle into the cluster rootfs a
second time. `package-init.sh` copies it into `registryData` (default
`/var/lib/registry`) on the node that `sealos.hub` resolves to.

The charts live in a `helm/` directory of the build context on purpose. `sealos
build` renders every chart under `charts/` with its default values and pulls the
referenced images into the context; for this chart that would bundle the
default-enabled engines (NDM, cstor, jiva, ...) that the package never deploys.

## Differences from the sealos-pro cluster image

- Configuration comes from environment variables (see above) rather than
  `/root/.sealos/cloud/values/global.yaml` and the installer's `tools.sh`.
- The image bundle is the curated list in `images.txt`; the cluster image only
  listed `linux-utils` in `images/shim` and relied on `sealos build` rendering
  the chart with default values for the rest.
- The `fix-charts` patch is applied to the vendored chart at build time instead
  of copying the templates around in the entrypoint. The LVM CRDs stay in the
  `crds/` directory of the `lvm-localpv` subchart (install-only, like the
  cluster image's copy into the umbrella chart's `crds/` directory), so the
  copy is not needed.
- The CSI snapshot CRDs are never owned by a Helm release. Both the LVM
  controller and `nfs-csi` run a `csi-snapshotter` sidecar that needs them, but
  the same CRDs are shared with KubeBlocks, and Helm refuses to upgrade over
  CRDs another component created. `lvm-localpv.crd.volumeSnapshot` is
  therefore set to `false` in `values/openebs-values.yaml` and
  `package-init.sh` creates them from `manifests/crd-csi-snapshot.yaml` (the
  copies of the `csi-driver-nfs` chart) only when missing, marked with the
  annotation `openebs.sealos.io/package=openebs`. The install order relative
  to KubeBlocks does not matter in either direction.
- `package-clean.sh` removes both releases, the StorageClasses the hook created
  and the snapshot CRDs it created itself (the annotated ones). Persistent
  volumes, the data on the nodes, the LVM volumes and the install-only LVM
  CRDs that record them are left in place, as is the namespace, so a reinstall
  adopts the existing volumes.

## Hooks

- `package-init.sh` (`init` label and image `CMD`) runs on every host because
  the image is rootfs-typed. The node behind `sealos.hub` seeds the registry,
  the first control-plane node by name installs (or upgrades) the `openebs`
  release, applies the StorageClasses of the selected mode and installs the
  `nfs-csi` release. Other hosts exit immediately.
- `package-clean.sh` uninstalls `nfs-csi` and `openebs` without waiting, strips
  the finalizers of the LVM custom resources that are already being deleted
  (the operator that would remove them is gone), deletes the labelled
  StorageClasses, the unused NDM CRDs and the annotated snapshot CRDs.
  Bundled images stay in the shared registry.

## Host ports of the nfs-csi liveness probes

The `csi-driver-nfs` chart hardcodes `hostNetwork: true` for both the
controller and the node plugin, whose `liveness-probe` sidecars listen on
`127.0.0.1:29652` and `127.0.0.1:29653`. These ports must not be handed out as
ephemeral client ports, otherwise the probe cannot bind and the sidecar stays
in `CrashLoopBackOff` for as long as the connection lives (the `nfs` container
is restarted by kubelet once its own probe fails). The `kubernetes` package of
this repository currently sets `net.ipv4.ip_local_port_range = 1024 65535`,
which exposes them; the sealos-pro `kubernetes` image uses `50001 65535`.
Either narrow the range the same way or add `29652,29653` to
`net.ipv4.ip_local_reserved_ports` in the `kubernetes` package. The package
does not change host sysctls itself.

## License

`LICENSE.md` is the Sealos Sustainable Use License of `sealos-pro`, where the
charts and configuration of this package come from; the OpenEBS charts
themselves are Apache-2.0.
