---
title: "Compilation and Results"
date: "2026-11-29"
status: "current"
lang: en
---

# Compilation and Results

`MathemeCompile` returns whatever `"Format"` asks for. `MathemeToGraphics` is a separate specialization — exactly one vector `Graphics` page, its own template set, and its own diagnostic policy — documented in [Graphics Output](to-graphics.md).

```wolfram
res = MathemeCompile[source, opts];
res["PDF"]        (* ByteArray when "Format" -> "PDF" *)
res["SVG"]        (* one string per page when "Format" -> "SVG" *)
res["HTML"]       (* a string when "Format" -> "HTML" *)
res["Graphics"]   (* a list of Graphics, one per page, when "Format" -> "Graphics" *)
```

## 1. Options

| Option | Default | Meaning |
| --- | --- | --- |
| `"Inputs"` | `<\|\|>` | Injected as Typst `sys.inputs`. Supports strings, signed 64-bit integers, machine reals, booleans, lists, Association, `ByteArray`. |
| `"BasePath"` | `Directory[]` | The root directory for relative `#include` / `#image` paths. |
| `"AllowDownloads"` | `False` | Whether downloads of missing Universe packages are allowed for this call. |
| `"TypstTemplate"` | `Automatic` | `"Equation"` for `TypstForm` input; string input is used as-is. `None` disables templating; you may also pass a built-in name, a `StringTemplate` / `TemplateObject`, or a function. |
| `"Format"` | `"PDF"` | `"PDF"`, `"SVG"` (one string per page), `"HTML"`, `"Graphics"` (alias `"Vector"`). |
| `"Pages"` | `All` | Paged formats accept an integer, a list, a `Span`, or a filter of the form `"1,3-5"`. PDF pagination requires `"PDFTags" -> False` and at least one selected page. HTML does not support pagination. |
| `"PDFStandard"` | `Automatic` | PDF version, archival standard, accessibility standard, or a compatible combination list. Applies only to PDF. |
| `"PDFTags"` | `True` | Output a tagged PDF accessibility structure. Applies only to PDF. |
| `"CreationTimestamp"` | `Automatic` | `None`, a `DateObject`, or a Unix timestamp. When it carries a fixed time zone offset, it also serves as the default offset for Typst's `datetime.today()`. |
| `"Features"` | `{}` | Experimental Typst features: `"html"`, `"bundle"`, `"a11y-extras"`. |
| `"Evaluate"` | `None` | Typst code evaluated in the main module scope; it uses project-relative paths and library styling, and can query the entire document. The result appears under `"Evaluated"`. |

`"AllowDownloads"` is off by default: you can pass `"AllowDownloads" -> True` for an individual call, or set `"Downloads" -> True` in [settings](settings-and-caches.md). The MiTeX template needs to download `@preview/mitex:0.2.7`; downloads must be allowed before it is cached.

### Validation levels

The Wolfram side checks option names, expression types, Serde enum values, and format-level conflicts before loading the shared library; the Rust side validates value ranges and exporter constraints. Rational and arbitrary-precision reals are converted to machine precision with a warning; integers outside Typst's range become `none` with a warning.

## 2. Results

On success, a plain Association is returned. Paged formats include `"Pages"` (the number of pages exported) and `"TotalPages"` (the total number of pages compiled). When diagnostics are present, `"Diagnostics"` and `"FormattedCell"` are also included.

```wolfram
pdf = MathemeCompile["= Hello $x^2$"];
pdf["PDF"]       (* ByteArray *)
pdf["Pages"]     (* exported page count *)
pdf["TotalPages"]
```

`"Format" -> "Graphics"` in `MathemeCompile` builds vector `Graphics` directly from the Typst `Frame` tree, one per page; `"Pages"` filters which pages are exported. `MathemeToGraphics` wraps the same native path in its single-page contract, and keeps `"SVG"` / `"PDF"` as an import fallback; see [Graphics Output](to-graphics.md). SVG returned by `MathemeCompile` and the CLI keeps Typst's physical page dimensions in `pt`. For SVG import into `Graphics`, the Rust bridge adapts the viewport dimensions to Wolfram's importer, and WL adjusts `PlotRange` and `ImageSize` so the page box does not clip glyph descenders or italic overhang.

## 3. Templates

Built-in `MathemeCompile` `"TypstTemplate"` presets (the graphics entry point has its own template set and accepts these names as aliases):

| Name | Purpose |
| --- | --- |
| `"Equation"` | Display math (`$$…$$`) |
| `"InlineEquation"` | Inline math (`$…$`) |
| `"Text"` | Text used as-is |
| `"MiTeXEquation"` / `"MiTeXInlineEquation"` / `"MiTeXText"` | Converted via `@preview/mitex:0.2.7` |

```wolfram
MathemeCompile["x^2 + y^2 = z^2", "TypstTemplate" -> "Equation"]
MathemeCompile["E = mc^2", "TypstTemplate" -> StringTemplate["$``$"]]
MathemeCompile["E = mc^2", "TypstTemplate" -> None]   (* no template wrapping *)
```

The template must be `None`, a string with a built-in name, `StringTemplate`, `TemplateObject`, or a function accepting a single string; otherwise `MathemeCallError` is returned. `TypstRaw` and type-specific custom `MakeTypst` hooks take effect during expression conversion; see the [TypstForm parameter guide](typstform.md).

## 4. Errors and diagnostics

On failure, an ErrorTools `Failure` object is returned without interrupting evaluation. All failures are built from templates in `Kernel/Errors.wl`; invalid argument shapes also have a catch-all downvalue, so a call never stays unevaluated:

```wolfram
res = MathemeCompile["#let x ="];
FailureQ[res]         (* True *)
res[[1]]              (* MathemeCompileError *)
res["Diagnostics"]    (* structured diagnostics *)
res["FormattedCell"]  (* a Notebook-ready Code Cell report *)
```

| Tag | Trigger |
| --- | --- |
| `MathemeCompileError` | Typst compilation, export, or evaluation failure |
| `MathemeCallError` | Invalid argument, option, option combination, or setting |
| `MathemeLibraryError` | The shared library cannot be loaded, or a WSTP transfer / envelope protocol failure |
| `MathemeInternalError` | Unexpected panic or invariant violation in the backend |

Each entry in `Diagnostics` has `"Severity"` (`"Error"` / `"Warning"` / `"Hint"`), `"Source"` (`"Typst"` / `"Graphics"` / `"Conversion"` / `"Package"` / `"Host"`), `"Message"`, `"Location"`, `"Hints"`, and `"Trace"`. Warnings are emitted as `MathemeDiagnostic::warning` messages; hints are kept silently in `Diagnostics` and `FormattedCell`. `MathemeToGraphics` lets the caller reroute or suppress warnings with `"WarningHandler"` (`"Message"`, `"Print"`, `"Notebook"`, `"Failure"`, `None`, or a function); see [Graphics Output](to-graphics.md#5-warnings-and-errors).
