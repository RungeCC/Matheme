---
title: "Development Notes"
date: "2026-11-29"
status: "current"
lang: en
---

# Development Notes

## 1. Environment Setup

| Dependency | Purpose |
| --- | --- |
| Rust toolchain (edition 2024) | Build the `matheme` shared library and the internal crates |
| [Nushell](https://www.nushell.sh/) | Run the `scripts/*.nu` build scripts |
| Wolfram 15.0 or later + WSTP DeveloperKit | Provide `wstp.h`, the link libraries, and `wolframscript` |
| `Wolfram/ErrorTools` paclet | Distributed with Wolfram 15; runtime dependency |
| Additional Linux dependencies | `openssl`, `util-linux-libs` / `libuuid` |

`scripts/setup-wstp.nu` looks for the DeveloperKit's `CompilerAdditions` directory in the order `$env.WSTP_SDK_DIR` → `wolframscript` detection → platform default paths, copies the required libraries to `.tmp/wstp-compiler-additions/`, and `.cargo/config.toml` points `WSTP_COMPILER_ADDITIONS_DIRECTORY` there. If automatic detection fails, pass it explicitly:

```sh
nu scripts/setup-wstp.nu --sdk-dir <CompilerAdditions directory>
nu scripts/build.nu --sdk-dir <CompilerAdditions directory>
```

MacOSX and Linux ARM64 are also supported; `scripts/build.nu --target <triple>` can cross-compile to targets such as `x86_64-apple-darwin`, `aarch64-apple-darwin`, and `aarch64-unknown-linux-gnu`.

## 2. Repository Layout

```
Kernel/                 Wolfram package sources (Matheme.wl, Errors.wl, Core.wl, Compile.wl, TypstForm.wl, etc.)
crates/
  matheme/              The only cdylib; WSTP entry point and WL action dispatch
  matheme-world/        Typst world, compilation, font/package caches, queries, settings, diagnostics
  matheme-wl/           Wolfram Expr subset and WSTP decoder
  matheme-box/          Native renderer from Wolfram Box to Typst
  matheme-graphics/     Typst Frame to native Wolfram Graphics
  matheme-wstp/         WSTP protocol, link management, and kernel sessions
  matheme-cli/          Command-line tool for development
bench/                  Criterion benchmarks and Wolfram end-to-end benchmarks
tests/                  Wolfram backend / TypstForm test scripts
scripts/                Build, completion generation, box table generation, and packaging scripts
output/                 Assembled artifacts (gitignored)
docs/                   This directory: usage / internal / design / audit documentation
```

## 3. Build

```sh
nu scripts/build.nu              # Refresh box tables as needed, build the library, assemble output/Matheme, and package the .paclet
nu scripts/build.nu --no-wolfram
nu scripts/build.nu --skip-pack  # Assemble the directory only, do not package the .paclet
nu scripts/build.nu -j 4         # Limit Cargo parallelism (when memory is tight)
```

`--no-wolfram` also disables the `wolframscript` call during SDK detection, so when using it locally you must specify the WSTP DeveloperKit via `--sdk-dir` or `$env.WSTP_SDK_DIR`.

Linux x86-64 CI copies the WSTP DeveloperKit from a stopped container created from the official Wolfram Engine image pinned by SHA-256 in `.github/workflows/paclet.yml`. Update that digest and check the SDK path when upgrading the Linux SDK.

Artifacts:

- `output/Matheme/` — a directory that can be loaded directly with `PacletDirectoryLoad`
- `output/Runge__Matheme-0.1.0.paclet` — a distributable paclet package

The paclet uses `Apache-2.0` for Matheme's own code and `LicenseRef-MathLink` for the bundled WSTP library. The [NOTICE](../NOTICE) describes the MathLink License Agreement and the terms for other bundled components.

### Generated Files

| File | How it is generated | Tracked in git |
| --- | --- | --- |
| `Kernel/ArgumentTypes.wl` | `cargo run -p matheme --bin matheme-option-schema`, exporting argument patterns from the Rust-side `wl_args!` / `wl_actions!` declarations | No |
| `Kernel/TypstForm/NativeCapabilities.wl` | Same as above, exporting the native renderer capability configuration | No |
| `crates/matheme-box/src/tables.json` | `wolframscript -file scripts/generate-box-tables.wl`, exporting lookup tables from `Kernel/TypstForm/{Characters,Boxes}.wl`; invoked by `build.nu` on demand when source hashes change | **Yes** (a versioned snapshot) |
| `AutoCompletionData/specialArgFunctions.tr` | `wolframscript -file scripts/generate-completions.wl`, written directly into the assembled paclet | No |
| `.github/pregenerated/specialArgFunctions.{tr,manifest.json}` | `nu scripts/precompile-completions.nu`, consisting of locally precompiled completion tables and a manifest of source file hashes | **Yes** |

When the source hash recorded in `tables.json` differs from the current Wolfram sources, a normal build regenerates the snapshot and checks its hash again before Cargo compilation. If regeneration is disabled with `--no-wolfram`, unavailable because `wolframscript` is missing, or leaves a mismatched hash, the build fails. The pre-push hook refreshes and commits the snapshot.

CI uses `--no-wolfram` to skip kernel calls and read the completion table from `.github/pregenerated/`. After generating the Rust option schema, CI checks the exact file list and SHA-256 hashes for all `.wl` sources under `Kernel/` and for `scripts/generate-completions.wl`. Regenerate the completion table locally with `nu scripts/precompile-completions.nu` after changing any of those inputs. The pre-push hook also regenerates and commits it. All builds package the `.paclet` as a ZIP using `scripts/pack-paclet.py`.

## 4. Testing and Validation

```sh
cargo test --workspace
cargo clippy --workspace --all-targets --all-features
cargo fmt --all
cargo doc --no-deps            # Verify that rustdoc is clean

wolframscript -file tests/backend/RenderTests.wl
wolframscript -file tests/backend/TypstFormCompileTests.wl
wolframscript -file tests/backend/VisualTests.wl
wolframscript -file tests/wolfram/TypstFormTests.wl
wolframscript -file tests/wolfram/TypstFormNativeParityTests.wl
```

The package uses the Wolfram Structured Package Format (SPF). `Kernel/init.wl` loads the package, each source file declares its own exported, shared, and imported symbols, and `Kernel/Finalize.wl` seals the public API. Each suite loads `tests/bootstrap.wl`, which loads this checkout's `Kernel/init.wl` once per kernel. Keep the same Matheme checkout loaded for the duration of the test run. Backend suites need the built library under `output/Matheme/LibraryResources/$SystemID/`.

Load `RenderTests.wl` and `VisualTests.wl` in a fresh command-line kernel. `tests/clean-frontend.wl` starts a hidden FrontEnd with a private, empty preferences directory via ``Developer`InstallFrontEnd`` and `-preferencesDirectory`. `Rasterize` and PDF page-image import use that FrontEnd, which isolates comparisons from the user's theme and settings. Both suites abort if the helper cannot start or reuse its isolated FrontEnd.

See [`../bench/README.md`](../bench/README.md) for performance-related commands. `cargo test -p matheme-bench` runs the complexity/behavior regression guards, and `cargo bench -p matheme-bench` runs the Criterion benchmarks.

### Git Hooks

The repository requires enabling `.githooks/` (which provides both pre-commit and pre-push hooks):

```sh
git config --local core.hooksPath .githooks
```

- **pre-commit**: Rejects partially staged Rust files, then runs `cargo fmt --all` (and re-stages formatted Rust files) and `cargo clippy --workspace --all-targets --all-features`. Before committing, make sure the working tree is clean and clippy passes.
- **pre-push**: When `wolframscript` and Nushell are available locally, run `wolframscript -file scripts/generate-box-tables.wl` and `nu scripts/precompile-completions.nu` before pushing, in that order. If snapshots change, use `git commit --only` to commit only `.github/pregenerated/` and `crates/matheme-box/src/tables.json` (create a new commit without rewriting history or mixing in other staged changes). If the tools are missing or refresh fails, only warn and continue pushing; CI's hash check still reports the actual drift.

## 5. Extending the Public API

The public API spans `Kernel/Matheme.wl` for settings, queries, and caches, `Kernel/Compile.wl` for compilation, `Kernel/TypstForm.wl` for expression and box conversion, and `Kernel/Core.wl` for the bridge and `MathemeClose`. Adding a new bridge action requires synchronized changes in two places.

1. Register the action name, argument struct, and handler in `wl_actions!` in `crates/matheme/src/lib.rs`;
2. Add the same key to `$displayNames` in `Kernel/Core.wl` for error messages.

Argument decoders are declared with `wl_args!`, and argument patterns are exported by the schema generator to `Kernel/ArgumentTypes.wl`; on the Wolfram side, option names, types, and format conflicts are checked before the library is loaded, while the Rust side validates ranges and export constraints. See [internal documentation](internal/README.md) for details.

## 6. Documentation Maintenance

- **Rust**: Public API documentation lives in `//!` / `///` comments in the source, is generated with `cargo doc --no-deps`, and is not kept in `docs/`.
- **Wolfram**: Development, usage, and internal documentation lives under `docs/`, currently as Markdown; it will be converted to help notebooks later.
