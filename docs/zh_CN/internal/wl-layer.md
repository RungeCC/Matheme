---
title: "WL 包层"
date: "2026-11-29"
status: "current"
---

# WL 包层

Wolfram 侧全部代码在 `Kernel/`。公开 context 是 `` Runge`Matheme ``，实现细节在 `` Runge`Matheme`Private ``，`TypstForm` 的参考实现在 `` Runge`Matheme`Private`TypstForm ``。

## 1. 文件分工

| 文件 | 内容 |
| --- | --- |
| `Matheme.wl` | 包入口。声明公开符号与 `::usage`，定义编译、模板、设置/查询/缓存函数，最后加载 `TypstForm.wl` 与 `Completions.wl`。 |
| `Core.wl` | WSTP 桥接、库生命周期、选项校验、失败构造、诊断格式化、`MathemeClose`。 |
| `ArgumentTypes.wl` | 生成文件：每个 action 的参数模式，由 Rust schema 生成器导出。 |
| `CompletionData.wl` | WL 专有的位置参数补全数据（唯一的 WL-only 例外）。 |
| `Completions.wl` | 读取装配后 paclet 中的 `AutoCompletionData/specialArgFunctions.tr`，把同一批规则通过 `` FEPrivate`AddSpecialArgCompletion `` 重新注册，让已运行的 FrontEnd 立即生效；不复制任何补全数据。 |
| `TypstForm.wl` | 表达式/盒子 → Typst 的 WL 参考渲染器与原生快路径封装。 |
| `TypstForm/*.wl` | 字符表、盒表、配置、模板等参考渲染数据（盒表同时用于生成 Rust 快照）。 |

包被重新加载时，先调用 `MathemeClose` 关闭链接，再清除公开与私有符号后重定义，避免旧定义残留。公开函数设为 `Protected`、`ReadProtected`；四个错误标签符号与 `MathemeDiagnostic` 只设为 `Protected`。

## 2. 调用管线

`MathemeCompile` / `MathemeToGraphics` 的路径：

1. `compileChecked` 用 `checkOptionRules` 校验选项名，用 `OptionValue` 按 Wolfram 优先级合并默认值与 `SetOptions`；
2. 归一化 `BasePath`（`Automatic` → `Directory[]`）、`CreationTimestamp`（`DateObject` → Unix 时间戳 + 偏移）与 `Features`（字符串 → 列表）；
3. `checkArgumentTypes["compile", …]` 按 `ArgumentTypes.wl` 的模式检查每个参数；
4. `validateOutputOptions` 检查格式级冲突：HTML 不支持分页、`MathemeToGraphics` 拒绝非矢量格式、PDF 分页要求 `"PDFTags" -> False`、PDF 专属选项不得用于其他格式；
5. `compileSource` 把 `TypstForm[...]` 转成字符串；`applyTemplate` 套用模板（完全展开后必须是字符串）；
6. `callUnchecked` 调用共享库，返回 Association 或抛出 ErrorTools `Failure`。

`MathemeToGraphics` 额外经过 `toGraphics`：优先取 Rust 直接生成的 `"Graphics"`；否则从 `"SVG"` 或 `"PDF"` 导入，并用 `uncropGraphics` 归一化 `PlotRange` / `ImagePadding` / `ImageSize`，避免页框裁切。

## 3. 桥接细节（`Core.wl`）

- **错误标签**：`MathemeLibraryError`、`MathemeCallError`、`MathemeCompileError`、`MathemeInternalError` 通过 `CreateErrorType` 注册一次；私有代码用 `Raise` 抛出，公开函数用 `Handle[_Failure]` 捕获并正常返回。
- **库加载**：`FindLibrary["matheme"]` 失败时回退到 paclet 内 `LibraryResources/$SystemID/` 下的平台库名。`loadFunctions[]` 惰性调用 `LibraryFunctionLoad[$library, "matheme_call", LinkObject, LinkObject]`，成功后重置原生 TypstForm 链接失败锁存。
- **统一调用**：`callUnchecked[name, args]` 发送信封；结果不是 Association 时卸载并清空 `$call`，抛 `MathemeLibraryError`。随后发出 warning 消息，把 `Status != "Success"` 的结果按 `ErrorKind` 映射为对应失败标签，并附上 `Diagnostics` 与 `FormattedCell`。
- **格式化**：`formatDiagnosticCell` 把诊断报告包成 `Cell[…, "Code"]`；`normalizeDiagnosticBorders` 把 Unicode 制表符替换为 ASCII，规避 FrontEnd 窄数学字形导致的错位。

详见 [WSTP 桥接协议](bridge.md)。

## 4. TypstForm 的双路径

`TypstForm` / `MathemeToTypst` / `BoxesToTypst` 先把表达式经 `MakeBoxes` 变成盒子，再走两条路径之一：

- **原生路径**：配置补丁能完全由 `matheme-box` 执行时，通过 `boxesToTypst` action 直接渲染，速度快；
- **WL 参考路径**：任何原生不支持的选项或盒子触发 `Unsupported`，回落到 `Kernel/TypstForm/Boxes.wl`，语义一致但较慢。

`NativeDiagnostics -> True` 会让回落原因以诊断消息暴露。选项全表与原生/回落对照见 [TypstForm 参数指南](../usages/typstform.md)。

## 5. 补全

`scripts/generate-completions.wl` 直接加载源码树中的 `Kernel/Matheme.wl`，枚举公开符号，从 `Options[f]` 或 `$argumentTypes` 读取选项名，生成 `AutoCompletionData/specialArgFunctions.tr` 直接写入装配后的 paclet；它不解析任何 Wolfram 源码来提取选项名。WL 专有的位置枚举目标写在 `Kernel/CompletionData.wl`。CI 无 kernel 时使用预生成表并核对源文件哈希。
