---
title: "WL Package Layer"
date: "2026-11-29"
status: "current"
lang: en
---

# WL Package Layer

All Wolfram-side code lives in `Kernel/` and uses the Wolfram Structured Package Format (SPF). ``Kernel/init.wl`` is the loader: it calls `PackageInitialize`, which scans every source file and sets up scopes. Each source file declares its own `PackageExported`, `PackageScoped`, and `PackageImport` symbols at the top. Public symbols live in ``Runge`Matheme```; only the helpers genuinely shared across files (67 of them) live in ``Runge`Matheme`PackageScope```; every other helper is private to the file that uses it. There is no central declaration file. ``Kernel/Finalize.wl`` sets argument patterns and seals public symbols after every source has loaded.

## 1. File Responsibilities

| File | Contents |
| --- | --- |
| `init.wl` | SPF loader named by `PacletInfo.m`. Cleans up on reload, calls `PackageInitialize` with `IgnoreFiles` and `LoadLastFiles`, then registers FrontEnd completions. Each source file declares its own scope. |
| `Finalize.wl` | SPF finalizer: sets `SyntaxInformation` and protects public symbols. Loaded last. |
| `Matheme.wl` | Public `::usage` messages and settings, query, and cache functions. |
| `Errors.wl` | Failure tags, FailureTemplate-style constructors, `Raise`/`Handle` helpers, and the single warning channel (`MathemeDiagnostic::warning`). Declares ``Wolfram`ErrorTools`` via `PackageImport`; `Core.wl`, `Compile.wl`, and `Matheme.wl` import it too because `PackageImport` is file-local. |
| `Core.wl` | WSTP bridge, library lifecycle, option validation, backend Failure mapping, diagnostic cell formatting, `MathemeClose`. |
| `Compile.wl` | Typst templates for both entry points, compile options and validation, `MathemeCompile`, and the `MathemeToGraphics` half: its own template registry, page setup from the notebook palette and text settings, `String` / `TypstForm` / `TeXForm` dispatch, the single-page contract, `Magnification`, and vector result assembly. |
| `ArgumentTypes.wl` | Generated file: argument patterns for each action, exported by the Rust schema generator. |
| `CompletionData.wl` | WL-specific positional argument completion data (the only WL-only exception). |
| `Completions.wl` | Reads `AutoCompletionData/specialArgFunctions.tr` from the assembled paclet and re-registers the same rules via ``FEPrivate`AddSpecialArgCompletion`` so that they take effect immediately in an already running FrontEnd; does not copy any completion data. |
| `TypstForm.wl` | Public expression and box conversion functions, the WL reference renderer, and the native fast path. |
| `TypstForm/*.wl` | Reference rendering data such as character tables, box tables, configuration, and templates (the box table is also used to generate the Rust snapshot). |

On reload the loader calls `MathemeClose` to close links, then unprotects and clears public and package-scoped symbols before `PackageInitialize` redefines them; file-local private symbols are overwritten as their files are read again. `Finalize.wl` sets public functions to `Protected` and `ReadProtected`; the four failure tag symbols and `MathemeDiagnostic` are only set to `Protected`.

## 2. Call Pipeline

The path of `MathemeCompile`:

1. `compileOptions` in `Compile.wl` validates option names with `checkOptionRules` and resolves values with `OptionValue`, including defaults set through `SetOptions`.
2. Normalizes `BasePath` (`Automatic` → `Directory[]`), `CreationTimestamp` (`DateObject` → Unix timestamp + offset), and `Features` (string → list);
3. `checkArgumentTypes["compile", …]` checks each argument against the patterns in `ArgumentTypes.wl`;
4. `validateOutputOptions` checks format-level conflicts: HTML does not support pagination, PDF pagination requires `"PDFTags" -> False`, and PDF-specific options must not be used with other formats;
5. `compileSource` converts `TypstForm[...]` to a string; `applyTemplate` applies the template (which must be a string after full expansion);
6. `callUnchecked` calls the shared library and returns an Association or raises an ErrorTools `Failure`.

`MathemeToGraphics` shares option resolution, backend validation, and the bridge call. It has its own option defaults, template registry, and page setup built from `"Background"`, `"Foreground"`, `"FontSize"`, and `"FontFamily"`. It requires exactly one page and returns `MathemeCompileError` with any available diagnostic data when the page count differs. On success, it applies `"Magnification"` by scaling `ImageSize` and returns `"Graphics"` along with any `"Diagnostics"`, `"FormattedCell"`, and `"Evaluated"` fields.

Both public symbols have a final `___` downvalue that returns a `MathemeCallError` when the argument shape is invalid, so calls never stay unevaluated. `graphicsPages` prefers native vector frames from Rust and otherwise imports `"SVG"` or `"PDF"` results. The Rust bridge adapts SVG viewport dimensions only for Wolfram import. WL normalizes `PlotRange` and `ImageSize` on imported pages.

## 3. Error Handling (`Errors.wl`)

The WL layer follows the ErrorTools model also used by Morphe's `Error.wl`: private code raises `Failure` objects and the public entry points catch them with `Handle[_Failure]`. All failures are created from `makeFailureTemplate`, which centralizes the tag, message parameters, and metadata. `releaseFailure` builds a value and `raiseFailure` throws it. A library failure passes its message template and parameters directly to `CreateFailure` through this layer. ErrorTools V1 lacks a `FailureTemplate` API, so Matheme implements its template layer using `CreateFailure`, `Raise`, and `Handle`.

Three outcome channels are kept distinct: invalid input becomes a `Failure`; backend warnings go through `emitWarnings`, whose sink is chosen per call (`Automatic` → `MathemeDiagnostic::warning` messages, `"Print"` → Code cells, `"Notebook"` → a warnings notebook, `"Failure"` → a `MathemeCompileError` raised by `callUnchecked` after a successful call, `None` → silence, or a function applied to the warning Associations); hints stay in `Diagnostics` / `FormattedCell`. `MathemeCompile` always uses the default sink; `MathemeToGraphics` exposes it as `"WarningHandler"`. `Quiet` is reserved for expected environment absences (a missing DLL, an unload during cleanup, a FrontEnd API that may not exist), and suppresses only the named message where the message name is known.

## 4. Bridge Details (`Core.wl`)

- **Failure tags**: `MathemeLibraryError`, `MathemeCallError`, `MathemeCompileError`, and `MathemeInternalError` are registered in `Errors.wl` via `CreateErrorType`; failure templates in `Errors.wl` build every Failure, and public functions catch them with `Handle[_Failure]` and return normally.
- **Library loading**. `FindLibrary["matheme"]` is tried first, then `LibraryResources/$SystemID/` next to `Kernel/`, then `output/Matheme/LibraryResources/$SystemID/` relative to the source tree. `loadFunctions[]` lazily calls `LibraryFunctionLoad[$library, "matheme_call", LinkObject, LinkObject]`. Each eligible native TypstForm conversion tries the bridge again after an earlier failure.
- **Unified calls**: `callUnchecked[name, args, sink, operation]` sends the envelope; if the result is not an Association, it unloads the library, clears `$call`, and throws `MathemeLibraryError`. It then dispatches warnings to `sink` (default `Automatic` = messages) and maps results with `Status != "Success"` to the corresponding failure tags according to `ErrorKind`, attaching `Diagnostics` and `FormattedCell`. `operation` names the calling public function, so a shared action such as `compile` reports `MathemeToGraphics` when that entry point owns the call.
- `diagnosticCell` gives warnings and reports the same `Cell[…, "Code"]` layout. `matheme-world::diagnostics` converts snippet borders to ASCII before sending the report.

See [WSTP bridge protocol](bridge.md) for details.

## 5. The Two Paths of TypstForm

`TypstForm` / `MathemeToTypst` / `BoxesToTypst` first convert expressions to boxes via `MakeBoxes`, then take one of two paths:

- **Native path**: When the configuration patch can be fully executed by `matheme-box`, render directly via the `boxesToTypst` action; this is fast;
- **WL reference path**: Any natively unsupported option or box triggers `Unsupported` and falls back to `Kernel/TypstForm/Boxes.wl`; semantics are identical but slower.

`NativeDiagnostics -> True` exposes fallback reasons as diagnostic messages. For the full option table and the native/fallback comparison, see the [TypstForm parameter guide](../usages/typstform.md).

## 6. Completions

`scripts/generate-completions.wl` loads the source package through `Kernel/init.wl`, enumerates public symbols, and reads options from `Options[f]` or `$argumentTypes`. It writes `AutoCompletionData/specialArgFunctions.tr` directly into the assembled paclet. Wolfram-specific positional completions come from `Kernel/CompletionData.wl`. Kernel-free CI checks the pregenerated table's manifest against the source files listed in [Development Notes](../development.md#generated-files).

The FrontEnd looks up string completions by argument position. For functions that take option rules, the generated entry skips the positional arguments and repeats the option-name candidates across as many positions as there are supported options. For example, typing `"F"` after `MathemeCompile["1", "TypstTemplate" -> x,` offers `"Format"`.
