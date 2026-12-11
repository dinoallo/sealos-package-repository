# Sealos Package Repository

[English](README.md)

当前仓库维护两个版本的 `platform` distribution：`platform@v0.1.0` 选择六个
基础架构 package，`platform@v0.2.0` 在此基础上加入 `snapshot-crds`、`openebs`、
`metrics-server` 和 `cert-manager`。可选的 `kubeblocks` 和 `higress` package
基于相同的 slot 构建，目前尚未被任何 distribution 选中。其他 distribution 和
package 将在 Sealos distribution 流程稳定后再加入。

## 仓库结构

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
    │   └── v1.17.1/              # 构建上下文
    ├── containerd/
    │   ├── v1.yaml
    │   └── v1/                   # 构建上下文
    ├── cert-manager/
    │   ├── v1.19.1.yaml
    │   └── v1.19.1/              # 构建上下文（platform v0.2.0）
    ├── image-cri-shim/
    │   ├── v0.1.0.yaml
    │   └── v0.1.0/               # 构建上下文
    ├── kubeblocks/
    │   ├── v0.8.2.yaml
    │   ├── v0.8.2/               # 构建上下文（尚未加入 platform）
    │   ├── v0.9.3.yaml
    │   └── v0.9.3/               # 构建上下文（尚未加入 platform）
    ├── openebs/
    │   ├── v3.10.0.yaml
    │   └── v3.10.0/              # 构建上下文（platform v0.2.0）
    ├── pause/
    │   ├── v3.9.yaml
    │   └── v3.9/                 # 构建上下文
    ├── kubernetes/
    │   ├── v1.28.15.yaml
    │   └── v1.28.15/             # 构建上下文
    ├── metrics-server/
    │   ├── v0.6.4.yaml
    │   └── v0.6.4/               # 构建上下文（platform v0.2.0）
    ├── higress/
    │   ├── v2.1.3.yaml
    │   └── v2.1.3/               # 构建上下文（尚未加入 platform）
    ├── registry/
    │   ├── v1.yaml
    │   └── v1/                   # 构建上下文
    └── snapshot-crds/
        ├── v6.2.2.yaml
        └── v6.2.2/               # 构建上下文（platform v0.2.0）
```

`platform@v0.1.0` 清单选择六个基础架构 package 的精确引用，并为每个 package
指定远程镜像。`platform@v0.2.0` 在此基础上加入 `snapshot-crds`、`openebs`、
`metrics-server` 和 `cert-manager`；`higress@v2.1.3` 是依赖 `kubernetes` slot
的附加 package，目前尚未被任何 distribution 选中。Package manifest 只包含
package 元数据和依赖约束。构建上下文与 package metadata 放在一起，包含
`Kubefile` 和生命周期脚本。

依赖图决定安装顺序：

```text
containerd -> registry -> image-cri-shim -> pause -> kubernetes -> cilium
                                                                    ├-> kubeblocks（可选）
                                                                    ├-> openebs（可选）
                                                                    ├-> metrics-server（可选）
                                                                    └-> cert-manager（可选）

