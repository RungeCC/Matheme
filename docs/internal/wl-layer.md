---
title: "WL Package Layer"
date: "2026-11-29"
status: "current"
lang: en
---

# WL Package Layer

All Wolfram-side code lives in `Kernel/`. The public context is ``Runge`Matheme```, implementation details live in ``Runge`Matheme`Private```, and the `TypstForm` reference implementation lives in ``Runge`Matheme`Private`TypstForm```.

## 1. File Responsibilities

| File | Contents |
| --- | --- |
| `Matheme.wl` | Package entry point. Declares public symbols and `::usage`, defines compilation, template, settings/query/cache functions, and finally loads `TypstForm.wl` and `Completions.wl`. |
| `Core.wl` | WSTP bridge, library lifecycle, option validation, failure construction, diagnostic formatting, `MathemeClose`. |
| `ArgumentTypes.wl` | Generated file: argument patterns for each action, exported by the Rust schema generator. |
| `CompletionData.wl` | WL-specific positional argument completion data (the only WL-only exception). |
| `Completions.wl` | Reads `AutoCompletionData/specialArgFunctions.tr` from the assembled paclet and re-registers the same rules via ``FEPrivate`AddSpecialArgCompletion`` so that they take effect immediately in an already running FrontEnd; does not copy any completion data. |
| `TypstForm.wl` | WL reference renderer from expressions/boxes to Typst and a wrapper for the native fast path. |
| `TypstForm/*.wl` | Reference rendering data such as character tables, box tables, configuration, and templates (the box table is also used to generate the Rust snapshot). |

When the package is reloaded, `MathemeClose` is called first to close links, then public and private symbols are cleared and redefined to avoid leftover old definitions. Public functions are set to `Protected` and `ReadProtected`; the four failure tag symbols and `MathemeDiagnostic` are only set to `Protected`.

## 2. Call Pipeline

The path of `MathemeCompile` / `MathemeToGraphics`:

1. `compileChecked` validates option names with `checkOptionRules` and merges default values with `SetOptions` according to Wolfram precedence using `OptionValue`;
2. Normalizes `BasePath` (`Automatic` → `Directory[]`), `CreationTimestamp` (`DateObject` → Unix timestamp + offset), and `Features` (string → list);
3. `checkArgumentTypes["compile", …]` checks each argument against the patterns in `ArgumentTypes.wl`;
4. `validateOutputOptions` checks format-level conflicts: HTML does not support pagination, `MathemeToGraphics` rejects non-vector formats, PDF pagination requires `"PDFTags" -> False`, and PDF-specific options must not be used with other formats;
5. `compileSource` converts `TypstForm[...]` to a string; `applyTemplate` applies the template (which must be a string after full expansion);
6. `callUnchecked` calls the shared library and returns an Association or throws an ErrorTools `Failure`.

`MathemeToGraphics` additionally goes through `toGraphics`: it first takes the `"Graphics"` produced directly by Rust; otherwise it imports from `"SVG"` or `"PDF"` and uses `uncropGraphics` to normalize `PlotRange` / `ImagePadding` / `ImageSize` to avoid page-frame cropping.

## 3. Bridge Details (`Core.wl`)

- **Failure tags**: `MathemeLibraryError`, `MathemeCallError`, `MathemeCompileError`, and `MathemeInternalError` are registered once via `CreateErrorType`; private code throws them with `Raise`, and public functions catch them with `Handle[_Failure]` and return normally.
- **Library loading**: If `FindLibrary["matheme"]` fails, it falls back to the platform library name under `LibraryResources/$SystemID/` inside the paclet. `loadFunctions[]` lazily calls `LibraryFunctionLoad[$library, "matheme_call", LinkObject, LinkObject]` and resets the native TypstForm link failure latch on success.
- **Unified calls**: `callUnchecked[name, args]` sends the envelope; if the result is not an Association, it unloads the library, clears `$call`, and throws `MathemeLibraryError`. It then emits warning messages and maps results with `Status != "Success"` to the corresponding failure tags according to `ErrorKind`, attaching `Diagnostics` and `FormattedCell`.
- **Formatting**: `formatDiagnosticCell` wraps the diagnostic report in `Cell[…, "Code"]`; `normalizeDiagnosticBorders` replaces Unicode box-drawing characters with ASCII to avoid misalignment caused by narrow math glyphs in the FrontEnd.

See [WSTP bridge protocol](bridge.md) for details.

## 4. The Two Paths of TypstForm

`TypstForm` / `MathemeToTypst` / `BoxesToTypst` first convert expressions to boxes via `MakeBoxes`, then take one of two paths:

- **Native path**: When the configuration patch can be fully executed by `matheme-box`, render directly via the `boxesToTypst` action; this is fast;
- **WL reference path**: Any natively unsupported option or box triggers `Unsupported` and falls back to `Kernel/TypstForm/Boxes.wl`; semantics are identical but slower.

`NativeDiagnostics -> True` exposes fallback reasons as diagnostic messages. For the full option table and the native/fallback comparison, see the [TypstForm parameter guide](../usages/typstform.md).

## 5. Completions

`scripts/generate-completions.wl` loads `Kernel/Matheme.wl` directly from the source tree, enumerates public symbols, reads option names from `Options[f]` or `$argumentTypes`, generates `AutoCompletionData/specialArgFunctions.tr`, and writes it directly into the assembled paclet; it does not parse any Wolfram source to extract option names. WL-specific positional enumeration targets are written in `Kernel/CompletionData.wl`. When CI has no kernel, it uses the pregenerated tables and verifies source file hashes.
