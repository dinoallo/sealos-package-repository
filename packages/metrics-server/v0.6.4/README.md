# metrics-server v0.6.4

This package installs the upstream Metrics Server chart 3.11.0 (application
version 0.6.4) into the `kube-system` namespace. It provides the
`v1beta1.metrics.k8s.io` aggregated API that `kubectl top` and the Horizontal
Pod Autoscaler use.

## Source

- Chart: `metrics-server-3.11.0.tgz` from
  `https://kubernetes-sigs.github.io/metrics-server/` (SHA-256
  `e7cba5a2d7e2b0949b3ea1aa48fc3780b71eba17e1edccc8273f5da67048164b`).
- Application: `registry.k8s.io/metrics-server/metrics-server:v0.6.4`.

The chart is vendored under `helm/metrics-server` and the package values are
in `values/metrics-server-values.yaml`.

## Bundled images

`images.txt` lists the images copied into the package at build time. They are
served from the in-cluster registry after `image-cri-shim` rewrites the chart
references to `sealos.hub:<port>`:

| Upstream reference | Repository served by `sealos.hub` |
| --- | --- |
| `registry.k8s.io/metrics-server/metrics-server:v0.6.4` | `metrics-server/metrics-server` |
| `registry.k8s.io/autoscaling/addon-resizer:1.8.19` | `autoscaling/addon-resizer` |

The registry payload is stored under `opt/sealos/payload/registry` instead of
`/registry` so sealos does not mirror the bundle into the cluster rootfs a
second time. `package-init.sh` copies it into `registryData` (default
`/var/lib/registry`) on the node that `sealos.hub` resolves to.

## Configuration

| Variable | Default | Meaning |
| --- | --- | --- |
| `METRICS_SERVER_NAMESPACE` | `kube-system` | Namespace of the release. |
| `METRICS_SERVER_RELEASE` | `metrics-server` | Helm release name. |
| `METRICS_SERVER_TIMEOUT` | `10m` | Helm `--wait` timeout. |
| `HELM_OPTS` | empty | Extra arguments appended to the Helm command. |

The package enables `--kubelet-insecure-tls` by default because kubeadm
kubelets use self-signed serving certificates. Override the values file or
pass `HELM_OPTS` to remove it on clusters whose kubelet certificates are
signed by a trusted CA. The bundled `addon-resizer` image is optional; enable
`addonResizer.enabled` in the values file to use it.

## Hooks

- `package-init.sh` (`init` label and image `CMD`) runs on every host because
  the image is rootfs-typed. The node behind `sealos.hub` seeds the registry;
  the first control-plane node by name installs (or upgrades) the release and
  waits until `v1beta1.metrics.k8s.io` is `Available`. Other hosts exit
  immediately.
- `package-clean.sh` uninstalls the release on the first control-plane node.
  Bundled images stay in the shared registry.
