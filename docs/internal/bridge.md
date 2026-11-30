---
title: "WSTP Bridge Protocol"
date: "2026-11-29"
status: "current"
lang: en
---

# WSTP Bridge Protocol

## 1. Single Entry Point

The shared library exports only one LinkObject function, `matheme_call`. The WL side loads it via `LibraryFunctionLoad[…, "matheme_call", LinkObject, LinkObject]`, and all calls use the same envelope:

```wolfram
<|"Action" -> "compile", "Arguments" -> <|"Source" -> "…", …|>|>
```

`matheme::call::serve` reads the envelope, parses it into `crate::Action`, injects host font paths, executes the handler, and writes back a unified result Association. The per-call `"AllowDownloads"` switch is not handled in `serve`; permission is granted in `matheme-world`'s compile entry point (`compile_document`).

## 2. Action Table

Action names, argument structs, and handlers are declared centrally in `wl_actions!` in `crates/matheme/src/lib.rs` — this is the single source of truth for action names. Actions marked with `[no_host_fonts]` do not have host font paths injected.

| Action | WL function | Arguments |
| --- | --- | --- |
| `compile` | `MathemeCompile` / `MathemeToGraphics` | `compile::CompileArgs` |
| `boxesToTypst` | `BoxesToTypst` | `boxes::BoxesArgs` |
| `version` | `MathemeVersion` | None |
| `settings` | `SetMatheme[]` | None |
| `setSettings` | `SetMatheme[rules…]` | `settings::SettingsPatchArgs` |
| `resetSettings` | `ResetMatheme[]` | None |
| `warmup` | `MathemeWarmup` | `cache::WarmupArgs` |
| `reloadFonts` | `MathemeReloadFonts` | None |
| `reloadPackages` | `MathemeReloadPackages` | None |
| `queryFonts` | `MathemeQueryFonts` | `query::FontQueryArgs` |
| `queryPackages` | `MathemeQueryPackages` | `query::PackageQueryArgs` |
| `clearCache` | `ClearMathemeCache` | `cache::ClearCacheArgs` |
| `close` | `MathemeClose` | None |

When adding a new action, you must also update `$displayNames` in `Kernel/Core.wl`; otherwise error messages fall back to the raw action name. Argument decoders are declared with `wl_args!`, and argument patterns are exported by `matheme-option-schema` to `Kernel/ArgumentTypes.wl`.

`MathemeToGraphics` sets the private `"SvgForGraphics"` argument on `"SVG"` requests. The Rust bridge then removes the `pt` suffix from the root `width` and `height` for import. Direct SVG exports keep their physical dimensions.

## 3. Results and Failures

A successful result is an Association without the internal `"Status"` / `"DiagnosticReport"` fields; failures are conveyed through `"Status" != "Success"` and `"ErrorKind"`.

Mapping of `"ErrorKind"` to WL failure tags:

| `ErrorKind` | WL tag | Meaning |
| --- | --- | --- |
| `Call` | `MathemeCallError` | Invalid user arguments, options, or combination |
| `Compile` | `MathemeCompileError` | Typst compilation, layout, export, or evaluation failure |
| `Library` | `MathemeLibraryError` | LibraryLink / WSTP transport or envelope protocol mismatch |
| `Internal` | `MathemeInternalError` | A caught Rust panic or an unrecoverable internal invariant violation |

`serve` catches panics with `catch_unwind` and maps them to `Internal`, avoiding throwing a Rust panic directly into Wolfram. On the WL side, `Kernel/Core.wl` wraps these fields into an ErrorTools `Failure` built from a `Kernel/Errors.wl` template, attaching `Diagnostics` and `FormattedCell`.

## 4. Diagnostics

Diagnostics are ancillary data on a channel independent of failures. Each item contains `"Severity"`, `"Source"`, `"Message"`, `"Location"`, `"Hints"`, and `"Trace"`.

- `"Error"` is returned with the failure object;
- `"Warning"` is kept in `Diagnostics` and also emitted by the WL side as a `MathemeDiagnostic::warning` message;
- `"Hint"` is kept only in `Diagnostics` / `FormattedCell` and produces no message.

`DiagnosticReport` is multi-line text for display in a Notebook. `matheme-world::diagnostics` renders snippet borders with codespan's ASCII character set, preserving Unicode in source text and messages. `Kernel/Core.wl` wraps the report in `Cell[…, "Code"]`.

## 5. Shared State

- **Host font paths**: Font directories shipped with the Wolfram installation are injected into `matheme-world` by the bridge layer and are not part of user settings.
- **Download switch**: When `"AllowDownloads"` is enabled per call, `enter_call_downloads` grants permission for the duration of the call; the user-level `"Downloads"` setting is a process-wide default.
- **Library lifecycle**. `MathemeClose[]` calls the `close` action to clear caches and unloads the library with `LibraryFunctionUnload`. The next call that needs the library loads it again. Each eligible native TypstForm conversion attempts the bridge call even if a previous attempt failed.

## 6. Common WSTP Layer

`crates/matheme-wstp` provides the `WstpLink` wrapper, `KernelSession` (a persistent kernel session), protocol symbols, and Wolfram installation detection. It is shared by `matheme` and `matheme-cli`, keeping `matheme-wl` free of WSTP / native library dependencies.
