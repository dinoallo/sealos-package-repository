# Sealos Package Repository

[简体中文](README.zh-CN.md)

This repository currently maintains the `platform` distribution in two
versions: `platform@v0.1.0` selects the six infrastructure packages, and
`platform@v0.2.0` adds `snapshot-crds`, `openebs`, `metrics-server` and
`cert-manager`. The optional `kubeblocks` and `higress` packages build on the
same slots and are not selected by a distribution yet. Other distributions and
packages will be added after the Sealos distribution workflow is stable.

## Repository Layout

```text
sealos-package-repository/
├── distributions/
│   └── platform/
│       ├── v0.1.0.yaml
│       └── v0.2.0.yaml
├── examples/
│   └── platform/
│       └── install.yaml
└── packages/
    ├── cilium/
    │   ├── v1.17.1.yaml
    │   └── v1.17.1/              # build context
    ├── containerd/
    │   ├── v1.yaml
    │   └── v1/                   # build context
    ├── cert-manager/
    │   ├── v1.19.1.yaml
    │   └── v1.19.1/              # build context (platform v0.2.0)
    ├── image-cri-shim/
    │   ├── v0.1.0.yaml
    │   └── v0.1.0/               # build context
    ├── kubeblocks/
    │   ├── v0.8.2.yaml
    │   ├── v0.8.2/               # build context (not in platform yet)
    │   ├── v0.9.3.yaml
    │   └── v0.9.3/               # build context (not in platform yet)
    ├── openebs/
    │   ├── v3.10.0.yaml
    │   └── v3.10.0/              # build context (platform v0.2.0)
    ├── pause/
    │   ├── v3.9.yaml
    │   └── v3.9/                 # build context
    ├── kubernetes/
    │   ├── v1.28.15.yaml
    │   └── v1.28.15/             # build context
    ├── metrics-server/
    │   ├── v0.6.4.yaml
    │   └── v0.6.4/               # build context (platform v0.2.0)
    ├── higress/
    │   ├── v2.1.3.yaml
    │   └── v2.1.3/               # build context (not in platform yet)
    ├── registry/
    │   ├── v1.yaml
    │   └── v1/                   # build context
    └── snapshot-crds/
        ├── v6.2.2.yaml
        └── v6.2.2/               # build context (platform v0.2.0)
```

The `platform@v0.1.0` manifest selects the six infrastructure packages and
assigns their remote images. `platform@v0.2.0` adds `snapshot-crds`,
`openebs`, `metrics-server` and `cert-manager`; `higress@v2.1.3` is an add-on
package that depends on the `kubernetes` slot and is not selected by a
distribution yet. Package manifests contain only package metadata and
dependency constraints. Build contexts remain next to their package metadata
and contain the `Kubefile` and lifecycle assets.

The installation order is determined by the dependency graph:

```text
containerd -> registry -> image-cri-shim -> pause -> kubernetes -> cilium
                                                                    ├-> kubeblocks (optional)
                                                                    ├-> openebs (optional)
                                                                    ├-> metrics-server (optional)
                                                                    └-> cert-manager (optional)
```

kubernetes -> snapshot-crds -> kubeblocks, openebs

`kubeblocks` is a stand-alone package available in two versions: `v0.8.2`,
built from the `sealos-pro` KubeBlocks cluster image, and `v0.9.3`, built from
the `fix/v0.9.3` branch of `dinoallo/kubeblocks`. Both install the KubeBlocks
core (operator, CRDs, `kbcli`, the addon chart archive and the
`snapshot-controller` addon) and depend on `kubernetes` and `cilium`. None of
the database addon images (MySQL, PostgreSQL, MongoDB, Redis, csi-s3, PolarDB,
...) are bundled; the built-in addons that KubeBlocks enables on its own only
install custom resources, so provide their runtime images as separate packages
that depend on `kubeblocks`. See `packages/kubeblocks/v0.8.2/README.md` and
`packages/kubeblocks/v0.9.3/README.md` for the bundled image lists and hooks.

`openebs` is the `sealos-pro` OpenEBS 3.10.0 cluster image as a package. It
installs the hostpath localpv provisioner by default, or the LVM local PV
driver when `OPENEBS_LVM_VG_NAME` is set, plus `csi-driver-nfs` without a
StorageClass, and bundles the images of both modes. See
`packages/openebs/v3.10.0/README.md` for the configuration and hooks.

`metrics-server` is the upstream Metrics Server 0.6.4 chart (3.11.0) installed
into `kube-system`. It provides the `v1beta1.metrics.k8s.io` aggregated API
used by `kubectl top` and the Horizontal Pod Autoscaler, and bundles the
metrics-server and addon-resizer images. See
`packages/metrics-server/v0.6.4/README.md`.

