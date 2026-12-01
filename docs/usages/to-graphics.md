---
title: "Graphics Output"
date: "2026-12-01"
status: "current"
lang: en
---

# Graphics Output

`MathemeToGraphics` is a specialized entry point rather than `MathemeCompile` with another `"Format"` value. It always returns exactly one vector `Graphics` page, and it owns its option set, its template registry, and its diagnostic policy.

## 1. Single-page contract

Every graphics template starts with an auto-sized page:

```typst
#set page(width: auto, height: auto, margin: 0pt, fill: …)
```

so the page hugs its content and one call is one page. If the source still produces more pages — an explicit `#pagebreak()`, a block taller than the page — the result is rejected with `MathemeCompileError`; use [`MathemeCompile`](compile.md) for paged documents. `"Pages"` is not a `MathemeToGraphics` option.

A clean result contains nothing but the page, so the common case needs no key juggling:

```wolfram
res = MathemeToGraphics[TypstForm[x^2 + y^2]]
res[["Graphics", 1]]
```

`"Diagnostics"`, `"FormattedCell"`, and `"Evaluated"` appear only when they carry something: warnings or hints, or an explicit `"Evaluate"` request. `"Pages"` and `"TotalPages"` are never returned.

## 2. Options

| Option | Default | Meaning |
| --- | --- | --- |
| `"TypstTemplate"` | `Automatic` | Graphics template: `Automatic` (from the source head), a preset name, `None`, a `StringTemplate` / `TemplateObject`, or a function. |
| `"Format"` | `"Graphics"` | `"Graphics"` builds the page from Typst's `Frame` tree; `"SVG"` and `"PDF"` import instead, as a fallback for documents the native extractor cannot handle. `"HTML"` and other values are rejected. |
| `"Background"` | `Automatic` | Page fill. `Automatic` reads the evaluation notebook's `Background`; `None` keeps the page transparent; otherwise a color, `Opacity[a, color]`, a hex String such as `"#1e1e1e"`, or a Typst paint expression such as `"rgb(250, 250, 245)"`. |
| `"Foreground"` | `Automatic` | Default text and math fill. `Automatic` reads the notebook's `FontColor`. `None` leaves Typst's default. Accepts the same paint values as `"Background"`. |
| `"FontSize"` | `Automatic` | Text size in printer's points, converted to Typst `pt`. `Automatic` leaves Typst's default. |
| `"FontFamily"` | `Automatic` | Font name or list of names passed to Typst verbatim. `Automatic` leaves Typst's default. |
| `"Magnification"` | `1` | Positive scale factor applied to the resulting `Graphics`. |
| `"WarningHandler"` | `Automatic` | How warnings surface; see [§5](#5-warnings-and-errors). |
| `"Inputs"` | `<\|\|>` | Injected as Typst `sys.inputs`. |
| `"BasePath"` | `Directory[]` | Root for relative `#include` / `#image` paths. |
| `"AllowDownloads"` | `False` | Whether missing Universe packages may be downloaded for this call. The MiTeX templates need `@preview/mitex:0.2.7`. |
| `"CreationTimestamp"` | `Automatic` | Fixed time for reproducible output; also the default offset for `datetime.today()`. |
| `"Features"` | `{}` | Experimental Typst features. |
| `"Evaluate"` | `None` | Typst code evaluated in the main module scope; the result appears under `"Evaluated"`. |

Options from `MathemeCompile` that describe a paged or non-vector export — `"Pages"`, `"PDFStandard"`, `"PDFTags"` — are not accepted; they are reported as unknown options.

## 3. Templates

| Name | Source language | Wrapper |
| --- | --- | --- |
| `"Math"` (alias `"Equation"`) | Typst math | `$ … $` |
| `"InlineMath"` (alias `"InlineEquation"`) | Typst math | `$…$` |
| `"Content"` (alias `"Text"`) | Typst markup | used as-is |
| `"TeXMath"` (alias `"MiTeXEquation"`) | TeX math | `#mitex("…")` |
| `"TeXInlineMath"` (alias `"MiTeXInlineEquation"`) | TeX math | `#mi("…")` |
| `"TeXContent"` (alias `"MiTeXText"`) | TeX text | `#mitext("…")` |

`Automatic` chooses by source head. A bare String is Typst markup, so it gets `"Content"`; `TypstForm[…]` is Typst math, so it gets `"Math"`; `TeXForm[…]` is TeX, so it gets `"TeXMath"`. The `MathemeCompile` preset names remain as aliases, so `"TypstTemplate" -> "Equation"` keeps working.

```wolfram
MathemeToGraphics["x^2 + y^2"]
MathemeToGraphics["x^2 + y^2", "TypstTemplate" -> "Math"]
MathemeToGraphics[TypstForm[x^2 + y^2]]
MathemeToGraphics[TeXForm["\\frac{1}{2}"]]
MathemeToGraphics[TeXForm[1/2 + x]]
```

Notes:

- The page setup is prepended to every template, including a user-supplied `StringTemplate`, `TemplateObject`, or function, so the single-page promise holds. Pass `"TypstTemplate" -> None` to write the whole document yourself.
- A preset that reads the wrong language is a `MathemeCallError`: a TeX preset cannot wrap `TypstForm[…]`, and a Typst preset cannot wrap `TeXForm[…]`. A String is accepted by every preset because only the caller knows whether it holds Typst or TeX.
- The MiTeX presets download `@preview/mitex:0.2.7` on first use; allow downloads once (`"AllowDownloads" -> True`, or `"Downloads" -> True` in [settings](settings-and-caches.md)) and the package stays cached.

## 4. Colors, text, and magnification

`"Background"` and `"Foreground"` default to the evaluation notebook, so dark-theme notes get light ink without extra options. WL reads `Background` and `FontColor` through `CurrentValue`, then `AbsoluteOptions` for values inherited from the stylesheet, then `Options`; without a FrontEnd the probes fail quietly and the page stays transparent with Typst's default ink. `None` disables a channel explicitly, which is what exports want:

```wolfram
MathemeToGraphics[TypstForm[x^2], "Background" -> None]
MathemeToGraphics[TypstForm[x^2], "Foreground" -> RGBColor[0.1, 0.2, 0.8]]
MathemeToGraphics[TypstForm[x^2], "Background" -> "#f5f5f0"]
MathemeToGraphics[TypstForm[x^2], "Background" -> "rgb(250, 250, 245)"]
```

`"Foreground"`, `"FontSize"`, and `"FontFamily"` are translated into a Typst `#set text(…)` rule for markup and math. Use font family names available to Typst.

```wolfram
MathemeToGraphics[TypstForm[x^2], "FontSize" -> 20, "Foreground" -> Blue]
```

`"Magnification"` is applied on the Wolfram side by scaling `ImageSize`. Native pages are resolution independent: `Thickness` is stored as a fraction of the plot width and glyphs are paths, so a larger viewport magnifies strokes, glyphs, and spacing together instead of thinning them against a bigger canvas. The same scaling is applied to `"SVG"` and `"PDF"` imports.

## 5. Warnings and errors

A fatal error always comes back as a Failure; `"WarningHandler"` only decides how warnings surface.

| Value | Behavior |
| --- | --- |
| `Automatic` / `"Message"` | Each warning becomes a `MathemeDiagnostic::warning` message. |
| `"Print"` | Each warning is printed as a bordered Code cell, yellow for warnings. |
| `"Notebook"` | Warnings are collected into a "Matheme warnings" notebook. Without a FrontEnd this falls back to `"Print"`. |
| `"Failure"` | A successful call with warnings returns a `MathemeCompileError` that carries the same `"Diagnostics"`. |
| `None` / `"Quiet"` | Nothing is emitted. `"Diagnostics"` and `"FormattedCell"` stay in the result. |
| a function or a defined symbol | Applied to the list of warning Associations; each has `"Severity"`, `"Source"`, `"Message"`, `"Location"`, `"Hints"`, and `"Trace"`. |

```wolfram
MathemeToGraphics[src, "WarningHandler" -> None]
MathemeToGraphics[src, "WarningHandler" -> "Failure"]
MathemeToGraphics[src, "WarningHandler" -> (Print /@ # &)]
```

This mirrors the `"TypstErrorHandler"` idea from [Morphe](https://github.com/RungeCC/Morphe), with the Rete/`Failure` channel already built in: hints never become messages, and errors never need a handler because they are always Failures.

## 6. Migrating from `"Format" -> "Graphics"`

- `"Format" -> "Graphics"` still selects native frames; `"SVG"` and `"PDF"` still import. Only `"HTML"` and other formats are gone.
- A paged source returns `MathemeCompileError`. Use `MathemeCompile` with `"Pages"`, `"PDFStandard"`, or `"PDFTags"` for paged or PDF-specific exports.
- `"TypstTemplate"` presets are still accepted, but as aliases of the graphics set.
- String input is now templated as `"Content"` (auto-sized page) instead of being passed through unwrapped. Pass `"TypstTemplate" -> None` for the old document-in-a-page behavior.