kubernetes -> snapshot-crds -> kubeblocks、openebs
```

`kubeblocks` 是独立的 package，有两个版本：`v0.8.2` 从 `sealos-pro` 的 KubeBlocks
集群镜像迁移而来，`v0.9.3` 基于 `dinoallo/kubeblocks` 的 `fix/v0.9.3` 分支构建。
两者都只安装 KubeBlocks 核心（operator、CRD、`kbcli`、addon chart 包和
`snapshot-controller` addon），依赖 `kubernetes` 和 `cilium`。不打包任何数据库
addon 镜像（MySQL、PostgreSQL、MongoDB、Redis、csi-s3、PolarDB 等）；KubeBlocks 自行
启用的内置 addon 只安装自定义资源，运行镜像需要以依赖 `kubeblocks` 的独立 package
提供。内置镜像列表和 hook 说明见
`packages/kubeblocks/v0.8.2/README.md` 和 `packages/kubeblocks/v0.9.3/README.md`。

`openebs` 是 `sealos-pro` 的 OpenEBS 3.10.0 集群镜像迁移而来的 package。
默认安装 hostpath localpv provisioner，设置 `OPENEBS_LVM_VG_NAME` 后安装 LVM
local PV 驱动，同时安装不带 StorageClass 的 `csi-driver-nfs`，并打包两种模式
所需的镜像。配置和 hook 说明见 `packages/openebs/v3.10.0/README.md`。

`metrics-server` 是上游 Metrics Server 0.6.4 chart（3.11.0），安装到
`kube-system`。它提供 `v1beta1.metrics.k8s.io` 聚合 API，供 `kubectl top` 和
Horizontal Pod Autoscaler 使用，并打包 metrics-server 与 addon-resizer 镜像。
说明见 `packages/metrics-server/v0.6.4/README.md`。

`cert-manager` 是上游 cert-manager 1.19.1 chart，控制器使用 Sealos 构建的不会
每次 sync 都重新签发证书的镜像。它随 release 安装 CRD，卸载时保留 CRD，由清理
hook 显式删除。说明见 `packages/cert-manager/v1.19.1/README.md`。

`snapshot-crds` 安装 `kubeblocks` 和 `openebs` 都依赖的 CSI volume snapshot CRD
（`snapshot.storage.k8s.io`，external-snapshotter v6.2.2），这样两个包都不会去删
对方还在用的 CRD。解析器只对 manifest 选中的 package 排序，所以选中 `kubeblocks`
或 `openebs` 的 manifest 必须同时列出 `snapshot-crds`。说明见
`packages/snapshot-crds/v6.2.2/README.md`。

Distribution manifest 通过 `packageRepo` 记录 package repository 地址。远程安装
使用 distribution 选择的镜像和每个 package 条目上的内联 `dependsOn` 元数据，因此
不需要 clone 仓库。source/hybrid 构建使用 package 的构建上下文，所以需要本地
checkout。本地 checkout 可读时，CLI 会用 `packages/<name>/<version>.yaml` 校验
内联 `dependsOn`，不一致时直接报错。

## Distribution Manifest

当前 manifest 使用 distribution 层获取方式：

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
      # registry、image-cri-shim、pause 此处省略
```

每个 package 条目都应声明 `dependsOn`（没有依赖时写 `[]`），这样 remote 解析
就是自包含的。完整的 platform package 列表见
[`examples/platform/install.yaml`](examples/platform/install.yaml)。`platform@v0.2.0`
遵循相同的模型，并加入 `snapshot-crds@v6.2.2`、`openebs@v3.10.0`、
`metrics-server@v0.6.4` 和 `cert-manager@v1.19.1` 及其内联 `dependsOn` 元数据；
参见 `distributions/platform/v0.2.0.yaml`。

