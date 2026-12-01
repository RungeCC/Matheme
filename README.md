# Matheme

Matheme brings [Typst](https://typst.app/) typesetting into the Wolfram Language. Typst source is compiled in-process by a Rust library loaded over WSTP and returned as native Wolfram vector `Graphics` — or as PDF, SVG, and HTML — with no external process and no PDF import round-trip.

```
Wolfram ── source + options ──▶ Rust / WSTP ──▶ Typst ──▶ Graphics | PDF | SVG | HTML
```

## Requirements

- Wolfram 15.0 or later on Windows x86-64, Linux x86-64/ARM64, or macOS x86-64/ARM64. Runtime-tested on Windows and Arch Linux with Wolfram 15.0. CI builds paclets for Windows x86-64, Linux x86-64, and both macOS architectures.
- The `Wolfram/ErrorTools` paclet (shipped with Wolfram 15)
- A built paclet: `nu scripts/build.nu` (Rust toolchain, Nushell, and the WSTP DeveloperKit; on Linux also `openssl` and `util-linux-libs`/`libuuid`). Pass `-j <N>` to limit Cargo parallelism. For a kernel-free build that verifies checked-in generated assets, use `nu scripts/build.nu --no-wolfram` with `WSTP_SDK_DIR` set.

## Install and load

```wolfram
PacletInstall["/absolute/path/to/matheme/output/Runge__Matheme-0.1.0.paclet"];
Get["Runge`Matheme`"];
```

During development, load the assembled directory directly instead:

```wolfram
PacletDirectoryLoad["/absolute/path/to/matheme/output/Matheme"];
Get["Runge`Matheme`"];
```

## Quick start

```wolfram
res = MathemeToGraphics["= Hello $x^2$"];
res[["Graphics", 1]]       (* exactly one native vector page *)

pdf = MathemeCompile["= Hello $x^2$"];
pdf["PDF"]                 (* ByteArray *)
pdf["Pages"]               (* exported page count *)
```

`MathemeToGraphics` is specialized for one-page vector output: its page hugs the content, `"Background"` / `"Foreground"` follow the evaluation notebook, and `"WarningHandler"` decides whether warnings become messages, cells, a notebook, or a failure.

Wolfram expressions can be converted automatically, and TeX goes through mitex:

```wolfram
MathemeToGraphics[TypstForm[HoldForm[Integrate[Sin[x]/x, {x, 0, Infinity}]]]]
MathemeToGraphics[TeXForm["\\frac{1}{2}"]]
```

## Documentation

- [Documentation index](docs/README.md) — entry point for the English documentation
- [Development](docs/development.md) — build, test, release, repository layout
- [Usage](docs/usages/index.md) — public Wolfram API, options, settings, diagnostics
- [Internals](docs/internal/README.md) — architecture, WL layer, WSTP bridge
- Rust API documentation lives in source rustdoc comments; generate it locally with `cargo doc --no-deps --open`.
- Chinese documentation: [docs/zh_CN/README.md](docs/zh_CN/README.md)

## License

Matheme's own Rust and Wolfram Language sources are [Apache-2.0](LICENSE). See [NOTICE](NOTICE) and `third-party/` for the components compiled into the library (Typst and its bundled fonts). The DLL also statically links Wolfram's proprietary WSTP library, which is **not** covered by Apache-2.0 and is governed by the [MathLink License Agreement](https://www.wolfram.com/legal/agreements/mathlink.html). A Wolfram installation and `Wolfram/ErrorTools` are user-supplied runtime requirements and are not bundled.

Copyright 2026 Runge