`cert-manager` is the upstream cert-manager 1.19.1 chart with the Sealos
controller image that does not reissue certificates on every sync. It installs
the CRDs with the release and keeps them on uninstall; the cleanup hook removes
them explicitly. See `packages/cert-manager/v1.19.1/README.md`.

`snapshot-crds` applies the CSI volume snapshot CRDs (`snapshot.storage.k8s.io`,
external-snapshotter v6.2.2) that `kubeblocks` and `openebs` both depend on, so
neither of them owns CRDs the other one still uses. The resolver only orders
the packages a manifest selects, so a manifest that selects `kubeblocks` or
`openebs` has to list `snapshot-crds` as well. See
`packages/snapshot-crds/v6.2.2/README.md`.

The package repository URL is recorded in the distribution manifest as
`packageRepo`. Remote package installation uses the images selected by the
distribution and the inline `dependsOn` metadata on each package entry, so it
does not need to clone the repository. Source and hybrid builds use the
package build contexts and therefore need a local checkout. When a local
checkout is readable, the CLI validates the inline `dependsOn` metadata against
`packages/<name>/<version>.yaml` and fails on a mismatch.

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
    dependsOn: []
  - ref: kubernetes@v1.28.15
    remote:
      image: ghcr.io/dinoallo/sealos-platform/kubernetes:v1.28.15
    dependsOn:
      - slot: containerd
        version: ">=v1 <v2"
      # registry, image-cri-shim and pause omitted for brevity
```

Every package entry should declare `dependsOn` (`[]` when it has no
dependencies) so remote resolution is self-contained. See
[`examples/platform/install.yaml`](examples/platform/install.yaml) for the full
platform package list. `platform@v0.2.0` follows the same model and adds
`snapshot-crds@v6.2.2`, `openebs@v3.10.0`, `metrics-server@v0.6.4` and
`cert-manager@v1.19.1` with their inline `dependsOn` metadata; see
`distributions/platform/v0.2.0.yaml`.

The URL in this manifest is the canonical repository location. Remote mode can
use it directly because every package entry carries inline `dependsOn`
metadata. Source and hybrid mode still need a local checkout; see
[Installing the platform distribution](#installing-the-platform-distribution).

Package versions are immutable. Publish a new package version when its
metadata or build context changes, and publish a new distribution version when
the selected package set or remote image mapping changes.

The platform build contexts include package initialization and cleanup hooks.
Build and publish the remote images before using remote installation mode;
local builds alone do not publish images to GHCR.

## Installing the platform distribution

The `sealos distribution install` CLI resolves distribution manifests from a
package repository cache. The repository can be overridden with `--repo`,
`--repo-ref`, and `--repo-cache`; `--refresh` forces a fetch and `--offline`
uses the existing cache without network access. The CLI still accepts an inline
`distributionManifest` through `--config`; inline metadata takes precedence over
the repository.

The quickest install does not need a local checkout:

```bash
sealos distribution install platform@v0.1.0 \
  --repo https://github.com/dinoallo/sealos-package-repository.git \
  --masters 192.0.2.10:22 \
  --interactive=false
```

Add `--validate` to check the configuration and manifest without installing, or
`--dry-run` to print the resolved package order and commands. `cloudDomain` is
only required for the `cloud` distribution; the platform distribution does not
install a Cloud ingress.

The examples below assume a root control machine. Adjust the paths if you run
as a different user.

### When a local checkout is required

Remote mode is self-contained when every package entry declares `dependsOn`
(use `[]` for a package with no dependencies). The installer uses that inline
metadata to order packages and can use the HTTPS `packageRepo` URL or omit
`packageRepo` entirely.

Source and hybrid mode still need a local checkout because the installer reads
`packages/<name>/<version>/Kubefile` and the build context from `packageRepo`.

When a local checkout is readable, the CLI validates the inline `dependsOn`
metadata against `packages/<name>/<version>.yaml` and fails on a mismatch. This
keeps the distribution manifest and the package catalog consistent.

### 1. Install a compatible sealos CLI

Build the CLI from the current lifecycle source:

```bash
git clone https://github.com/dinoallo/sealos.git
cd sealos/lifecycle
make build BINS=sealos
sudo install -m 0755 bin/linux_amd64/sealos /usr/local/bin/sealos
sealos distribution install --help
```

The help output should include `--repo`, `--repo-cache`, `--offline`,
`--validate`, and `--bundle`.

### 2. Clone this repository locally (source/hybrid only)

Remote mode does not need a local checkout. Clone the repository if you want to
build from source, use hybrid mode, or validate the inline metadata locally:

```bash
git clone --depth 1 https://github.com/dinoallo/sealos-package-repository.git \
  /root/sealos-package-repository

