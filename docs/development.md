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
Kernel/                 Wolfram 包源码（Matheme.wl、Core.wl、TypstForm.wl 等）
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
nu scripts/build.nu              # 构建库、生成文件、装配 output/Matheme、打包 .paclet
nu scripts/build.nu --skip-pack  # 只装配目录，不打 .paclet
nu scripts/build.nu -j 4         # 限制 Cargo 并行度（内存紧张时）
```

产物：

- `output/Matheme/` —— 可直接用 `PacletDirectoryLoad` 加载的目录
- `output/Runge__Matheme-0.1.0.paclet` —— 可分发的 paclet 包

### 生成文件

| 文件 | 生成方式 | 纳入 git |
| --- | --- | --- |
| `Kernel/ArgumentTypes.wl` | `cargo run -p matheme --bin matheme-option-schema`，从 Rust 侧 `wl_args!` / `wl_actions!` 声明导出参数模式 | 否 |
| `Kernel/TypstForm/NativeCapabilities.wl` | 同上，导出原生渲染器能力配置 | 否 |
| `crates/matheme-box/src/tables.json` | `wolframscript -file scripts/generate-box-tables.wl`，从 `Kernel/TypstForm/{Characters,Boxes}.wl` 导出查找表 | **是**（版本化的快照） |
| `AutoCompletionData/specialArgFunctions.tr` | `wolframscript -file scripts/generate-completions.wl`，直接写入装配后的 paclet | 否 |

构建脚本会校验 `tables.json` 中记录的源哈希，与当前 WL 源文件不一致时直接失败，避免两端渲染器静默分叉。修改 `Kernel/TypstForm/{Characters,Boxes}.wl` 后应重新运行 `generate-box-tables.wl` 并提交更新后的 `tables.json`，否则构建会失败。

CI 没有激活的 Wolfram kernel 时使用本地预生成、已提交到 `.github/pregenerated/` 的补全表，并通过 `scripts/build.nu --pregenerated <目录>` 消费；清单会核对源文件哈希。修改公开符号、选项或 Rust 参数 schema 后，需先在**有 wolframscript 的本地环境**运行 `nu scripts/precompile-completions.nu` 更新该表并提交，否则 CI 会因哈希不匹配而失败。

## 4. 测试与校验

```sh
cargo test --workspace
cargo clippy --workspace --all-targets --all-features
cargo fmt --all
cargo doc --no-deps            # 校验 rustdoc 是否干净

wolframscript -file tests/backend/RenderTests.wl
wolframscript -file tests/backend/TypstFormCompileTests.wl
wolframscript -file tests/wolfram/TypstFormNativeParityTests.wl
```

性能相关命令见 [`../bench/README.md`](../bench/README.md)。`cargo test -p matheme-bench` 运行复杂度/行为回归守卫，`cargo bench -p matheme-bench` 运行 Criterion 基准。

### Git hook

仓库要求启用 pre-commit hook：

```sh
git config --local core.hooksPath .githooks
```

hook 会拒绝部分暂存的 Rust 文件，随后执行 `cargo fmt --all`（并重新暂存被格式化的 Rust 文件）与 `cargo clippy --workspace --all-targets --all-features`。提交前请确保工作树干净、clippy 通过。

## 5. 扩展公开 API

公开 Wolfram 函数定义在 `Kernel/Matheme.wl`，桥接逻辑在 `Kernel/Core.wl`。新增一个 action 需要两处同步：

1. 在 `crates/matheme/src/lib.rs` 的 `wl_actions!` 中登记 action 名、参数结构体与 handler；
2. 在 `Kernel/Core.wl` 的 `$displayNames` 中加入相同 key，供错误信息显示。

参数解码器用 `wl_args!` 声明，参数模式由 schema 生成器导出到 `Kernel/ArgumentTypes.wl`；Wolfram 侧在加载库之前先做选项名、类型与格式冲突检查，Rust 侧做范围与导出约束校验。细节见 [内部说明](internal/README.md)。

## 6. 文档维护

- **Rust**：公开 API 文档写在源码 `//!` / `///` 注释中，用 `cargo doc --no-deps` 生成，不放在 `docs/`。
- **Wolfram**：开发、使用、内部说明写在 `docs/` 下，目前是 Markdown；将来改为帮助笔记本。
