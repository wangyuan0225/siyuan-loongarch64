# SiYuan LoongArch64 自动构建

为 LoongArch64（旧世界 ABI 1.0，如统信 UOS 20）自动构建思源笔记原生安装包。

- 仓库：https://github.com/wangyuan0225/siyuan-loongarch64
- 下载：在 [Releases](https://github.com/wangyuan0225/siyuan-loongarch64/releases) 中下载对应版本的 `siyuan-<版本>-linux-loongarch64.tar.gz`
- 当前已构建版本：v3.9.0

> 非官方构建，仅打包上游源码与官方前端资源，版权归思源笔记及原贡献者所有。

## 使用方法

```bash
tar -xzf siyuan-3.9.0-linux-loongarch64.tar.gz
cd siyuan-3.9.0-linux-loongarch64
./siyuan --no-sandbox
```

也可以只把内核装到已有目录，或创建启动链接：

```bash
ln -sfn ~/软件/siyuan-3.9.0-linux-loongarch64/siyuan ~/软件/思源笔记
```

首次启动如果出现工作空间选择界面，选择已有的思源工作空间即可。升级前建议先备份工作空间目录（例如 `~/Documents/思源笔记`）。

## 自动构建

`.github/workflows/build.yml` 配置了两种触发方式：

- **手动运行**：在 Actions 页面选择 `Build SiYuan LoongArch64 (ABI1.0)`，输入思源版本号（如 `3.9.1`）
- **定时检查**：每 12 小时（UTC 0:00 / 12:00，北京时间 8:00 / 20:00）检查一次上游 `siyuan-note/siyuan` 的最新正式 release；如果本仓库还没有对应版本，就自动编译并发布到 Releases

> GitHub Actions 的定时任务只在默认分支生效；如果仓库连续 60 天没有任何提交活动，GitHub 会自动停用定时工作流，到 Actions 页面重新启用即可。

## 构建原理

1. 下载上游对应 tag 的思源源码；
2. 在 Ubuntu runner 上使用旧世界 Go 与旧世界 GCC 8 交叉编译 LoongArch64 版本的内核 `SiYuan-Kernel`（带 `fts5 sqlcipher` 标签），并给 `go-ole` 补上 loong64 缺少的 `VARIANT` 定义；
3. 下载官方 x86_64 AppImage，解包取出前端与应用资源（`app`、`appearance`、`guide`、`stage` 等）；
4. 使用旧世界可用的 Electron 31.7.7（来自 `loong64-abi1-0/electron`）作为外壳，替换内核并打包为 `tar.gz` 和 `.sha256`；
5. 自动创建对应 tag 的 Release 并上传产物。

## 常见问题

- **为什么不用官方 linux x64 包？** x86_64 与 LoongArch64 架构不同，无法直接在龙芯机器上运行；本仓库把内核按 LoongArch64 旧世界 ABI 编译，前端资源直接复用官方包。
- **和 loong64/siyuan 的区别？** 后者从源码构建前端并依赖 Electron 适配版；本仓库直接复用官方 AppImage 的构建产物，只重新编译内核，流程更短，也避开了上游 `pnpm-workspace.yaml` 改动导致的补丁失效问题。
- **支持新世界 ABI 2.0 吗？** 目前只构建旧世界 ABI 1.0（`loongarch64`）。新世界系统可参考上游社区的其他构建。

## 本地构建

`scripts/build-siyuan-loongarch64.sh` 是在 GitHub Actions 上运行的核心脚本，也可以在本机 Linux 上参考使用：

```bash
bash scripts/build-siyuan-loongarch64.sh 3.9.1
```

产物输出到 `dist/`。
