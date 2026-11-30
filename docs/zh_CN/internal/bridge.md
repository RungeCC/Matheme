---
title: "WSTP 桥接协议"
date: "2026-11-29"
status: "current"
lang: zh_CN
---

# WSTP 桥接协议

## 1. 单一入口

共享库只导出一个 LinkObject 函数 `matheme_call`。WL 侧通过 `LibraryFunctionLoad[…, "matheme_call", LinkObject, LinkObject]` 加载，所有调用走同一个信封：

```wolfram
<|"Action" -> "compile", "Arguments" -> <|"Source" -> "…", …|>|>
```

`matheme::call::serve` 读取信封，解析为 `crate::Action`，注入宿主字体路径，执行 handler，写回统一结果 Association。逐次 `"AllowDownloads"` 开关不在 `serve` 中处理，而是在 `matheme-world` 的编译入口（`compile_document`）中放行。

## 2. Action 表

action 名、参数结构体与 handler 在 `crates/matheme/src/lib.rs` 的 `wl_actions!` 中集中声明——这是 action 名的唯一真相源。带 `[no_host_fonts]` 的 action 不注入宿主字体路径。

| Action | WL 函数 | 参数 |
| --- | --- | --- |
| `compile` | `MathemeCompile` / `MathemeToGraphics` | `compile::CompileArgs` |
| `boxesToTypst` | `BoxesToTypst` | `boxes::BoxesArgs` |
| `version` | `MathemeVersion` | 无 |
| `settings` | `SetMatheme[]` | 无 |
| `setSettings` | `SetMatheme[rules…]` | `settings::SettingsPatchArgs` |
| `resetSettings` | `ResetMatheme[]` | 无 |
| `warmup` | `MathemeWarmup` | `cache::WarmupArgs` |
| `reloadFonts` | `MathemeReloadFonts` | 无 |
| `reloadPackages` | `MathemeReloadPackages` | 无 |
| `queryFonts` | `MathemeQueryFonts` | `query::FontQueryArgs` |
| `queryPackages` | `MathemeQueryPackages` | `query::PackageQueryArgs` |
| `clearCache` | `ClearMathemeCache` | `cache::ClearCacheArgs` |
| `close` | `MathemeClose` | 无 |

新增 action 时必须同步 `Kernel/Core.wl` 的 `$displayNames`，否则错误信息会退化为原始 action 名。参数解码器用 `wl_args!` 声明，参数模式由 `matheme-option-schema` 导出到 `Kernel/ArgumentTypes.wl`。

`MathemeToGraphics` 在 `"SVG"` 请求中设置内部参数 `"SvgForGraphics"`。Rust 桥接层随后为导入去掉根元素的 `width` 和 `height` 中的 `pt` 后缀。直接导出的 SVG 保留物理尺寸。

## 3. 结果与失败

成功结果是不含内部 `"Status"` / `"DiagnosticReport"` 字段的 Association；失败通过 `"Status" != "Success"` 与 `"ErrorKind"` 传递。

`"ErrorKind"` 与 WL 失败标签的对应：

| `ErrorKind` | WL 标签 | 含义 |
| --- | --- | --- |
| `Call` | `MathemeCallError` | 用户参数、选项或组合无效 |
| `Compile` | `MathemeCompileError` | Typst 编译、布局、导出或求值失败 |
| `Library` | `MathemeLibraryError` | LibraryLink / WSTP 传输或信封协议不匹配 |
| `Internal` | `MathemeInternalError` | 捕获到的 Rust panic 或不可恢复的内部不变量破坏 |

`serve` 用 `catch_unwind` 捕获 panic 并映射为 `Internal`，避免把 Rust panic 直接抛给 Wolfram。WL 侧 `Kernel/Core.wl` 用 `Kernel/Errors.wl` 的模板把这些字段包装成 ErrorTools `Failure`，挂上 `Diagnostics` 与 `FormattedCell`。

## 4. 诊断

诊断是独立于失败通道的附带数据。每项含 `"Severity"`、`"Source"`、`"Message"`、`"Location"`、`"Hints"`、`"Trace"`。

- `"Error"` 随失败对象返回；
- `"Warning"` 除保留在 `Diagnostics` 外，还由 WL 侧以 `MathemeDiagnostic::warning` 消息发出；
- `"Hint"` 只保留在 `Diagnostics` / `FormattedCell`，不产生消息。

`DiagnosticReport` 是在 Notebook 中显示的多行文本。`matheme-world::diagnostics` 使用 codespan 的 ASCII 字符集绘制代码片段边框，并保留源码和消息中的 Unicode。`Kernel/Core.wl` 把报告包成 `Cell[…, "Code"]`。

## 5. 共享状态

- **宿主字体路径**：Wolfram 安装自带的字体目录由桥接层注入 `matheme-world`，不属于用户设置。
- **下载开关**：`"AllowDownloads"` 逐次开启时通过 `enter_call_downloads` 在调用期间放行；用户级 `"Downloads"` 设置则是进程级默认。
- **库生命周期**。`MathemeClose[]` 调用 `close` 操作清空缓存，再用 `LibraryFunctionUnload` 卸载库。下次需要使用该库时会重新加载。即使上次桥接调用失败，每次符合条件的转换仍会尝试调用原生 TypstForm。

## 6. WSTP 通用层

`crates/matheme-wstp` 提供 `WstpLink` 封装、`KernelSession`（持久内核会话）、协议符号与 Wolfram 安装探测。它同时供 `matheme` 与 `matheme-cli` 使用，使 `matheme-wl` 保持零 WSTP / 原生库依赖。