sealos distribution install platform@v0.1.0 \
  --repo-cache /root/sealos-package-repository --offline \
  --package-mode source --masters 192.0.2.10:22 --interactive=false
```

### 3. Create the install config

Copy [`examples/platform/install.yaml`](examples/platform/install.yaml) and
replace the values marked `CHANGE`:

```bash
cp examples/platform/install.yaml platform-install.yaml
```

At minimum, change:

- `masters`: the master IP or `IP:SSH_PORT`;
- `cloudDomain`: optional for the platform distribution because it does not
  install a Cloud ingress; required for `cloud`;
- `user`, `sshKey`, `sshPort`: SSH access to the node;
- `registryPassword`: the local registry password;
- `distributionManifest.packageRepo`: keep the HTTPS URL for remote mode, or
  use the absolute path to the local checkout for source/hybrid mode.

`distribution` must be non-empty. The install uses the `name` and `version`
from `distributionManifest`; keep them aligned with `distribution` to avoid
confusing logs and state.

### 4. Precheck

```bash
ssh -o BatchMode=yes -i /root/.ssh/id_rsa -p 22 root@192.0.2.10 true
sealos distribution status --cluster platform 2>&1 || true
```

### 5. Dry-run and check the package order

```bash
sealos distribution install platform@v0.1.0 \
  --config platform-install.yaml \
  --interactive=false \
  --dry-run
```

The resolved order must be:

```text
containerd@v1 -> registry@v1 -> image-cri-shim@v0.1.0 -> pause@v3.9 -> kubernetes@v1.28.15 -> cilium@v1.17.1
```

For `platform@v0.2.0`, the order continues with `snapshot-crds@v6.2.2`,
`openebs@v3.10.0`, `metrics-server@v0.6.4` and `cert-manager@v1.19.1`.

If Kubernetes or Cilium appears before the first four packages, stop: the
package entries are missing inline `dependsOn` metadata, or the manifest is
being used with an older CLI that cannot read it.

### 6. Install

```bash
sealos distribution install platform@v0.1.0 \
  --config platform-install.yaml \
  --interactive=false
```

The installer log is written to `~/.sealos/cloud/install.log` (or
`<configDir>/install.log` when `--config-dir` is set).

### 7. Verify

```bash
sealos distribution status --cluster platform

export KUBECONFIG="$HOME/.sealos/platform/etc/admin.conf"
kubectl get nodes -o wide
kubectl get pods -A
kubectl -n kube-system get ds cilium
```

If `kubectl` is not installed on the control machine, use `sealos exec`:

```bash
sealos exec -c platform -r master "kubectl get nodes -o wide"
sealos exec -c platform -r master "kubectl get pods -A"
```

`platform` does not install a Cloud frontend or an ingress, so do not use
`curl https://<cloudDomain>` as an installation check.

### Common failures

| Error | Cause | Fix |
| --- | --- | --- |
| `distribution manifest could not be resolved; define packages inline in the config file` | `--config` is missing or has no `distributionManifest` | Pass a config with the inline manifest |
| `load package <ref> metadata` | The package entry has no inline `dependsOn` and `packageRepo` is not readable | Add `dependsOn` to the package entry, or use a local checkout |
| `inline dependsOn does not match package repository metadata` | The inline dependency metadata is stale or wrong | Update the distribution manifest from the package metadata |
| `package <ref>: remote mode requires a remote image in the distribution` | A selected package has no `remote.image` | Add the image or use `source`/`hybrid` |
| `package state not found` | Wrong `--cluster` or state directory | Use the same `--cluster`/`--state-dir` as the install |
| Dry-run order starts with Kubernetes/Cilium | Inline `dependsOn` is missing or the CLI is too old | Add inline `dependsOn` and use a current CLI build |
| SSH connection failure | Wrong user, key, port, or address | Verify with `ssh -o BatchMode=yes ... true` |

## Bundled Images

The `pause`, `kubernetes`, `cilium` and `higress` packages ship their
workload images inside the package image as registry data under
`/registry/docker` (built with `crane` into a temporary registry). Their
`package-init.sh` copies that tree into the in-cluster registry data directory
(`registryData`, default `/var/lib/registry`) before the images are needed:

- `pause` seeds `pause:3.9`, the kubelet sandbox image.
- `kubernetes` seeds every image reported by
  `kubeadm config images list` for its version except the sandbox image,
  under the repository names `sealos.hub:5000` serves them with
  (`kube-apiserver`, `etcd`, `coredns/coredns`, ...).
