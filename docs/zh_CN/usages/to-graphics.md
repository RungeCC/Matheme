---
title: "图形输出"
date: "2026-12-01"
status: "current"
lang: zh_CN
---

# 图形输出

`MathemeToGraphics` 渲染 Typst 标记、TeX 和 Wolfram 表达式。成功时直接返回一个矢量 `Graphics` 对象。

## 1. 单页契约

每个图形模板都以自适应页面开头：

```typst
#set page(width: auto, height: auto, margin: 0pt, fill: …)
```

页面紧贴内容，因此一次调用就是一页。如果源码仍然产生了多页——显式 `#pagebreak()`、超出页面的块——结果会被拒绝并返回 `MathemeCompileError`；需要分页时请使用 [`MathemeCompile`](compile.md)。`"Pages"` 不是 `MathemeToGraphics` 的选项。

返回值可以直接交给 `Show` 等 Wolfram 函数。

```wolfram
g = MathemeToGraphics[x^2 + y^2];
Show[g]
```

## 2. 选项

| 选项 | 默认值 | 含义 |
| --- | --- | --- |
| `"TypstTemplate"` | `Automatic` | 图形模板：`Automatic`（按源码头部推断）、预设名、`None`、`StringTemplate` / `TemplateObject`，或函数。 |
| `"Format"` | `"Graphics"` | `"Graphics"` 从 Typst 的 `Frame` 树直接构建页面；`"SVG"`、`"PDF"` 走导入回退，供原生提取器无法处理的文档使用。`"HTML"` 等其它取值被拒绝。 |
| `"Background"` | `Automatic` | 页面填充。`Automatic` 读取求值笔记本的 `Background`；`None` 保持透明；否则是颜色、`Opacity[a, color]`、十六进制字符串如 `"#1e1e1e"`，或 Typst paint 表达式如 `"rgb(250, 250, 245)"`。 |
| `"Foreground"` | `Automatic` | 文字与数学的默认填充色。`Automatic` 读取笔记本的 `FontColor`。`None` 保留 Typst 默认值。接受与 `"Background"` 相同的填充值。 |
| `"FontSize"` | `Automatic` | 文字尺寸，按打印机点（pt）转成 Typst 的 `pt`。`Automatic` 保留 Typst 默认值。 |
| `"FontFamily"` | `Automatic` | 字体名或字体名列表，原样传给 Typst。`Automatic` 保留 Typst 默认值。 |
| `"Magnification"` | `1` | 作用于结果 `Graphics` 的正放大系数。 |
| `"WarningHandler"` | `Automatic` | 警告的呈现方式，见 [§5](#5-警告与错误)。 |
| `"Inputs"` | `<\|\|>` | 注入为 Typst 的 `sys.inputs`。 |
| `"BasePath"` | `Directory[]` | 相对 `#include` / `#image` 路径的根目录。 |
| `"AllowDownloads"` | `False` | 本次调用是否允许下载缺失的 Universe 包。MiTeX 模板需要 `@preview/mitex:0.2.7`。 |
| `"CreationTimestamp"` | `Automatic` | 固定时间戳，保证可复现；同时作为 `datetime.today()` 的默认偏移。 |
| `"Features"` | `{}` | 实验性 Typst 特性。 |

需要 `"Pages"`、`"PDFStandard"`、`"PDFTags"` 或 `"Evaluate"` 时，使用 `MathemeCompile`。如需同时取得求值结果和矢量图形页，请在 `MathemeCompile` 中使用 `"Format" -> "Graphics"` 和 `"Evaluate"`。

## 3. 模板

| 名称 | 源码语言 | 包装 |
| --- | --- | --- |
| `"Math"`（别名 `"Equation"`） | Typst 数学 | `$ … $` |
| `"InlineMath"`（别名 `"InlineEquation"`） | Typst 数学 | `$…$` |
| `"Content"`（别名 `"Text"`） | Typst 标记 | 原样使用 |
| `"TeXMath"`（别名 `"MiTeXEquation"`） | TeX 数学 | `#mitex("…")` |
| `"TeXInlineMath"`（别名 `"MiTeXInlineEquation"`） | TeX 数学 | `#mi("…")` |
| `"TeXContent"`（别名 `"MiTeXText"`） | TeX 文本 | `#mitext("…")` |

`Automatic` 为字符串使用 `"Content"`，为 `TeXForm[...]` 使用 `"TeXMath"`，为 `TypstForm[...]` 使用 `"Math"`。其他 Wolfram 表达式会自动包装成 `TypstForm`。若需设置转换选项，可显式传入 `TypstForm[expr, opts]`。

```wolfram
MathemeToGraphics["x^2 + y^2"]
MathemeToGraphics["x^2 + y^2", "TypstTemplate" -> "Math"]
MathemeToGraphics[x^2 + y^2]
MathemeToGraphics[TypstForm[x^2 + y^2]]
MathemeToGraphics[TeXForm["\\frac{1}{2}"]]
MathemeToGraphics[TeXForm[1/2 + x]]
```

说明：

- 页面设置会被前置到每个模板，包括用户提供的 `StringTemplate`、`TemplateObject` 或函数，以满足单页承诺。想整篇自己写就传 `"TypstTemplate" -> None`。
- 语言不匹配的预设会返回 `MathemeCallError`：TeX 预设不能包裹 `TypstForm[…]`，Typst 预设也不能包裹 `TeXForm[…]`。字符串对所有预设都合法，因为只有调用者知道它是 Typst 还是 TeX。
- MiTeX 预设首次使用时下载 `@preview/mitex:0.2.7`；允许一次下载（`"AllowDownloads" -> True`，或在 [设置](settings-and-caches.md) 中设 `"Downloads" -> True`），之后走缓存。

## 4. 颜色、文字与放大

`"Background"` 与 `"Foreground"` 默认跟随求值笔记本，因此暗色主题不必额外配置就能得到浅色墨。WL 依次通过 `CurrentValue`、`AbsoluteOptions`（解析样式表继承值）、`Options` 读取 `Background` 与 `FontColor`；没有前端时这些探测静默失败，页面保持透明并使用 Typst 默认墨色。`None` 显式关闭某个通道，导出时通常正是所需：

```wolfram
MathemeToGraphics[TypstForm[x^2], "Background" -> None]
MathemeToGraphics[TypstForm[x^2], "Foreground" -> RGBColor[0.1, 0.2, 0.8]]
MathemeToGraphics[TypstForm[x^2], "Background" -> "#f5f5f0"]
MathemeToGraphics[TypstForm[x^2], "Background" -> "rgb(250, 250, 245)"]
```

`"Foreground"`、`"FontSize"`、`"FontFamily"` 会被转换为 Typst 的 `#set text(…)` 规则，对标记与数学同时生效。请使用 Typst 可用的字体族名称。

```wolfram
MathemeToGraphics[TypstForm[x^2], "FontSize" -> 20, "Foreground" -> Blue]
```

`"Magnification"` 在 Wolfram 侧通过缩放 `ImageSize` 实现。原生页面是分辨率无关的：`Thickness` 存为绘图宽度的比例，字形是路径，所以放大视口会同时放大线宽、字形与间距，而不是让它们相对更大的画布变细。`"SVG"` 与 `"PDF"` 导入路径同样应用该缩放。

## 5. 警告与错误

发生错误时返回 `Failure` 并附上可用的 `"Diagnostics"` 和 `"FormattedCell"`。渲染成功且有警告时，`"WarningHandler"` 控制同一份格式化报告的呈现方式。仅含提示的报告不会触发处理器。

| 取值 | 行为 |
| --- | --- |
| `Automatic` | 在笔记本内核中打印格式化报告。命令行内核发出 `MathemeDiagnostic::warning` 消息。 |
| `"Message"` | 每条警告发出一条 `MathemeDiagnostic::warning` 消息。 |
| `"Print"` | 将 `"FormattedCell"` 中的 `Cell` 打印一次。 |
| `"Notebook"` | 在标题为 “Matheme warnings” 的笔记本中打开同一个单元。没有前端时使用 `"Print"`。 |
| `"Failure"` | 返回 `MathemeCompileError`，附上原始的 `"Diagnostics"` 和 `"FormattedCell"`。 |
| `None` / `"Quiet"` | 静默处理编译警告。 |
| 函数或已定义的符号 | 接收一次 `"FormattedCell"` 中存放的 `DisplayForm[Cell[…]]`。 |

```wolfram
MathemeToGraphics[src, "WarningHandler" -> None]
MathemeToGraphics[src, "WarningHandler" -> "Failure"]
MathemeToGraphics[src, "WarningHandler" -> (CellPrint[First[#]] &)]
```

## 6. 从 `"Format" -> "Graphics"` 迁移

- 直接使用返回的 `Graphics`，去掉原来的 `[["Graphics", 1]]` 提取操作。
- `"Format" -> "Graphics"` 仍然选择原生 Frame；`"SVG"`、`"PDF"` 仍然导入。只有 `"HTML"` 等取值被移除。
- 分页源码返回 `MathemeCompileError`。需要分页或 PDF 专用设置时，请在 `MathemeCompile` 中使用 `"Pages"`、`"PDFStandard"` 或 `"PDFTags"`。
- `"TypstTemplate"` 预设仍然接受，但作为图形模板表的别名。
- 字符串输入现在按 `"Content"` 模板包装（自适应页面），不再原样透传。想要旧的「文档放在 A4 页里」行为，请传 `"TypstTemplate" -> None`。
