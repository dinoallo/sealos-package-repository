# Sealos Package Repository

[English](README.md)

当前仓库只维护一个 distribution：`platform`。其他 distribution 和 package
将在 Sealos distribution 流程稳定后再加入。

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
    ├── kubernetes/
    │   ├── v1.28.15.yaml
    │   └── v1.28.15/             # 构建上下文
    └── registry/
        ├── v1.yaml
        └── v1/                   # 构建上下文
```

`platform@v0.1.0` 清单选择上述精确的 package 引用，并为每个 package
指定远程镜像。Package manifest 只包含 package 元数据和依赖约束。构建上下文
与 package metadata 放在一起，包含 `Kubefile` 和生命周期脚本。

依赖图决定安装顺序：

```text
containerd -> registry -> kubernetes -> cilium
```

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

Platform 的四个构建上下文包含 package 初始化和清理 hook。使用远程安装模式前，
需要先构建并发布这四个远程镜像；仅在本地构建不会将镜像发布到 GHCR。

## GitHub Package Workflow

每个 platform package 都有一个 GitHub Actions workflow。当向 `master` 推送了
package 构建上下文的变更，或手动触发 workflow 时，它会分别为 `amd64` 和
`arm64` 构建 package，推送各架构镜像，并发布 distribution manifest 选中的
多架构镜像。

Workflow 发布的镜像地址为：

```text
ghcr.io/<repository-owner>/sealos-platform/<package>:<version>
```

首次发布后，请在 GHCR package 设置中将每个 package 设为 public，用户才能在
远程安装时拉取镜像。Workflow 使用仓库的 `GITHUB_TOKEN` 和 `packages: write`
权限发布镜像，不会自动修改 package 的可见性。
