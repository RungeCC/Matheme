---
title: "图形输出"
date: "2026-12-01"
status: "current"
lang: zh_CN
---

# 图形输出

`MathemeToGraphics` 不是「换一个 `"Format"` 的 `MathemeCompile`」，而是一个专门化的入口：它永远返回恰好一页矢量 `Graphics`，并拥有自己的选项集、模板表与诊断策略。

## 1. 单页契约

每个图形模板都以自适应页面开头：

```typst
#set page(width: auto, height: auto, margin: 0pt, fill: …)
```

页面紧贴内容，因此一次调用就是一页。如果源码仍然产生了多页——显式 `#pagebreak()`、超出页面的块——结果会被拒绝并返回 `MathemeCompileError`；需要分页时请使用 [`MathemeCompile`](compile.md)。`"Pages"` 不是 `MathemeToGraphics` 的选项。

干净的结果里只有页面本身，常见用法不必再翻键：

```wolfram
res = MathemeToGraphics[TypstForm[x^2 + y^2]]
res[["Graphics", 1]]
```

`"Diagnostics"`、`"FormattedCell"`、`"Evaluated"` 只在确实有内容时出现：有警告或提示，或显式请求了 `"Evaluate"`。`"Pages"` 与 `"TotalPages"` 永不返回。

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
| `"Evaluate"` | `None` | 在主模块作用域求值的 Typst 代码，结果出现在 `"Evaluated"` 下。 |

`MathemeCompile` 中描述分页或非矢量导出的选项——`"Pages"`、`"PDFStandard"`、`"PDFTags"`——不被接受，会作为未知选项报告。

## 3. 模板

| 名称 | 源码语言 | 包装 |
| --- | --- | --- |
| `"Math"`（别名 `"Equation"`） | Typst 数学 | `$ … $` |
| `"InlineMath"`（别名 `"InlineEquation"`） | Typst 数学 | `$…$` |
| `"Content"`（别名 `"Text"`） | Typst 标记 | 原样使用 |
| `"TeXMath"`（别名 `"MiTeXEquation"`） | TeX 数学 | `#mitex("…")` |
| `"TeXInlineMath"`（别名 `"MiTeXInlineEquation"`） | TeX 数学 | `#mi("…")` |
| `"TeXContent"`（别名 `"MiTeXText"`） | TeX 文本 | `#mitext("…")` |

`Automatic` 按源码头部选择：裸字符串是 Typst 标记，取 `"Content"`；`TypstForm[…]` 是 Typst 数学，取 `"Math"`；`TeXForm[…]` 是 TeX，取 `"TeXMath"`。`MathemeCompile` 的预设名保留为别名，所以 `"TypstTemplate" -> "Equation"` 仍然可用。

```wolfram
MathemeToGraphics["x^2 + y^2"]
MathemeToGraphics["x^2 + y^2", "TypstTemplate" -> "Math"]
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

致命错误永远以 Failure 返回；`"WarningHandler"` 只决定警告如何呈现。

| 取值 | 行为 |
| --- | --- |
| `Automatic` / `"Message"` | 每条警告变成 `MathemeDiagnostic::warning` 消息。 |
| `"Print"` | 每条警告打印为带边框的 Code 单元，警告为黄色。 |
| `"Notebook"` | 警告收集进标题为 “Matheme warnings” 的笔记本；没有前端时退化为 `"Print"`。 |
| `"Failure"` | 带警告的成功调用返回 `MathemeCompileError`，其中携带同样的 `"Diagnostics"`。 |
| `None` / `"Quiet"` | 完全不发出；`"Diagnostics"` 与 `"FormattedCell"` 仍留在结果里。 |
| 函数或已定义的符号 | 接收警告 Association 列表；每项含 `"Severity"`、`"Source"`、`"Message"`、`"Location"`、`"Hints"`、`"Trace"`。 |

```wolfram
MathemeToGraphics[src, "WarningHandler" -> None]
MathemeToGraphics[src, "WarningHandler" -> "Failure"]
MathemeToGraphics[src, "WarningHandler" -> (Print /@ # &)]
```

这对应 [Morphe](https://github.com/RungeCC/Morphe) 的 `"TypstErrorHandler"` 思路，同时保留了本包既有的 `Failure` 通道：提示永不升级为消息，错误永远不需要处理器，因为它本身就是 Failure。

## 6. 从 `"Format" -> "Graphics"` 迁移

- `"Format" -> "Graphics"` 仍然选择原生 Frame；`"SVG"`、`"PDF"` 仍然导入。只有 `"HTML"` 等取值被移除。
- 分页源码返回 `MathemeCompileError`。需要分页或 PDF 专用设置时，请在 `MathemeCompile` 中使用 `"Pages"`、`"PDFStandard"` 或 `"PDFTags"`。
- `"TypstTemplate"` 预设仍然接受，但作为图形模板表的别名。
- 字符串输入现在按 `"Content"` 模板包装（自适应页面），不再原样透传。想要旧的「文档放在 A4 页里」行为，请传 `"TypstTemplate" -> None`。