manifest 里的 URL 是仓库的规范地址。remote 模式可以直接使用它，因为每个
package 条目都带有内联 `dependsOn` 元数据。source/hybrid 模式仍然需要本地
checkout，见[安装 platform distribution](#安装-platform-distribution)。

Package 版本应保持不可变。当 metadata 或构建上下文发生变化时发布新的
package 版本；当选中的 package 集合或远程镜像映射发生变化时发布新的
distribution 版本。

Platform 的构建上下文包含 package 初始化和清理 hook。使用远程安装模式前，
需要先构建并发布远程镜像；仅在本地构建不会将镜像发布到 GHCR。

## 安装 platform distribution

`sealos distribution install` CLI 会从 package repository 缓存解析 distribution
manifest。可以用 `--repo`、`--repo-ref`、`--repo-cache` 覆盖仓库地址、分支和缓存
目录；`--refresh` 强制刷新，`--offline` 只使用本地缓存。CLI 仍然支持通过
`--config` 传入内联 `distributionManifest`；内联 manifest 优先于仓库。

最简单的安装不需要本地 checkout：

```bash
sealos distribution install platform@v0.1.0 \
  --repo https://github.com/dinoallo/sealos-package-repository.git \
  --masters 192.0.2.10:22 \
  --interactive=false
```

加 `--validate` 只校验配置和 manifest，加 `--dry-run` 打印解析顺序和命令。
`cloudDomain` 只对 `cloud` distribution 必填；platform distribution 不安装 Cloud
入口，可以省略。

以下示例以 root 控制机为例；如果使用其他用户，请调整路径。

### 什么时候需要本地 checkout

每个 package 条目都声明 `dependsOn`（没有依赖时写 `[]`）时，remote 模式是
自包含的。安装器使用内联元数据排序，可以直接使用 HTTPS `packageRepo` URL，
也可以省略 `packageRepo`。

source/hybrid 模式仍然需要本地 checkout，因为安装器要从 `packageRepo` 读取
`packages/<name>/<version>/Kubefile` 和构建上下文。

本地 checkout 可读时，CLI 会用 `packages/<name>/<version>.yaml` 校验内联
`dependsOn`，不一致时直接报错。这样 distribution manifest 和 package 目录
保持一致。

### 1. 安装兼容的 sealos CLI

从当前 lifecycle 源码构建：

```bash
git clone https://github.com/dinoallo/sealos.git
cd sealos/lifecycle
make build BINS=sealos
sudo install -m 0755 bin/linux_amd64/sealos /usr/local/bin/sealos
sealos distribution install --help
```

`--help` 输出里应该有 `--repo`、`--repo-cache`、`--offline`、`--validate` 和
`--bundle`。

### 2. 本地 clone 此仓库（仅 source/hybrid 需要）

remote 模式不需要本地 checkout。如果要从源码构建、使用 hybrid 模式，或在本地
校验内联元数据，再 clone：

```bash
git clone --depth 1 https://github.com/dinoallo/sealos-package-repository.git \
  /root/sealos-package-repository

sealos distribution install platform@v0.1.0 \
  --repo-cache /root/sealos-package-repository --offline \
  --package-mode source --masters 192.0.2.10:22 --interactive=false
```

### 3. 创建安装配置

复制 [`examples/platform/install.yaml`](examples/platform/install.yaml)，把标记为
`CHANGE` 的值改掉：

```bash
cp examples/platform/install.yaml platform-install.yaml
```

至少修改：

- `masters`：master IP 或 `IP:SSH_PORT`；
- `cloudDomain`：platform distribution 可选（它不安装 Cloud 入口）；`cloud`
  distribution 必填；
- `user`、`sshKey`、`sshPort`：连接节点的 SSH 信息；
- `registryPassword`：本地 registry 密码；
- `distributionManifest.packageRepo`：remote 模式保留 HTTPS URL；source/hybrid
  模式改成本地 checkout 的绝对路径。

`distribution` 不能为空。安装使用 `distributionManifest` 的 `name` 和
`version`；建议和 `distribution` 保持一致，避免日志和状态混淆。

### 4. 预检

```bash
ssh -o BatchMode=yes -i /root/.ssh/id_rsa -p 22 root@192.0.2.10 true
sealos distribution status --cluster platform 2>&1 || true
```

### 5. Dry-run 并检查 package 顺序

```bash
sealos distribution install platform@v0.1.0 \
  --config platform-install.yaml \
  --interactive=false \
  --dry-run
```

解析出的顺序必须是：

```text
containerd@v1 -> registry@v1 -> image-cri-shim@v0.1.0 -> pause@v3.9 -> kubernetes@v1.28.15 -> cilium@v1.17.1
```

对于 `platform@v0.2.0`，顺序继续为 `snapshot-crds@v6.2.2`、`openebs@v3.10.0`、
`metrics-server@v0.6.4` 和 `cert-manager@v1.19.1`。

如果 Kubernetes 或 Cilium 出现在前四个 package 之前，请停止：package 条目
缺少内联 `dependsOn`，或者当前使用的 CLI 太旧、读不到它。

### 6. 安装

```bash
sealos distribution install platform@v0.1.0 \
  --config platform-install.yaml \
  --interactive=false
```

安装日志在 `~/.sealos/cloud/install.log`（设置了 `--config-dir` 时在
`<configDir>/install.log`）。

### 7. 验证

```bash
sealos distribution status --cluster platform

export KUBECONFIG="$HOME/.sealos/platform/etc/admin.conf"
kubectl get nodes -o wide
kubectl get pods -A
kubectl -n kube-system get ds cilium
```

如果控制机上没有 kubectl，使用 `sealos exec`：

```bash
sealos exec -c platform -r master "kubectl get nodes -o wide"
sealos exec -c platform -r master "kubectl get pods -A"
```

`platform` 不安装 Cloud 前端或 ingress，所以不要用
`curl https://<cloudDomain>` 作为安装验收。

### 常见错误

| 错误 | 原因 | 处理 |
| --- | --- | --- |
| `distribution manifest could not be resolved; define packages inline in the config file` | 缺少 `--config`，或配置里没有 `distributionManifest` | 传入包含内联 manifest 的配置 |
| `load package <ref> metadata` | package 条目没有内联 `dependsOn`，且 `packageRepo` 不可读 | 给 package 条目加 `dependsOn`，或使用本地 checkout |
| `inline dependsOn does not match package repository metadata` | 内联依赖元数据过期或写错 | 按 package 元数据更新 distribution manifest |
| `package <ref>: remote mode requires a remote image in the distribution` | 选中的 package 没有 `remote.image` | 补镜像，或改用 `source`/`hybrid` |
| `package state not found` | `--cluster` 或状态目录不对 | 使用和安装时相同的 `--cluster`/`--state-dir` |
| Dry-run 顺序以 Kubernetes/Cilium 开头 | 缺少内联 `dependsOn`，或 CLI 太旧 | 补内联 `dependsOn` 并使用当前 CLI 构建 |
| SSH 连接失败 | 用户、私钥、端口或地址不对 | 用 `ssh -o BatchMode=yes ... true` 验证 |

## 内置镜像

`pause`、`kubernetes`、`cilium` 和 `higress` 四个 package 把工作负载镜像以
registry 数据的形式（`/registry/docker`，构建时通过 `crane` 推入临时 registry）
直接打进 package 镜像。各自的 `package-init.sh` 会在镜像被使用之前把这份数据
复制到集群内 registry 的数据目录（`registryData`，默认 `/var/lib/registry`）：

- `pause` 提供 kubelet sandbox 镜像 `pause:3.9`。
- `kubernetes` 提供该版本 `kubeadm config images list` 列出的全部镜像（sandbox 镜像
  除外），仓库名与 `sealos.hub:5000` 对外的名字一致（`kube-apiserver`、`etcd`、
  `coredns/coredns` 等）。
- `cilium` 提供 agent、`operator-generic` 和 `cilium-envoy` 三个镜像，并通过
  `image.override`、`operator.image.override`、`envoy.image.override` 让 chart 直接
  引用它们；内置引用列表由构建生成到 `payload/cilium/images.env`。
- `higress` 把 gateway、pilot、controller 三个镜像放在 `higress/` 仓库下，并通过
  `gateway.hub`、`controller.hub`、`pilot.hub` 让 chart 直接引用它们；同时内置
  Sealos Cloud `higress-config` ConfigMap 引用的四个 wasm 插件镜像
  （`plugins/basic-auth:2.0.0`、`plugins/request-block:1.0.0`、
  `zijiren/csp-frame-ancestors:1.0.1`、`zijiren/cluster-key-rate-limit:1.0.0`）；
  内置引用列表由构建生成到 `payload/higress/images.env`。

`kubeblocks` 和 `openebs` 使用同样的灌入步骤，但 registry 数据放在
`opt/sealos/payload/registry` 而不是 `/registry`，避免 sealos 再把这份数据同步一份
到集群 rootfs。镜像列表在 `images.txt` 中，仓库名与 `image-cri-shim` 把 chart 里的
镜像引用改写后的名字一致（去掉域名，Docker Hub 官方镜像位于 `library/` 下）。

清理 hook 不会删除已灌入共享 registry 的镜像，因为其他 package 或重装可能仍依赖它们。

## Higress Package

`higress@v2.1.3` 把上游 Higress 2.1.3 Helm chart 与 Sealos Pro 的网关配置打包在一起：

- `build.sh` 从 Higress chart 仓库下载 `higress-2.1.3.tgz`，校验 SHA-256 后应用
  `overlays/` 中的覆盖文件（`higress-console.enabled` condition、`higress-core`
  的 mesh ConfigMap、EnvoyFilter 与静态 `higress-https` 模板，以及 console ingress
  调整）。构建时会用 package values 渲染一次 chart，模板或 overlay 损坏会导致
  构建失败。
- `/etc/higress/higress-values.yaml` 保存 package 默认 values。首次安装时
  `package-init.sh` 会把它复制到
  `/root/.sealos/cloud/values/default/higress/higress-values.yaml`，之后始终把该
  文件传给 Helm，因此用户的修改会在重装后保留。可以通过 `HELM_OPTS` 追加 Helm
  参数。
- 网关以 host-network DaemonSet 运行在 Sealos 的 HTTP/HTTPS 端口上。
  `package-init.sh` 依次从 `SEALOS_CLOUD_DOMAIN`、`SEALOS_HTTP_PORT`、
  `SEALOS_HTTPS_PORT`、`SEALOS_DISABLE_HTTPS`、`SEALOS_CERT_MODE` 环境变量，
  `/root/.sealos/cloud/values/global.yaml` 中的 `global.http` / `global.cert`
  （通过内置的 `yq` 读取）以及 `sealos-system/sealos-config` ConfigMap 解析 cloud
  domain、端口、`disableHttps` 和证书模式；offline 证书模式会选择
  `https-offline.yaml` overlay。
- 镜像是 rootfs 类型，因此 `sealos run` 会在每台主机上执行 `package-init.sh`：
  每台主机把内置镜像灌入本机 registry，只有按名字排序的第一个控制面节点会修改
  集群状态；没有 kubeconfig 的主机在灌入镜像后就退出；如果节点列表读不到，或者没有任何
  节点带有 `node-role.kubernetes.io/control-plane` label，hook 会直接报错而不是静默跳过。
  安装器通过 `sealos run --force <image> --cluster <name>` 安装该 package，这条路径只
  执行镜像的 `CMD`，因此 Kubefile 除了声明 `sealos run --package` 读取的
  `sealos.io.package-init` label 之外，还把 `CMD` 设置为 init hook。
- Helm 安装前，它会根据 `/etc/image-cri-shim.yaml` 中的凭据在 `higress-system`
  创建 `higress-registry-secret` docker-registry secret；release 就绪后创建带内置
  wasm 插件镜像引用的 `sealos-system/higress-config` ConfigMap 供 Sealos Cloud
  使用。
- `package-clean.sh` 卸载 release，删除 secret、ConfigMap、`higress-system`
  namespace 以及 Higress 的 CRD（chart 把它们标记为 keep，Helm 卸载时不会删除），
  并保留已灌入的镜像。

## GitHub Package Workflow

每个 package 都有一个 GitHub Actions workflow。当向 `master` 推送了 package
构建上下文的变更，或手动触发 workflow 时，它会分别为 `amd64` 和 `arm64`
构建 package，推送各架构镜像，并发布多架构镜像（基础架构 package 使用
distribution manifest 中记录的镜像，`higress` 等附加 package 使用各自 workflow
中记录的镜像）。

Workflow 发布的镜像地址为：

```text
ghcr.io/<repository-owner>/sealos-platform/<package>:<version>
```

首次发布后，请在 GHCR package 设置中将每个 package 设为 public，用户才能在
远程安装时拉取镜像。Workflow 使用仓库的 `GITHUB_TOKEN` 和 `packages: write`
权限发布镜像，不会自动修改 package 的可见性。
