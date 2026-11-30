#!/usr/bin/env nu
# Build the LibraryLink shared library, assemble the standalone paclet directory,
# and package the distributable .paclet archive under output/.
#
# By default generated Wolfram inputs are refreshed locally. --no-wolfram makes
# the build fully kernel-free: snapshots are verified instead of regenerated,
# and the checked-in completion table is used. This is the CI path.

const ROOT = (path self | path dirname | path dirname)
const PREGENERATED = ($ROOT | path join ".github" "pregenerated")

def platform-info [] {
    let os = $nu.os-info.name
    let arch = $nu.os-info.arch
    let system_id = match [$os, $arch] {
        ["windows", "x86_64"] => "Windows-x86-64"
        ["linux", "x86_64"] => "Linux-x86-64"
        ["linux", "aarch64"] => "Linux-ARM64"
        ["macos", "x86_64"] => "MacOSX-x86-64"
        ["macos", "aarch64"] => "MacOSX-ARM64"
        _ => {
            print --stderr $"Unsupported host platform: ($os)/($arch)"
            exit 1
        }
    }
    let cargo_lib = match $os {
        "windows" => "matheme.dll"
        "linux" => "libmatheme.so"
        "macos" => "libmatheme.dylib"
    }
    # Wolfram's FindLibrary["matheme"] looks for matheme.{dll,so,dylib}
    # (without Cargo's Unix `lib` prefix).
    let wl_lib = match $os {
        "windows" => "matheme.dll"
        "linux" => "matheme.so"
        "macos" => "matheme.dylib"
    }
    {
        system_id: $system_id
        cargo_lib: $cargo_lib
        wl_lib: $wl_lib
    }
}

# Rust target triples accepted by --target, carrying the same facts
# platform-info derives from the host.
def rust-target-info [target: string] {
    match $target {
        "x86_64-pc-windows-msvc" => {
            let cargo_lib = "matheme.dll"
            let wl_lib = "matheme.dll"
            { system_id: "Windows-x86-64", cargo_lib: $cargo_lib, wl_lib: $wl_lib }
        }
        "x86_64-unknown-linux-gnu" => {
            let cargo_lib = "libmatheme.so"
            let wl_lib = "matheme.so"
            { system_id: "Linux-x86-64", cargo_lib: $cargo_lib, wl_lib: $wl_lib }
        }
        "aarch64-unknown-linux-gnu" => {
            let cargo_lib = "libmatheme.so"
            let wl_lib = "matheme.so"
            { system_id: "Linux-ARM64", cargo_lib: $cargo_lib, wl_lib: $wl_lib }
        }
        "aarch64-apple-darwin" => {
            let cargo_lib = "libmatheme.dylib"
            let wl_lib = "matheme.dylib"
            { system_id: "MacOSX-ARM64", cargo_lib: $cargo_lib, wl_lib: $wl_lib }
        }
        "x86_64-apple-darwin" => {
            let cargo_lib = "libmatheme.dylib"
            let wl_lib = "matheme.dylib"
            { system_id: "MacOSX-x86-64", cargo_lib: $cargo_lib, wl_lib: $wl_lib }
        }
        _ => {
            print --stderr $"Unsupported rust target: ($target)"
            exit 1
        }
    }
}

