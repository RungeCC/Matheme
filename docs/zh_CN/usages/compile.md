---
title: "编译与结果"
date: "2026-11-29"
status: "current"
lang: zh_CN
---

# 编译与结果

`MathemeCompile` 返回 `"Format"` 指定的导出结果。`MathemeToGraphics` 则是独立的专门化入口——恰好一页矢量 `Graphics`、自己的模板表与诊断策略——详见 [图形输出](to-graphics.md)。

```wolfram
res = MathemeCompile[source, opts];
res["PDF"]        (* ByteArray —— 当 "Format" -> "PDF" *)
res["SVG"]        (* 每页一个字符串 —— 当 "Format" -> "SVG" *)
res["HTML"]       (* 字符串 —— 当 "Format" -> "HTML" *)
res["Graphics"]   (* Graphics 列表，每页一个 —— 当 "Format" -> "Graphics" *)
```

## 1. 选项

| 选项 | 默认值 | 含义 |
| --- | --- | --- |
| `"Inputs"` | `<\|\|>` | 注入为 Typst `sys.inputs`。支持字符串、有符号 64 位整数、机器实数、布尔、列表、Association、`ByteArray`。 |
| `"BasePath"` | `Directory[]` | 相对 `#include` / `#image` 路径的根目录。 |
| `"AllowDownloads"` | `False` | 本次调用是否允许下载缺失的 Universe 包。 |
| `"TypstTemplate"` | `Automatic` | `TypstForm` 输入用 `"Equation"`；字符串输入原样使用。`None` 关闭模板，也可传内置名称、`StringTemplate` / `TemplateObject` 或函数。 |
| `"Format"` | `"PDF"` | `"PDF"`、`"SVG"`（每页字符串）、`"HTML"`、`"Graphics"`（别名 `"Vector"`）。 |
| `"Pages"` | `All` | 分页格式支持整数、列表、`Span` 或 `"1,3-5"` 形式的过滤器。PDF 分页需配合 `"PDFTags" -> False`，且必须至少选中一页。HTML 不支持分页。 |
| `"PDFStandard"` | `Automatic` | PDF 版本、归档标准、无障碍标准，或兼容的组合列表。仅对 PDF 生效。 |
| `"PDFTags"` | `True` | 输出带标签的 PDF 无障碍结构。仅对 PDF 生效。 |
| `"CreationTimestamp"` | `Automatic` | `None`、`DateObject` 或 Unix 时间戳。带固定时区偏移时同时作为 Typst `datetime.today()` 的默认偏移。 |
| `"Features"` | `{}` | 实验性 Typst 特性：`"html"`、`"bundle"`、`"a11y-extras"`。 |
| `"Evaluate"` | `None` | 在主模块作用域中求值的 Typst 代码；使用项目相对路径、库样式，并可查询整份文档。结果显示在 `"Evaluated"`。 |

`"AllowDownloads"` 默认关闭：可以逐次传入 `"AllowDownloads" -> True`，或在 [设置](settings-and-caches.md) 中设定 `"Downloads" -> True`。MiTeX 模板需要下载 `@preview/mitex:0.2.7`，缓存之前须允许下载。

### 校验层次

Wolfram 侧在加载共享库之前检查选项名、表达式类型、Serde 枚举值与格式级冲突；Rust 侧校验取值范围与导出器约束。有理数与任意精度实数会转为机器精度并发出警告；超出 Typst 范围的整数变成 `none` 并发出警告。

## 2. 结果

成功时返回普通 Association。分页格式携带 `"Pages"`（导出页数）与 `"TotalPages"`（编译总页数）。当存在诊断时还会携带 `"Diagnostics"` 与 `"FormattedCell"`。

```wolfram
pdf = MathemeCompile["= Hello $x^2$"];
pdf["PDF"]       (* ByteArray *)
pdf["Pages"]     (* 导出页数 *)
pdf["TotalPages"]
```

`MathemeCompile` 的 `"Format" -> "Graphics"` 直接从 Typst `Frame` 树生成矢量 `Graphics`，每页一个；`"Pages"` 筛选导出哪些页。`MathemeToGraphics` 在同一原生路径外加上单页契约，并把 `"SVG"` / `"PDF"` 保留为导入回退，详见 [图形输出](to-graphics.md)。`MathemeCompile` 和 CLI 返回的 SVG 保留 Typst 以 `pt` 表示的物理页面尺寸。将 SVG 导入为 `Graphics` 时，Rust 桥接层会按 Wolfram 导入器的行为调整视口尺寸，WL 再调整 `PlotRange` 和 `ImageSize`，避免页框裁掉字形下伸部或斜体超界。

## 3. 模板

`MathemeCompile` 内置的 `"TypstTemplate"` 预设（图形入口有自己的一套模板，并把这些名字作为别名接受）：

| 名称 | 用途 |
| --- | --- |
| `"Equation"` | 显示数学（`$$…$$`） |
| `"InlineEquation"` | 行内数学（`$…$`） |
| `"Text"` | 原样文本 |
| `"MiTeXEquation"` / `"MiTeXInlineEquation"` / `"MiTeXText"` | 经 `@preview/mitex:0.2.7` 转换 |

```wolfram
MathemeCompile["x^2 + y^2 = z^2", "TypstTemplate" -> "Equation"]
MathemeCompile["E = mc^2", "TypstTemplate" -> StringTemplate["$``$"]]
MathemeCompile["E = mc^2", "TypstTemplate" -> None]   (* 不做模板包装 *)
```

模板必须是 `None`、内置名称字符串、`StringTemplate`、`TemplateObject` 或接受单个字符串的函数；否则返回 `MathemeCallError`。`TypstRaw` 与按类型自定义的 `MakeTypst` 钩子在表达式转换阶段生效，详见 [TypstForm 参数指南](typstform.md)。

## 4. 错误与诊断

失败返回 ErrorTools `Failure` 对象，不中断求值。所有失败都由 `Kernel/Errors.wl` 中的模板构造；参数形状不合法时还有兜底 downvalue，调用不会保持未求值：

```wolfram
res = MathemeCompile["#let x ="];
FailureQ[res]         (* True *)
res[[1]]              (* MathemeCompileError *)
res["Diagnostics"]    (* 结构化诊断 *)
res["FormattedCell"]  (* Notebook 就绪的 Code Cell 报告 *)
```

| 标签 | 触发条件 |
| --- | --- |
| `MathemeCompileError` | Typst 编译、导出或求值失败 |
| `MathemeCallError` | 参数、选项、选项组合或设置无效 |
| `MathemeLibraryError` | 共享库无法加载，或 WSTP 传输 / 信封协议失败 |
| `MathemeInternalError` | 后端发生意外的 panic 或不变量破坏 |

`Diagnostics` 的每项含 `"Severity"`（`"Error"` / `"Warning"` / `"Hint"`）、`"Source"`（`"Typst"` / `"Graphics"` / `"Conversion"` / `"Package"` / `"Host"`）、`"Message"`、`"Location"`、`"Hints"` 与 `"Trace"`。warning 以 `MathemeDiagnostic::warning` 消息发出；hint 静默保留在 `Diagnostics` 与 `FormattedCell` 中。`MathemeToGraphics` 允许用 `"WarningHandler"`（`"Message"`、`"Print"`、`"Notebook"`、`"Failure"`、`None` 或函数）改写或抑制警告通道，详见 [图形输出](to-graphics.md#5-警告与错误)。
