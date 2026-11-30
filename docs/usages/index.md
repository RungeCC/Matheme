---
title: "Usage Overview"
date: "2026-11-29"
status: "current"
lang: en
---

# Usage Overview

The public functions available after ``Get["Runge`Matheme`"]`` are listed below. All option names are strings, follow Wolfram's `OptionValue` precedence, and `SetOptions` applies to the public functions.

| Function | Purpose |
| --- | --- |
| `MathemeCompile[source, opts]` | Compile Typst source to `"PDF"` (default), `"SVG"`, `"HTML"`, or `"Graphics"` |
| `MathemeToGraphics[source, opts]` | Compile and return vector `Graphics` pages; defaults to `"Format" -> "Graphics"` |
| `TypstForm[expr, opts]` | Format a Wolfram expression as printable Typst math |
| `MathemeToTypst[expr, opts]` | Convert an expression to a Typst math string |
| `BoxesToTypst[boxes, opts]` | Convert a Wolfram boxes expression to a Typst math string |
| `TypstRaw[str]` | Embed a literal Typst fragment during conversion |
| `MakeTypst[expr]` / `MakeTypst[expr, conv]` | UpValue hooks for type-specific conversion customization |
| `SetMatheme[]` / `SetMatheme[rules...]` / `ResetMatheme[]` | View, update, or reset process-wide settings |
| `MathemeQueryFonts[filters]` / `MathemeQueryPackages[filters]` | Query cached font/package metadata |
| `MathemeWarmup[opts]` / `MathemeReloadFonts[]` / `MathemeReloadPackages[]` / `ClearMathemeCache[targets]` | Warm up and manage caches |
| `MathemeVersion[]` / `MathemeClose[]` | Version information; release the loaded DLL |

`source` can be a Typst source string or `TypstForm[...]`. A `TypstForm` passed to `MathemeCompile` / `MathemeToGraphics` automatically gets the `"Equation"` template.

## Read by topic

- [Compilation and Results](compile.md) — compilation options, pagination, templates, results and errors, diagnostics
- [Settings and Caches](settings-and-caches.md) — setting keys, query filters, cache lifecycle
- [TypstForm parameter guide](typstform.md) — all options for expression → Typst and the native/fallback paths

## Minimal example

```wolfram
res = MathemeToGraphics["= Hello $x^2$"];
First[res["Graphics"]]

pdf = MathemeCompile["E = mc^2", "TypstTemplate" -> "Equation"];
pdf["PDF"]

MathemeToGraphics[TypstForm[HoldForm[Integrate[Sin[x]/x, {x, 0, Infinity}]]]]
```

## Conventions

- String inputs are passed to Typst as-is; `TypstForm` inputs are first converted to a Typst math fragment and then templated.
- All public functions return an ErrorTools `Failure` object on error instead of `Abort`. Check with `FailureQ`; unsupported argument shapes return a `MathemeCallError` rather than an unevaluated call.
- Failure objects carry `Diagnostics` (structured diagnostics) and `FormattedCell` (a Notebook-ready report).
- Non-fatal warnings are also emitted as `MathemeDiagnostic::warning` messages; hints remain only in the diagnostic data.
- The shared library is loaded lazily on first use; call `MathemeClose[]` before rebuilding the DLL.