def main [
    --sdk-dir: path # Override the WSTP DeveloperKit CompilerAdditions directory
    --skip-pack     # Assemble output/Matheme without packaging a .paclet
    --jobs (-j): int # Limit parallel Cargo build jobs (useful on memory-constrained systems)
    --target: string # Rust target triple to cross-compile (e.g. x86_64-apple-darwin); the library lands in target/<triple>/release
    --no-wolfram    # Never call wolframscript; verify checked-in generated inputs instead
] {
    cd $ROOT

    let platform = (if ($target == null) { platform-info } else { rust-target-info $target })

    let setup_script = ($ROOT | path join "scripts" "setup-wstp.nu")
    if ($sdk_dir != null) {
        if $no_wolfram {
            ^nu $setup_script --sdk-dir $sdk_dir --no-wolfram
        } else {
            ^nu $setup_script --sdk-dir $sdk_dir
        }
    } else if $no_wolfram {
        ^nu $setup_script --no-wolfram
    } else {
        ^nu $setup_script
    }

    # matheme-box embeds tables.json with include_str!, so verify or refresh
    # the snapshot before Cargo compiles.
    let tables_file = ($ROOT | path join "crates" "matheme-box" "src" "tables.json")
    let source_hash = ([
        "Kernel/TypstForm/Characters.wl"
        "Kernel/TypstForm/Boxes.wl"
    ] | each {|rel| open --raw ($ROOT | path join $rel) | hash md5 } | str join ":")
    let recorded_hash = (open $tables_file | get -o "$typstTableSourceHash")
    if ($recorded_hash != $source_hash) {
        if $no_wolfram or (which wolframscript | is-empty) {
            print --stderr "error: tables.json is stale; regenerate it locally with: wolframscript -file scripts/generate-box-tables.wl"
            exit 1
        }
        print --stderr "tables.json is stale; regenerating with wolframscript..."
        ^wolframscript -file ($ROOT | path join "scripts" "generate-box-tables.wl")
        if ((open $tables_file | get -o "$typstTableSourceHash") != $source_hash) {
            print --stderr "error: regenerated tables.json does not match the Wolfram sources"
            exit 1
        }
    }

    # Cargo builds the library and runs the option-schema generator; it writes
    # both ArgumentTypes.wl (actions/completions) and TypstForm/NativeCapabilities.wl
    # (native config fields) from the Rust-side declarations. The schema
    # generator is a host binary and never carries --target.
    let target_flags = (if ($target == null) { [] } else { ["--target" $target] })
    let job_flags = (if ($jobs == null) { [] } else { ["-j" $jobs] })
    ^cargo build --release -p matheme ...$target_flags ...$job_flags
    ^cargo run --quiet --release -p matheme --bin matheme-option-schema ...$job_flags

    let completion_table = if $no_wolfram {
        # CI has no activated kernel: consume the table produced locally by
        # `nu scripts/precompile-completions.nu` (the pre-push hook keeps it
        # fresh). Check the full source set after regenerating the schema.
        let manifest_file = ($PREGENERATED | path join "specialArgFunctions.manifest.json")
        let table_file = ($PREGENERATED | path join "specialArgFunctions.tr")
        if not ($manifest_file | path exists) or not ($table_file | path exists) {
            print --stderr $"missing pregenerated completions under ($PREGENERATED)"
            exit 1
        }
        let manifest = (open $manifest_file)
        let sources = (glob --no-dir "Kernel/**/*.wl"
            | each {|file| $file | path relative-to $ROOT | str replace --all '\' '/' }
            | append "scripts/generate-completions.wl")
        if (($manifest.sources | columns | sort) != ($sources | sort)) {
            print --stderr "pregenerated completions are stale: the source file list changed."
            print --stderr "Regenerate with: nu scripts/precompile-completions.nu"
            exit 1
        }
        for rel in $sources {
            let recorded = ($manifest.sources | get --optional $rel)
            let actual = (open --raw ($ROOT | path join $rel) | hash sha256)
            if ($recorded != $actual) {
                print --stderr $"pregenerated completions are stale: ($rel) changed."
                print --stderr "Regenerate with: nu scripts/precompile-completions.nu"
                exit 1
            }
        }
        $table_file
    } else {
        null
    }

    let paclet_dir = ($ROOT | path join "output" "Matheme")
    let lib_dir = ($paclet_dir | path join "LibraryResources" $platform.system_id)

    if ($paclet_dir | path exists) {
        rm --recursive --force $paclet_dir
    }
    mkdir $lib_dir

    if $no_wolfram {
        let completions_dir = ($paclet_dir | path join "AutoCompletionData")
        mkdir $completions_dir
        cp $completion_table ($completions_dir | path join "specialArgFunctions.tr")
    } else {
        if (which wolframscript | is-empty) {
            print --stderr "wolframscript is required to generate specialArgFunctions.tr."
            exit 1
        }
        ^wolframscript -file ($ROOT | path join "scripts" "generate-completions.wl")
    }

    cp ($ROOT | path join "PacletInfo.m") ($paclet_dir | path join "PacletInfo.m")
    for file in ["LICENSE", "NOTICE"] {
        cp ($ROOT | path join $file) ($paclet_dir | path join $file)
    }
    # Apache-2.0 (Typst) and OFL-1.1 (embedded fonts) notices must travel with
    # the compiled shared library; see NOTICE for the full list of obligations.
    cp --recursive ($ROOT | path join "third-party") $paclet_dir
    # Copy Kernel/ including subdirectories such as Kernel/TypstForm/.
    cp --recursive ($ROOT | path join "Kernel") $paclet_dir
    let release_dir = (if ($target == null) {
        $ROOT | path join "target" "release"
    } else {
        $ROOT | path join "target" $target "release"
    })
    cp ($release_dir | path join $platform.cargo_lib) ($lib_dir | path join $platform.wl_lib)

    for old in (glob "output/*Matheme-*.paclet") {
        rm --force $old
    }

    # A .paclet is a ZIP rooted at Publisher__Name-Version/. One packer for
    # every build; no kernel, though --no-wolfram also avoids the other calls.
    if (not $skip_pack) {
        let python = (if (which python3 | is-not-empty) { "python3" } else if (which python | is-not-empty) { "python" } else { null })
        if ($python == null) {
            print --stderr "python is required to package the paclet."
            exit 1
        }
        ^$python ($ROOT | path join "scripts" "pack-paclet.py") --src $paclet_dir --dst ($ROOT | path join "output")
    }

    print $"Built paclet dir: output/Matheme \(($platform.system_id)\)"
}
