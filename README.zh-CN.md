# Package Repository 示例

[English](README.md)

此目录仅用于展示 Sealos 包仓库的目录结构，不会被编译进 Sealos 二进制，也不会作为运行时 fallback 使用。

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

`distributions` 中的清单只选择精确的 package 引用。`packages/` 下的 package 清单是镜像、依赖和构建源码的
唯一来源。Package 版本应当保持不可变；package 定义发生变化时应发布新版本。

`platform@v0.1.0` 是一个最小示例，其中 `containerd`、`registry`、`kubernetes` 和 `cilium` 是相互独立的 package。
对应的可复用 package 定义存放在 `packages/` 下。`dependsOn` 控制安装顺序和逆序清理顺序；缺省时表示 package 没有依赖。

platform package 的构建上下文包含 `/opt/sealos/package-clean.sh` 可执行清理 hook，以及
`sealos.io/package-clean` OCI label。`remote.image` 使用 `ghcr.io/dinoallo/sealos-platform/...` 作为发布目标。
使用远程安装模式前，需要先构建并发布这些镜像；仅在本地构建不会使镜像出现在 GHCR。

可以直接使用此 Git 仓库作为 package repository：

```shell
sealos distribution list \
  --repo https://github.com/dinoallo/sealos-package-repository.git

sealos distribution show demo@v0.1.0 \
  --repo https://github.com/dinoallo/sealos-package-repository.git
```

Sealos Pro rc6 的 SOTW 清单引用为 `cloud-pro@v5.1.2-rc6`，也是原生安装器的默认发行版：

```shell
sealos distribution validate cloud-pro@v5.1.2-rc6 \
  --repo https://github.com/dinoallo/sealos-package-repository.git
```

rc6 清单使用 Sealos Pro v5.1.2-rc6 bundle 中的官方镜像引用。Cloud 应用包还指向 `labring/sealos` 的
`v5.1.2-rc6` Git tag 中对应的源码目录；基础设施包因为 bundle 没有发布源码目录，仍然只使用远程镜像。使用
`--package-mode hybrid` 时，会构建有源码的 Cloud 包，并使用其余包的 bundle 镜像。

集成环境如果使用本地镜像仓库，可以在私有的 repository cache 中修改 `remote.image`，或使用单独的本地
repository；canonical fixture 本身保持可移植。

其中的镜像地址和 Git 地址都是占位符。在安装或从源码构建前，请替换为目标环境中实际存在的镜像和源码仓库。
