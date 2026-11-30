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
| `init.wl` | SPF loader. Declares context-to-file mapping for paclets, handles reload cleanup, calls `PackageInitialize`, then registers FrontEnd completions. |
| `Finalize.wl` | SPF finalizer: sets `SyntaxInformation` and protects public symbols. Loaded last. |
| `Matheme.wl` | Public `::usage` messages, settings/query/cache functions, and the argument-pattern conventions. |
| `Errors.wl` | Failure tags, FailureTemplate-style constructors, `Raise`/`Handle` helpers, and the single warning channel (`MathemeDiagnostic::warning`). Declares ``Wolfram`ErrorTools`` via `PackageImport`; `Core.wl`, `Compile.wl`, and `Matheme.wl` import it too because `PackageImport` is file-local. |
| `Core.wl` | WSTP bridge, library lifecycle, option validation, backend Failure mapping, diagnostic cell formatting, `MathemeClose`. |
| `Compile.wl` | Typst templates, compile options, validation, and the `MathemeCompile` / `MathemeToGraphics` entry points, including Failure fallthroughs and vector result handling. |
| `ArgumentTypes.wl` | Generated file: argument patterns for each action, exported by the Rust schema generator. |
| `CompletionData.wl` | WL-specific positional argument completion data (the only WL-only exception). |
| `Completions.wl` | Reads `AutoCompletionData/specialArgFunctions.tr` from the assembled paclet and re-registers the same rules via ``FEPrivate`AddSpecialArgCompletion`` so that they take effect immediately in an already running FrontEnd; does not copy any completion data. |
| `TypstForm.wl` | WL reference renderer from expressions/boxes to Typst and a wrapper for the native fast path. |
| `TypstForm/*.wl` | Reference rendering data such as character tables, box tables, configuration, and templates (the box table is also used to generate the Rust snapshot). |

On reload the loader calls `MathemeClose` to close links, then unprotects and clears public and package-scoped symbols before `PackageInitialize` redefines them; file-local private symbols are overwritten as their files are read again. `Finalize.wl` sets public functions to `Protected` and `ReadProtected`; the four failure tag symbols and `MathemeDiagnostic` are only set to `Protected`.

## 2. Call Pipeline

The path of `MathemeCompile` / `MathemeToGraphics`:

1. `compileChecked` in `Compile.wl` validates option names with `checkOptionRules` and merges default values with `SetOptions` according to Wolfram precedence using `OptionValue`;
2. Normalizes `BasePath` (`Automatic` → `Directory[]`), `CreationTimestamp` (`DateObject` → Unix timestamp + offset), and `Features` (string → list);
3. `checkArgumentTypes["compile", …]` checks each argument against the patterns in `ArgumentTypes.wl`;
4. `validateOutputOptions` checks format-level conflicts: HTML does not support pagination, `MathemeToGraphics` rejects non-vector formats, PDF pagination requires `"PDFTags" -> False`, and PDF-specific options must not be used with other formats;
5. `compileSource` converts `TypstForm[...]` to a string; `applyTemplate` applies the template (which must be a string after full expansion);
6. `callUnchecked` calls the shared library and returns an Association or raises an ErrorTools `Failure`.

Both public symbols have a final `___` downvalue that returns a `MathemeCallError` when the argument shape is invalid, so calls never stay unevaluated. `toGraphics` in `Compile.wl` prefers native vector frames from Rust and otherwise imports the `"SVG"` / `"PDF"` results; SVG units and backend bounds come from Rust, while imported pages get their `PlotRange` / `ImageSize` normalized in WL.

## 3. Error Handling (`Errors.wl`)

The WL layer follows the ErrorTools model also used by Morphe's `Error.wl`: private code raises `Failure` objects and the public entry points catch them with `Handle[_Failure]`. All failures are created from `makeFailureTemplate`, which centralizes the tag, message parameters, and metadata. `releaseFailure` builds a value, `raiseFailure` throws it, and `wrapRaisedWith` adds context. The installed ErrorTools V1 has no `FailureTemplate` API, so this thin layer is implemented locally on top of `CreateFailure` / `Raise` / `Handle`.

Three outcome channels are kept distinct: invalid input becomes a `Failure`; backend warnings become `MathemeDiagnostic::warning` messages through `issueWarning`; hints stay in `Diagnostics` / `FormattedCell`. `Quiet` is reserved for expected environment absences (a missing DLL, an unload during cleanup, a FrontEnd API that may not exist), and suppresses only the named message where the message name is known.

## 4. Bridge Details (`Core.wl`)

- **Failure tags**: `MathemeLibraryError`, `MathemeCallError`, `MathemeCompileError`, and `MathemeInternalError` are registered in `Errors.wl` via `CreateErrorType`; failure templates in `Errors.wl` build every Failure, and public functions catch them with `Handle[_Failure]` and return normally.
- **Library loading**: `FindLibrary["matheme"]` is tried first, then `LibraryResources/$SystemID/` next to `Kernel/` (installed paclet), then `output/Matheme/LibraryResources/$SystemID/` relative to the source tree. No `LibraryResources` directory is expected at the repository root. `loadFunctions[]` lazily calls `LibraryFunctionLoad[$library, "matheme_call", LinkObject, LinkObject]` and resets the native TypstForm link failure latch on success.
- **Unified calls**: `callUnchecked[name, args]` sends the envelope; if the result is not an Association, it unloads the library, clears `$call`, and throws `MathemeLibraryError`. It then emits warning messages and maps results with `Status != "Success"` to the corresponding failure tags according to `ErrorKind`, attaching `Diagnostics` and `FormattedCell`.
- **Formatting**: `formatDiagnosticCell` wraps the report in `Cell[…, "Code"]`. `matheme-world::diagnostics` converts snippet borders to ASCII before sending the report, so the WL layer no longer normalizes text.

See [WSTP bridge protocol](bridge.md) for details.

## 5. The Two Paths of TypstForm

`TypstForm` / `MathemeToTypst` / `BoxesToTypst` first convert expressions to boxes via `MakeBoxes`, then take one of two paths:

- **Native path**: When the configuration patch can be fully executed by `matheme-box`, render directly via the `boxesToTypst` action; this is fast;
- **WL reference path**: Any natively unsupported option or box triggers `Unsupported` and falls back to `Kernel/TypstForm/Boxes.wl`; semantics are identical but slower.

`NativeDiagnostics -> True` exposes fallback reasons as diagnostic messages. For the full option table and the native/fallback comparison, see the [TypstForm parameter guide](../usages/typstform.md).

## 6. Completions

`scripts/generate-completions.wl` loads `Kernel/Matheme.wl` directly from the source tree, enumerates public symbols, reads option names from `Options[f]` or `$argumentTypes`, generates `AutoCompletionData/specialArgFunctions.tr`, and writes it directly into the assembled paclet; it does not parse any Wolfram source to extract option names. WL-specific positional enumeration targets are written in `Kernel/CompletionData.wl`. When CI has no kernel, it uses the pregenerated tables and verifies source file hashes.
