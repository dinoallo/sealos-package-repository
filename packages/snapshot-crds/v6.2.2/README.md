# snapshot-crds v6.2.2

This package applies the CSI volume snapshot CRDs of the
`snapshot.storage.k8s.io` API group that several packages share: `kubeblocks`
(its `snapshot-controller` addon) and `openebs` (the `csi-snapshotter` sidecars
of the LVM driver and of `nfs-csi`). Owning them in one place means that no
package deletes CRDs another one still uses, and that no package fails an
upgrade because the CRDs already exist without Helm ownership metadata.

## Content

`manifests/` holds the three files of
[`kubernetes-csi/external-snapshotter` v6.2.2](https://github.com/kubernetes-csi/external-snapshotter/tree/v6.2.2/client/config/crd)
unchanged: `volumesnapshots`, `volumesnapshotclasses` and
`volumesnapshotcontents` (API version `v1` served, `v1beta1` not served). This
is the generation KubeBlocks ships in its chart (`crds/snapshot`) and that
csi-driver-nfs 4.12.1 bundles, so it is the one every consumer in this
repository has been tested with. Newer external-snapshotter releases change
the CRDs in more than additive ways (v8 replaces `oneOf` with CEL validation
rules that make several fields immutable), so moving to them is a deliberate
new version of this package rather than a patch.

## Dependencies

The package depends on `kubernetes` for the API server and `kubectl`. Packages
that need the snapshot CRDs declare `dependsOn: snapshot-crds >=v6.2 <v7` and
have to be listed together with it in the distribution manifest: the resolver
only orders the packages a manifest selects, it does not add dependencies on
its own.

```yaml
packages:
  - ref: snapshot-crds@v6.2.2
    remote:
      image: ghcr.io/<owner>/sealos-platform/snapshot-crds:v6.2.2
  - ref: kubeblocks@v0.9.3
    remote:
      image: ghcr.io/<owner>/sealos-platform/kubeblocks:v0.9.3
```

## Hooks

- `package-init.sh` (`init` label and image `CMD`) runs on every host because
  the image is rootfs-typed; only the first control-plane node by name applies
  the CRDs with `kubectl apply` and waits until they are established. The
  apply leaves labels and annotations set by other installers in place and
  never removes schema fields.
- `package-clean.sh` strips the finalizers of the snapshot objects (the
  controller that would remove them is gone by then), deletes the three CRDs
  with all their objects and leaves the snapshots on the storage systems
  alone. `sealos distribution reset` runs it after the cleanup hooks of the
  packages that depend on it.

## License

The CRDs come from `kubernetes-csi/external-snapshotter`, Apache-2.0; see
`LICENSE.md`.
