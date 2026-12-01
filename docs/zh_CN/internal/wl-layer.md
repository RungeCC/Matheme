---
title: "WL 包层"
date: "2026-11-29"
status: "current"
lang: zh_CN
---

# WL 包层

Wolfram 侧全部代码在 `Kernel/`，采用 Wolfram 结构化包格式（SPF）。``Kernel/init.wl`` 是 loader：调用 `PackageInitialize`，由它扫描所有源文件并建立作用域。每个源文件在开头就地声明自己的 `PackageExported` / `PackageScoped` / `PackageImport`。公开符号在 ``Runge`Matheme``；只有真正跨文件共享的辅助函数（67 个）放在 ``Runge`Matheme`PackageScope``，其余辅助函数一律由 SPF 隔离为文件私有。没有集中声明文件。``Kernel/Finalize.wl`` 在所有源文件加载后设置参数模式并保护公开符号。

## 1. 文件分工

| 文件 | 内容 |
| --- | --- |
| `init.wl` | 由 `PacletInfo.m` 指定的 SPF 加载器。处理重载清理，使用 `IgnoreFiles` 和 `LoadLastFiles` 调用 `PackageInitialize`，最后注册前端补全。作用域由各源文件自行声明。 |
| `Finalize.wl` | SPF 收尾：设置 `SyntaxInformation` 并保护公开符号。最后加载。 |
| `Matheme.wl` | 公开 `::usage` 消息及设置、查询和缓存函数。 |
| `Errors.wl` | 失败标签、FailureTemplate 风格的构造器、`Raise`/`Handle` 辅助函数，以及唯一的 warning 通道（`MathemeDiagnostic::warning`）。通过 `PackageImport` 声明 ``Wolfram`ErrorTools``；`Core.wl`、`Compile.wl`、`Matheme.wl` 也各自声明，因为 `PackageImport` 只对所在文件生效。 |
| `Core.wl` | WSTP 桥接、库生命周期、选项校验、后端 Failure 映射、诊断单元格格式化、`MathemeClose`。 |
| `Compile.wl` | 两个入口共用的 Typst 模板、编译选项与校验、`MathemeCompile`，以及 `MathemeToGraphics` 那一半：图形专属模板表、由笔记本调色板与文字设置构建的页面设置、`String` / `TypstForm` / `TeXForm` 分派、单页契约、`Magnification` 与矢量结果组装。 |
| `ArgumentTypes.wl` | 生成文件：每个 action 的参数模式，由 Rust schema 生成器导出。 |
| `CompletionData.wl` | WL 专有的位置参数补全数据（唯一的 WL-only 例外）。 |
| `Completions.wl` | 读取装配后 paclet 中的 `AutoCompletionData/specialArgFunctions.tr`，把同一批规则通过 `` FEPrivate`AddSpecialArgCompletion `` 重新注册，让已运行的 FrontEnd 立即生效；不复制任何补全数据。 |
| `TypstForm.wl` | 公开的表达式和盒子转换函数、WL 参考渲染器及原生快路径。 |
| `TypstForm/*.wl` | 字符表、盒表、配置、模板等参考渲染数据（盒表同时用于生成 Rust 快照）。 |

重新加载时，loader 先调用 `MathemeClose` 关闭链接，再解除保护并清除公开与包级作用域符号，然后由 `PackageInitialize` 重新定义；文件私有符号在文件被重新读取时被覆盖。`Finalize.wl` 将公开函数设为 `Protected`、`ReadProtected`；四个错误标签符号与 `MathemeDiagnostic` 只设为 `Protected`。

## 2. 调用管线

`MathemeCompile` 的路径：

1. `Compile.wl` 中的 `compileOptions` 用 `checkOptionRules` 校验选项名，并用 `OptionValue` 解析选项值，包括通过 `SetOptions` 设置的默认值。
2. 归一化 `BasePath`（`Automatic` → `Directory[]`）、`CreationTimestamp`（`DateObject` → Unix 时间戳 + 偏移）与 `Features`（字符串 → 列表）；
3. `checkArgumentTypes["compile", …]` 按 `ArgumentTypes.wl` 的模式检查每个参数；
4. `validateOutputOptions` 检查格式级冲突：HTML 不支持分页、PDF 分页要求 `"PDFTags" -> False`、PDF 专属选项不得用于其他格式；
5. `compileSource` 把 `TypstForm[...]` 转成字符串；`applyTemplate` 套用模板（完全展开后必须是字符串）；
6. `callUnchecked` 调用共享库，返回 Association 或抛出 ErrorTools `Failure`。

`MathemeToGraphics` 共用选项解析、后端参数校验和桥接调用，并有自己的选项默认值与模板表。页面设置由 `"Background"`、`"Foreground"`、`"FontSize"` 和 `"FontFamily"` 构建。它要求恰好一页，页数不符时返回 `MathemeCompileError` 并保留可用的诊断数据。成功时按 `"Magnification"` 缩放 `ImageSize`，返回 `"Graphics"` 及可用的 `"Diagnostics"`、`"FormattedCell"` 和 `"Evaluated"` 字段。

两个公开入口都有最后的 `___` 兜底 downvalue：参数形状不合法时返回 `MathemeCallError`，调用不会保持未求值。`graphicsPages` 优先使用 Rust 生成的原生矢量帧，否则导入 `"SVG"` 或 `"PDF"` 结果。Rust 桥接层只为 Wolfram 导入调整 SVG 视口尺寸，导入页的 `PlotRange` 和 `ImageSize` 由 WL 归一化。

## 3. 错误处理（`Errors.wl`）

WL 层采用与 Morphe 的 `Error.wl` 相同的 ErrorTools 模型：私有代码抛出 `Failure`，公开入口用 `Handle[_Failure]` 捕获。所有失败都由 `makeFailureTemplate` 构造，标签、消息参数与元数据集中声明。`releaseFailure` 生成值，`raiseFailure` 抛出该值。库错误通过这一层把消息模板和参数直接传给 `CreateFailure`。ErrorTools V1 缺少 `FailureTemplate` API，因此 Matheme 通过 `CreateFailure`、`Raise` 和 `Handle` 实现模板层。

三种结果通道严格区分：非法输入变成 `Failure`；后端 warning 走 `emitWarnings`，其 sink 按调用选择（`Automatic` → `MathemeDiagnostic::warning` 消息，`"Print"` → Code 单元，`"Notebook"` → 警告笔记本，`"Failure"` → 成功调用后由 `callUnchecked` 抛 `MathemeCompileError`，`None` → 静默，或接收警告 Association 列表的函数）；hint 只保留在 `Diagnostics` / `FormattedCell`。`MathemeCompile` 固定使用默认 sink，`MathemeToGraphics` 以 `"WarningHandler"` 暴露它。`Quiet` 仅用于预期的环境缺失（库不存在、清理时的卸载、可能不存在的 FrontEnd API），且已知消息名时只压制那一条。

## 4. 桥接细节（`Core.wl`）

- **错误标签**：`MathemeLibraryError`、`MathemeCallError`、`MathemeCompileError`、`MathemeInternalError` 在 `Errors.wl` 中通过 `CreateErrorType` 注册；所有 `Failure` 由 `Errors.wl` 的模板构造，公开函数用 `Handle[_Failure]` 捕获并正常返回。
- **库加载**。先尝试 `FindLibrary["matheme"]`，再尝试 `Kernel/` 同级的 `LibraryResources/$SystemID/`，最后尝试源码树中的相对路径 `output/Matheme/LibraryResources/$SystemID/`。`loadFunctions[]` 按需调用 `LibraryFunctionLoad[$library, "matheme_call", LinkObject, LinkObject]`。即使上次调用失败，每次符合条件的转换仍会尝试通过桥接调用原生 TypstForm。
- **统一调用**：`callUnchecked[name, args, sink, operation]` 发送信封；结果不是 Association 时卸载并清空 `$call`，抛 `MathemeLibraryError`。随后把 warning 分派给 `sink`（默认 `Automatic` = 消息），把 `Status != "Success"` 的结果按 `ErrorKind` 映射为对应失败标签，并附上 `Diagnostics` 与 `FormattedCell`。`operation` 指明发起调用的公开函数，因此共享的 `compile` 动作在 `MathemeToGraphics` 名下调用时会报告 `MathemeToGraphics`。
- `diagnosticCell` 为警告和报告提供相同的 `Cell[…, "Code"]` 布局。`matheme-world::diagnostics` 在发送报告前把代码片段边框转成 ASCII。

详见 [WSTP 桥接协议](bridge.md)。

## 5. TypstForm 的双路径

`TypstForm` / `MathemeToTypst` / `BoxesToTypst` 先把表达式经 `MakeBoxes` 变成盒子，再走两条路径之一：

- **原生路径**：配置补丁能完全由 `matheme-box` 执行时，通过 `boxesToTypst` action 直接渲染，速度快；
- **WL 参考路径**：任何原生不支持的选项或盒子触发 `Unsupported`，回落到 `Kernel/TypstForm/Boxes.wl`，语义一致但较慢。

`NativeDiagnostics -> True` 会让回落原因以诊断消息暴露。选项全表与原生/回落对照见 [TypstForm 参数指南](../usages/typstform.md)。

## 6. 补全

`scripts/generate-completions.wl` 通过 `Kernel/init.wl` 加载源码包，枚举公开符号，并从 `Options[f]` 或 `$argumentTypes` 读取选项。脚本把 `AutoCompletionData/specialArgFunctions.tr` 直接写入装配后的 paclet。Wolfram 专用的位置参数补全来自 `Kernel/CompletionData.wl`。无内核的 CI 根据[开发说明](../development.md#生成文件)所列源文件核对预生成补全表的清单。

FrontEnd 按参数位置查找字符串补全。对于接受选项规则的函数，生成的条目会跳过位置参数，然后在与支持的选项数量相等的参数位置上重复提供选项名候选。例如，在 `MathemeCompile["1", "TypstTemplate" -> x,` 后输入 `"F"` 会提示 `"Format"`。
