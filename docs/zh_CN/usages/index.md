---
title: "使用说明总览"
date: "2026-11-29"
status: "current"
lang: zh_CN
---

# 使用说明总览

`` Get["Runge`Matheme`"] `` 之后可用的公开函数如下。所有选项名都是字符串，遵循 Wolfram 的 `OptionValue` 优先级，`SetOptions` 对公开函数生效。

| 函数 | 用途 |
| --- | --- |
| `MathemeCompile[source, opts]` | 编译 Typst 源码为 `"PDF"`（默认）、`"SVG"`、`"HTML"` 或 `"Graphics"` |
| `MathemeToGraphics[source, opts]` | 返回恰好一页矢量 `Graphics`；拥有自己的模板表、跟随笔记本的颜色与警告策略 |
| `TypstForm[expr, opts]` | 把 Wolfram 表达式格式化为可打印的 Typst 数学表达式 |
| `MathemeToTypst[expr, opts]` | 把表达式转换为 Typst 数学字符串 |
| `BoxesToTypst[boxes, opts]` | 把 Wolfram Box 表达式转换为 Typst 数学字符串 |
| `TypstRaw[str]` | 在转换过程中嵌入字面 Typst 片段 |
| `MakeTypst[expr]` / `MakeTypst[expr, conv]` | 按类型自定义转换的 UpValue 钩子 |
| `SetMatheme[]` / `SetMatheme[rules...]` / `ResetMatheme[]` | 查看、更新、重置进程级设置 |
| `MathemeQueryFonts[filters]` / `MathemeQueryPackages[filters]` | 查询缓存的字体/包元数据 |
| `MathemeWarmup[opts]` / `MathemeReloadFonts[]` / `MathemeReloadPackages[]` / `ClearMathemeCache[targets]` | 预热与管理缓存 |
| `MathemeVersion[]` / `MathemeClose[]` | 版本信息；释放已加载的 DLL |

`source` 可以是 Typst 源码字符串、`TypstForm[...]`（Typst 数学）或 `TeXForm[...]`（经 mitex 的 TeX 数学）。`MathemeCompile` 的 `TypstForm` 输入自动套用 `"Equation"` 模板；`MathemeToGraphics` 按源码头部选择 `"Content"`、`"Math"` 或 `"TeXMath"`。

## 按主题阅读

- [编译与结果](compile.md) —— 编译选项、分页、模板、结果与错误、诊断
- [图形输出](to-graphics.md) —— `MathemeToGraphics` 的单页契约、专属模板表、笔记本颜色、文字设置、放大与警告处理器
- [设置与缓存](settings-and-caches.md) —— 设置键、查询过滤器、缓存生命周期
- [TypstForm 参数指南](typstform.md) —— 表达式 → Typst 的全部选项与原生/回落路径

## 最小示例

```wolfram
res = MathemeToGraphics["= Hello $x^2$"];
res[["Graphics", 1]]

pdf = MathemeCompile["E = mc^2", "TypstTemplate" -> "Equation"];
pdf["PDF"]

MathemeToGraphics[TypstForm[HoldForm[Integrate[Sin[x]/x, {x, 0, Infinity}]]]]
MathemeToGraphics[TeXForm["\\frac{1}{2}"]]
```

## 约定

- 所有公开函数在遇到错误时返回 ErrorTools `Failure` 对象，而不是 `Abort`。用 `FailureQ` 检查；参数形状不受支持时返回 `MathemeCallError`，而不是保持未求值。
- 失败对象携带 `Diagnostics`（结构化诊断）与 `FormattedCell`（Notebook 就绪的报告）。
- 非致命 warning 同时以 `MathemeDiagnostic::warning` 消息发出；hint 只保留在诊断数据里。`MathemeToGraphics` 可用 `"WarningHandler"` 改道。
- `MathemeToGraphics` 只返回一页；分页源码是 `MathemeCompileError`，分页请用 `MathemeCompile`。
- 共享库在第一次调用时惰性加载；重新构建 DLL 前先调用 `MathemeClose[]`。
