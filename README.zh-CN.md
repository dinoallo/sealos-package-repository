# Sealos Package Repository

[English](README.md)

当前仓库只维护一个 distribution：`platform`，以及基于它构建的可选 package
`kubeblocks`、`openebs`、`higress` 和 `kubeblocks`、`openebs` 共用的 `snapshot-crds`，
它们尚未被 distribution manifest 选中。其他 distribution 和 package 将在 Sealos
distribution 流程稳定后再加入。

## 仓库结构

```text
sealos-package-repository/
├── distributions/
│   └── platform/
│       └── v0.1.0.yaml
└── packages/
    ├── cilium/
    │   ├── v1.17.1.yaml
    │   └── v1.17.1/              # 构建上下文
    ├── containerd/
    │   ├── v1.yaml
    │   └── v1/                   # 构建上下文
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
    │   └── v3.10.0/              # 构建上下文（尚未加入 platform）
    ├── pause/
    │   ├── v3.9.yaml
    │   └── v3.9/                 # 构建上下文
    ├── kubernetes/
    │   ├── v1.28.15.yaml
    │   └── v1.28.15/             # 构建上下文
    ├── higress/
    │   ├── v2.1.3.yaml
    │   └── v2.1.3/               # 构建上下文（尚未加入 platform）
    ├── registry/
    │   ├── v1.yaml
    │   └── v1/                   # 构建上下文
    └── snapshot-crds/
        ├── v6.2.2.yaml
        └── v6.2.2/               # 构建上下文（尚未加入 platform）
```

`platform@v0.1.0` 清单选择六个基础架构 package 的精确引用，并为每个 package
指定远程镜像；`higress@v2.1.3` 是依赖 `kubernetes` slot 的附加 package，目前
尚未被任何 distribution 选中。Package manifest 只包含 package 元数据和依赖
约束。构建上下文与 package metadata 放在一起，包含 `Kubefile` 和生命周期脚本。

依赖图决定安装顺序：

```text
containerd -> registry -> image-cri-shim -> pause -> kubernetes -> cilium
                                                                    ├-> kubeblocks（可选）
                                                                    └-> openebs（可选）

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

`snapshot-crds` 安装 `kubeblocks` 和 `openebs` 都依赖的 CSI volume snapshot CRD
（`snapshot.storage.k8s.io`，external-snapshotter v6.2.2），这样两个包都不会去删
对方还在用的 CRD。解析器只对 manifest 选中的 package 排序，所以选中 `kubeblocks`
或 `openebs` 的 manifest 必须同时列出 `snapshot-crds`。说明见
`packages/snapshot-crds/v6.2.2/README.md`。

Distribution manifest 通过 `packageRepo` 记录 package repository 地址。远程安装
使用 distribution 选择的镜像；source 模式使用 package 自己的构建上下文。当前
source 模式应使用此仓库的本地 checkout；远程 Git source clone 还不属于稳定流程。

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
```

Package 版本应保持不可变。当 metadata 或构建上下文发生变化时发布新的
package 版本；当选中的 package 集合或远程镜像映射发生变化时发布新的
distribution 版本。

Platform 的六个构建上下文包含 package 初始化和清理 hook。使用远程安装模式前，
需要先构建并发布这六个远程镜像；仅在本地构建不会将镜像发布到 GHCR。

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
