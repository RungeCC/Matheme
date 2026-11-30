---
title: "开发说明"
date: "2026-11-29"
status: "current"
---

# 开发说明

## 1. 环境准备

| 依赖 | 用途 |
| --- | --- |
| Rust 工具链（edition 2024） | 编译 `matheme` 共享库与各内部 crate |
| [Nushell](https://www.nushell.sh/) | 运行 `scripts/*.nu` 构建脚本 |
| Wolfram 15.0 + WSTP DeveloperKit | 提供 `wstp.h` 与链接库；同时提供 `wolframscript` |
| `Wolfram/ErrorTools` paclet | 随 Wolfram 15 分发，运行时依赖 |
| Linux 额外依赖 | `openssl`、`util-linux-libs` / `libuuid` |

`scripts/setup-wstp.nu` 会按 `$env.WSTP_SDK_DIR` → `wolframscript` 探测 → 平台默认路径的顺序查找 DeveloperKit 的 `CompilerAdditions` 目录，把所需库复制到 `.tmp/wstp-compiler-additions/`。`.cargo/config.toml` 把 `WSTP_COMPILER_ADDITIONS_DIRECTORY` 指向这里。若自动探测失败，显式传入：

```sh
nu scripts/setup-wstp.nu --sdk-dir <CompilerAdditions 目录>
nu scripts/build.nu --sdk-dir <CompilerAdditions 目录>
```

MacOSX 与 Linux ARM64 也支持；`scripts/build.nu --target <triple>` 可交叉编译到 `x86_64-apple-darwin`、`aarch64-apple-darwin`、`aarch64-unknown-linux-gnu` 等目标。

## 2. 仓库布局

```
Kernel/                 Wolfram 包源码（Matheme.wl、Errors.wl、Core.wl、Compile.wl、TypstForm.wl 等）
crates/
  matheme/              唯一的 cdylib；WSTP 入口与 WL action 分发
  matheme-world/        Typst 世界、编译、字体/包缓存、查询、设置、诊断
  matheme-wl/           Wolfram Expr 子集与 WSTP 解码器
  matheme-box/          Wolfram Box → Typst 的原生渲染器
  matheme-graphics/     Typst Frame → 原生 Wolfram Graphics
  matheme-wstp/         WSTP 协议、链接管理与内核会话
  matheme-cli/          开发用命令行工具
bench/                  Criterion 基准与 Wolfram 端到端基准
tests/                  Wolfram 后端 / TypstForm 测试脚本
scripts/                构建、补全生成、盒表生成、打包脚本
output/                 装配产物（被 gitignore）
docs/                   本目录：使用/内部/设计/审计文档
```

## 3. 构建

```sh
nu scripts/build.nu              # 按需刷新盒表、构建库、装配 output/Matheme、打包 .paclet
nu scripts/build.nu --no-wolfram # 全程不启动 wolframscript：快照只警告、用预生成补全（CI）
nu scripts/build.nu --skip-pack  # 只装配目录，不打 .paclet
nu scripts/build.nu -j 4         # 限制 Cargo 并行度（内存紧张时）
```

`--no-wolfram` 同时关闭 SDK 探测中的 `wolframscript` 调用，因此本地使用时需要通过 `--sdk-dir` 或 `$env.WSTP_SDK_DIR` 指定 WSTP DeveloperKit。

产物：

- `output/Matheme/` —— 可直接用 `PacletDirectoryLoad` 加载的目录
- `output/Runge__Matheme-0.1.0.paclet` —— 可分发的 paclet 包

### 生成文件

| 文件 | 生成方式 | 纳入 git |
| --- | --- | --- |
| `Kernel/ArgumentTypes.wl` | `cargo run -p matheme --bin matheme-option-schema`，从 Rust 侧 `wl_args!` / `wl_actions!` 声明导出参数模式 | 否 |
| `Kernel/TypstForm/NativeCapabilities.wl` | 同上，导出原生渲染器能力配置 | 否 |
| `crates/matheme-box/src/tables.json` | `wolframscript -file scripts/generate-box-tables.wl`，从 `Kernel/TypstForm/{Characters,Boxes}.wl` 导出查找表，由 `build.nu` 在源哈希变化时按需调用 | **是**（版本化的快照） |
| `AutoCompletionData/specialArgFunctions.tr` | `wolframscript -file scripts/generate-completions.wl`，直接写入装配后的 paclet | 否 |
| `.github/pregenerated/specialArgFunctions.{tr,manifest.json}` | `nu scripts/precompile-completions.nu`，由本地预编译的补全表和源文件哈希清单组成 | **是** |

`tables.json` 的源哈希与当前 WL 源文件不一致时，普通构建会在 Cargo 编译前自动重新生成该快照，确保 `include_str!` 读到的始终是最新表；达不到重新生成条件（`--no-wolfram` 或本地无 wolframscript）时只打印警告并继续，由 pre-push hook 负责把刷新后的快照提交到仓库。

CI 没有激活的 Wolfram kernel：用 `--no-wolfram` 全程跳过内核调用（包括 SDK 探测），消费 `.github/pregenerated/` 中已提交的补全表并核对清单里的源文件哈希。`.paclet` 本质就是 ZIP，所有构建统一用 `scripts/pack-paclet.py` 打包，不再调用 `CreatePacletArchive`。修改公开符号、选项或 Rust 参数 schema 后，需在**有 wolframscript 的本地环境**更新这些快照——pre-push hook 会自动生成并在有变化时提交，否则 CI 会因哈希不匹配而失败。

## 4. 测试与校验

```sh
cargo test --workspace
cargo clippy --workspace --all-targets --all-features
cargo fmt --all
cargo doc --no-deps            # 校验 rustdoc 是否干净

wolframscript -file tests/backend/RenderTests.wl
wolframscript -file tests/backend/TypstFormCompileTests.wl
wolframscript -file tests/backend/VisualTests.wl
wolframscript -file tests/wolfram/TypstFormTests.wl
wolframscript -file tests/wolfram/TypstFormNativeParityTests.wl
```

本包采用 Wolfram 结构化包格式（SPF）：`Kernel/init.m` 是 loader，`Kernel/Declarations.wl` 集中作用域声明，`Kernel/Finalize.wl` 收尾保护公开 API。每个测试套件都会加载 `tests/bootstrap.wl`，由它运行当前 checkout 的 `Kernel/init.m`。无需预先加载外部 `init.m`，安装在别处的 Matheme 版本也不会遮蔽被测代码。后端套件仍需要 `output/Matheme/LibraryResources/$SystemID/` 下已构建的 DLL。

`RenderTests.wl` 与 `VisualTests.wl` 还会加载 `tests/clean-frontend.wl`，它通过 ``Developer`InstallFrontEnd`` 和 `-preferencesDirectory` 让隐式前端在一个私有的空偏好目录中重启。`Rasterize` 与 PDF 页图导入使用的是同一个隐藏前端，因此所有栅格化比较都与调用者的笔记本主题、背景及前端设置隔离。无需逐次调用固定选项：`Rasterize` 的普通调用本身就是确定性的，因为前端是干净的。

性能相关命令见 [`../bench/README.md`](../bench/README.md)。`cargo test -p matheme-bench` 运行复杂度/行为回归守卫，`cargo bench -p matheme-bench` 运行 Criterion 基准。

### Git hook

仓库要求启用 `.githooks/`（同时提供 pre-commit 与 pre-push）：

```sh
git config --local core.hooksPath .githooks
```

- **pre-commit**：拒绝部分暂存的 Rust 文件，然后执行 `cargo fmt --all`（并重新暂存被格式化的 Rust 文件）与 `cargo clippy --workspace --all-targets --all-features`。提交前请确保工作树干净、clippy 通过。
- **pre-push**：本地有 `wolframscript` 与 Nushell 时，推送前依次运行 `wolframscript -file scripts/generate-box-tables.wl` 和 `nu scripts/precompile-completions.nu`。若快照有变化，用 `git commit --only` 仅提交 `.github/pregenerated/` 与 `crates/matheme-box/src/tables.json`（新增提交，不改写历史，也不混入其他已暂存改动）。工具缺失或刷新失败时只警告并继续推送，CI 的哈希校验仍会报告真正的漂移。

## 5. 扩展公开 API

公开 Wolfram 函数定义在 `Kernel/Matheme.wl`，桥接逻辑在 `Kernel/Core.wl`。新增一个 action 需要两处同步：

1. 在 `crates/matheme/src/lib.rs` 的 `wl_actions!` 中登记 action 名、参数结构体与 handler；
2. 在 `Kernel/Core.wl` 的 `$displayNames` 中加入相同 key，供错误信息显示。

参数解码器用 `wl_args!` 声明，参数模式由 schema 生成器导出到 `Kernel/ArgumentTypes.wl`；Wolfram 侧在加载库之前先做选项名、类型与格式冲突检查，Rust 侧做范围与导出约束校验。细节见 [内部说明](internal/README.md)。

## 6. 文档维护

- **Rust**：公开 API 文档写在源码 `//!` / `///` 注释中，用 `cargo doc --no-deps` 生成，不放在 `docs/`。
- **Wolfram**：开发、使用、内部说明写在 `docs/` 下，目前是 Markdown；将来改为帮助笔记本。
