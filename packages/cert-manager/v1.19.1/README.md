# cert-manager v1.19.1

This package installs the upstream cert-manager 1.19.1 chart into the
`cert-manager` namespace. The controller image is the Sealos build of v1.19.1
(`zijiren/cert-manager-controller:v1.19.1-disable-reissue`) used by Sealos
Cloud; the webhook, cainjector, acmesolver and startup API check images stay
upstream.

## Source

- Chart: `cert-manager-v1.19.1.tgz` from `https://charts.jetstack.io`
  (SHA-256 `f72a727b1749df3521e7a65af5f18505f93b572d758841890270b150344b2b41`).
- Application: cert-manager v1.19.1.

The chart is vendored under `helm/cert-manager` and the package values are in
`values/cert-manager-values.yaml`.

## Bundled images

`images.txt` lists the images copied into the package at build time. They are
served from the in-cluster registry after `image-cri-shim` rewrites the chart
references to `sealos.hub:<port>`:

| Upstream reference | Repository served by `sealos.hub` |
| --- | --- |
| `docker.io/zijiren/cert-manager-controller:v1.19.1-disable-reissue` | `zijiren/cert-manager-controller` |
| `quay.io/jetstack/cert-manager-webhook:v1.19.1` | `jetstack/cert-manager-webhook` |
| `quay.io/jetstack/cert-manager-cainjector:v1.19.1` | `jetstack/cert-manager-cainjector` |
| `quay.io/jetstack/cert-manager-acmesolver:v1.19.1` | `jetstack/cert-manager-acmesolver` |
| `quay.io/jetstack/cert-manager-startupapicheck:v1.19.1` | `jetstack/cert-manager-startupapicheck` |

The registry payload is stored under `opt/sealos/payload/registry` instead of
`/registry` so sealos does not mirror the bundle into the cluster rootfs a
second time. `package-init.sh` copies it into `registryData` (default
`/var/lib/registry`) on the node that `sealos.hub` resolves to.

## Configuration

| Variable | Default | Meaning |
| --- | --- | --- |
| `CERT_MANAGER_NAMESPACE` | `cert-manager` | Namespace of the release. |
| `CERT_MANAGER_RELEASE` | `cert-manager` | Helm release name. |
| `CERT_MANAGER_TIMEOUT` | `10m` | Helm `--wait` timeout. |
| `HELM_OPTS` | empty | Extra arguments appended to the Helm command. |

## Hooks

- `package-init.sh` (`init` label and image `CMD`) runs on every host because
  the image is rootfs-typed. The node behind `sealos.hub` seeds the registry;
  the first control-plane node by name installs (or upgrades) the release with
  `crds.enabled=true` and waits for the controller, webhook and cainjector
  Deployments. Other hosts exit immediately.
- `package-clean.sh` uninstalls the release and deletes the cert-manager CRDs
  on the first control-plane node. Deleting the CRDs also deletes the
  cert-manager custom resources in the cluster. The namespace and bundled
  images are kept.
