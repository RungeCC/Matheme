---
title: "Internal Documentation Overview"
date: "2026-11-29"
status: "current"
lang: en
---

# Internal Documentation Overview

This document describes the implementation structure for maintainers. For public behavior, refer to the [usage documentation](../usages/index.md) and the source rustdoc.

## 1. Layering

```
┌────────────────────────────────────────────────────────────────────────┐
│ Wolfram user code                                                      │
│   MathemeCompile / TypstForm / SetMatheme / …                           │
├────────────────────────────────────────────────────────────────────────┤
│ Kernel/ — WL package                                                   │
│   init.wl (loader)    Errors.wl (templates/warnings)  Core.wl (bridge)   │
│   Compile.wl (compile + graphics)  TypstForm.wl  Completions.wl          │
├────────────────────────────────────────────────────────────────────────┤
│ WSTP LibraryFunction — a single LinkObject function matheme_call        │
├────────────────────────────────────────────────────────────────────────┤
│ crates/matheme — action table, argument decoding, unified result envelope │
├───────────────────────┬───────────────────┬───────────────────┬────────┤
│ matheme-world         │ matheme-box       │ matheme-graphics  │ matheme-wl │
│ Typst world           │ Box → Typst       │ Frame → Graphics  │ Expr subset │
│ fonts/packages/caches │ native renderer   │ geometry/glyphs/LRU │ decoder │
├───────────────────────┴───────────────────┴───────────────────┴────────┤
│ matheme-wstp — WSTP link wrappers, kernel sessions, install detection    │
└────────────────────────────────────────────────────────────────────────┘
```

`matheme-wl` deliberately does not depend on Typst World or the WSTP transport; it only provides zero-copy wrappers over raw expressions. `matheme-world` knows nothing about the Wolfram Language; host font paths are injected by the bridge layer through `settings::set_host_font_paths`. This boundary allows both ends to be tested independently.

## 2. Crate Responsibilities

| crate | Responsibility |
| --- | --- |
| `matheme` | The only cdylib. Exports `matheme_call`; `wl_actions!` declares action names, argument structs, and handlers, while `wl_args!` declares decoders. |
| `matheme-world` | Process-wide settings and caches, font scanning, package loading, Typst world construction, compilation/export/evaluation, queries, and diagnostics. |
| `matheme-wl` | Wolfram `Expr` subset, `Normal`, `Entry`/`Rule`, `Symbol`, template values, and combinator decoders. |
| `matheme-box` | Static parallel renderer from Wolfram Box to Typst; unsupported options/boxes report `Unsupported` and are handed off to the WL reference renderer. |
| `matheme-graphics` | Typst `PagedDocument` → host-independent vector IR, then encoded as ``System`Graphics``; includes winding, stroke bounding boxes, and a glyph cache. |
| `matheme-wstp` | WSTP link wrappers, persistent `KernelSession`, protocol symbols, and Wolfram installation detection. Shared by `matheme` and `matheme-cli`. |
| `matheme-cli` | Standalone command-line front end that communicates with the Wolfram kernel via WSTP, for development and debugging. |

## 3. A Compile Call

1. On the Wolfram side, `Kernel/Compile.wl` collects options, checks option names, types, and format conflicts, and applies `TypstTemplate` when necessary;
2. `Kernel/Core.wl` assembles the arguments into an `<|"Action" -> "compile", "Arguments" -> …|>` envelope, lazily loads the shared library, and calls it;
3. `matheme::call::serve` parses the envelope, injects host font paths, and executes the action; per-call `"AllowDownloads"` permission is handled by `matheme-world`'s compile entry point;
4. `matheme-world` constructs or reuses a world, runs Typst compilation, export, and `Evaluate`, and collects diagnostics;
5. `matheme-graphics` generates a vector expression directly from the `Frame` tree for the `"Graphics"` format;
6. The result is written back as a unified Association; `Kernel/Core.wl` emits warning messages and maps failures to ErrorTools `Failure` built from `Kernel/Errors.wl` templates.

See [WL layer](wl-layer.md) and [WSTP bridge protocol](bridge.md) for details.

## 4. Invariants and Boundaries

- **Single entry point**: The Rust side exports only one LinkObject function; all actions go through the same envelope/result pipeline.
- **Single source of truth**: Action names, argument structures, and host font requirements are declared in `wl_actions!`; `$displayNames` in `Kernel/Core.wl` must have a corresponding key. Argument patterns are exported via the schema generator to `Kernel/ArgumentTypes.wl`.
- **Static box table consistency**. `matheme-box` embeds `tables.json`. The build script regenerates it when the hashes differ and Wolfram generation is available. The build fails if the recorded hash still differs from the sources.
- **Native/fallback division of labor**: Options or boxes that `matheme-box` cannot execute must explicitly report `Unsupported` rather than being silently ignored; the WL reference renderer guarantees semantic equivalence.
- **Cache invalidation**: Changing font settings advances the generation, automatically invalidating `matheme-graphics`'s derived caches.