- `cilium` seeds the agent, `operator-generic` and `cilium-envoy` images and
  points the chart at them with `image.override`, `operator.image.override`
  and `envoy.image.override`; the bundled references are generated into
  `payload/cilium/images.env` at build time.
- `higress` seeds the gateway, pilot and controller images under `higress/`
  and points the chart at them through `gateway.hub`, `controller.hub` and
  `pilot.hub`. It also seeds the four wasm plugin images referenced by the
  Sealos Cloud `higress-config` ConfigMap (`plugins/basic-auth:2.0.0`,
  `plugins/request-block:1.0.0`, `zijiren/csp-frame-ancestors:1.0.1` and
  `zijiren/cluster-key-rate-limit:1.0.0`); the bundled references are
  generated into `payload/higress/images.env` at build time.

`kubeblocks`, `openebs`, `metrics-server` and `cert-manager` follow the same
seeding step but keep their registry payload under
`opt/sealos/payload/registry` rather than `/registry`, so sealos does not mirror
the bundle into the cluster rootfs a second time. The image
list lives in `images.txt` and the repository names match what `image-cri-shim`
asks for after rewriting the chart's registry references (domain dropped,
Docker Hub official images under `library/`).

Cleanup hooks leave the seeded images in the shared registry because other
packages or a reinstall may depend on them.

## Higress Package

`higress@v2.1.3` packages the upstream Higress 2.1.3 Helm chart together with
the Sealos Pro gateway configuration:

- `build.sh` downloads `higress-2.1.3.tgz` from the Higress chart repository,
  verifies its SHA-256 and applies the overlays in `overlays/` (the
  `higress-console.enabled` condition, the `higress-core` mesh ConfigMap,
  EnvoyFilter and static `higress-https` templates, and the console ingress
  tweak). The chart is rendered once during the build with the package values
  so template or overlay breakage fails the build.
- `/etc/higress/higress-values.yaml` holds the package defaults. On the first
  install `package-init.sh` copies it to
  `/root/.sealos/cloud/values/default/higress/higress-values.yaml` and always
  passes that file to Helm, so user edits survive re-installs. Extra Helm
  arguments can be supplied through `HELM_OPTS`.
- The gateway runs as a host-network DaemonSet on the Sealos HTTP/HTTPS ports.
  `package-init.sh` resolves the cloud domain, ports, `disableHttps` and the
  certificate mode from `SEALOS_CLOUD_DOMAIN`, `SEALOS_HTTP_PORT`,
  `SEALOS_HTTPS_PORT`, `SEALOS_DISABLE_HTTPS` and `SEALOS_CERT_MODE`, then from
  `global.http` / `global.cert` in `/root/.sealos/cloud/values/global.yaml`
  (read with the bundled `yq`) and finally from the `sealos-system/sealos-config`
  ConfigMap. Offline certificate mode selects the `https-offline.yaml` overlay.
- The image is rootfs-typed, so `sealos run` executes `package-init.sh` on
  every host: each host seeds its local registry with the bundled images, and
  only the first control-plane node by name changes cluster state. Hosts
  without a kubeconfig stop after seeding; the hook fails instead of skipping
  when the node list cannot be read or no node carries the
  `node-role.kubernetes.io/control-plane` label. The installer applies the
  package with `sealos run --force <image> --cluster <name>`, which only
  executes the image `CMD`, so the Kubefile sets `CMD` to the init hook as
  well as the `sealos.io.package-init` label that `sealos run --package` reads.
- Before the Helm install it creates the `higress-registry-secret`
  docker-registry secret in `higress-system` from the credentials in
  `/etc/image-cri-shim.yaml`; once the release is ready it creates the
  `sealos-system/higress-config` ConfigMap with the bundled wasm plugin image
  references that Sealos Cloud consumes.
- `package-clean.sh` uninstalls the release, deletes the secret, the
  ConfigMap, the `higress-system` namespace and the Higress CRDs (which the
  chart marks as keep, so Helm never removes them), and keeps the seeded
  images.

## GitHub Package Workflows

Each package has a GitHub Actions workflow. A push to `master` that changes a
package build context, or a manual workflow dispatch, builds the package for
`amd64` and `arm64`, pushes architecture-specific images, and publishes the
multi-architecture image selected by the distribution manifest (for add-on
packages such as `higress`, the image recorded in the package's workflow).

The workflows publish to:

```text
ghcr.io/<repository-owner>/sealos-platform/<package>:<version>
```

After the first publish, set each GHCR package to public in its package
settings so users can pull it during remote installation. The workflows use
the repository `GITHUB_TOKEN` with `packages: write` and do not change package
visibility.
