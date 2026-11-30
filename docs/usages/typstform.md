---
title: "TypstForm Parameter Guide"
date: "2026-11-29"
status: "current"
lang: en
---

# TypstForm Parameter Guide

This document describes all options of `TypstForm` / `MathemeToTypst` / `BoxesToTypst`, their value formats, and how each option is divided between the **native Rust rendering path** and the **WL reference path**.

## 1. Three entry points

| Entry point | Input | Options supported | Notes |
|---|---|---|---|
| `BoxesToTypst[boxes, opts]` | Already-generated Wolfram boxes expressions | `$typstBoxOptionDefaults` | Renders boxes directly, without expression preprocessing. |
| `MathemeToTypst[expr, opts]` | Ordinary Wolfram expressions | `$typstExprOptionDefaults` (including `Form` / `ExpressionRules`) | Calls `MakeBoxes` first, then renders. |
| `TypstForm[expr, opts]` | Ordinary Wolfram expressions | Same as above | A formatting wrapper; `SetOptions[TypstForm, ...]` also applies to `typstFormToString` and `MathemeCompile`. |

All parameters are passed as rules with **string keys**:

```wl
MathemeToTypst[HoldForm[Integrate[Sin[x], {x, 0, Infinity}]]]

MathemeToTypst[HoldForm[1/2], "FractionStyle" -> "Slash"]

BoxesToTypst[RowBox[{"a", "+", "b"}], "OperatorNames" -> {"myop"}]

SetOptions[TypstForm, "DelimiterStyle" -> "Explicit"];
TypstForm[HoldForm[Abs[x]]]   (* outputs lr(|x|) *)
```

Options can also be given as a list of rules. Nested calls inherit the currently effective configuration; only explicitly passed keys override it.

> **HoldForm recommendation**: to preserve the shape of unevaluated expressions (such as `1/2`, `Abs[x]`, or custom symbols under `HoldForm`), wrap the input in `HoldForm[expr]`.

## 2. Option overview

The "Native" column indicates whether a non-default value of the option can be executed directly by the Rust renderer. "Fallback" means the output is produced entirely by the WL reference renderer — the semantics are unchanged, but the native fast path is lost.

| Parameter | Default | Value / format | Native |
|---|---|---|---|
| `Form` | `TraditionalForm` | The form passed to `MakeBoxes` | Expression level; not sent on the native wire |
| `ExpressionRules` | `{}` | A list of rules applied to the unevaluated expression | Expression level; not sent on the native wire |
| `BoxRules` | `{}` | Box pattern → string / `TypstRaw` / box | **Fallback** |
| `TemplateRules` | `<\|\|>` | `"tag"` / `"tag/arity"` → string or `TypstTemplate[...]` | Claimed; `StringTemplate` / function fallback |
| `CharacterRules` | `<\|\|>` | `"character"` → `"Typst token"` | Claimed (char-map delta) |
| `OperatorNames` | `{}` | A list of strings or a list of rules / an association | Claimed (operator-map delta) |
| `DelimiterStyle` | `"Semantic"` | `"Semantic"` / `"Explicit"` | Claimed |
| `FractionStyle` | `"Fraction"` | `"Fraction"` / `"Slash"` | Claimed |
| `MatrixDelimiter` | `Automatic` | `Automatic` or a string (e.g. `"\"[\""`) | Claimed |
| `PreserveStyle` | `True` | `True` / `False` | Claimed |
| `StripContext` | `True` | `True` / `False` | Claimed |
| `ConjugateStyle` | `"Superscript"` | `"Superscript"` / `"Overline"` | Claimed |
| `MultiLetterStyle` | `"Quoted"` | `"Quoted"` / `"Italic"` / `"Upright"` | Claimed |
| `TransposeSymbol` | `"upright(T)"` | Typst expression string | Claimed (dual path) |
| `ConstantStyle` | `"Italic"` | `"Italic"` / `"Upright"` | Claimed (char-map delta) |
| `DifferentialStyle` | `"Upright"` | `"Upright"` / `"Italic"` | Claimed (char-map delta) |
| `BlackboardStyle` | `"Function"` | `"Function"` / `"Shorthand"` | Claimed (char-map delta) |
| `ScriptStyle` | `"Calligraphic"` | `"Calligraphic"` / `"Script"` | Claimed (char-map delta) |
| `UnknownCharacterHandler` | `Automatic` | `Automatic` / `"Ignore"` / `"Unicode"` / function | **Fallback** |
| `UnsupportedBoxHandler` | `Automatic` | `Automatic` / function | **Fallback** |
| `NativeDiagnostics` | `False` | `True` / `False` | Only controls diagnostic messages; does not affect output |

## 3. Parameter details

### 3.1 Expression level: `Form` and `ExpressionRules`

These two options take effect only **before** the expression enters `MakeBoxes`; they do not participate in box rendering and are not sent to the native renderer.

- **`Form`**: the form passed to `MakeBoxes[expr, form]`, default `TraditionalForm`.
- **`ExpressionRules`**: the first set of rules tried top-down on the **unevaluated** expression tree, node by node. On a match, the result may be a string (used directly as raw Typst), `TypstRaw[string]`, a boxes expression, or an ordinary expression that continues to be processed recursively. It takes precedence over the user's `MakeTypst` UpValues.

```wl
f /: MakeTypst[f[x_]] := "custom(" <> ToString[x] <> ")";

MathemeToTypst[HoldForm[f[2]]]                              (* uses the UpValue *)
MathemeToTypst[HoldForm[f[2]], "ExpressionRules" -> {}]     (* same as above *)
MathemeToTypst[HoldForm[f[2]],
  "ExpressionRules" -> {f[x_] :> TypstRaw["mine(" <> ToString[x] <> ")"]}]
```

Recursion depth is limited by the internal `$typstMaxEvalDepth` (64), to prevent infinite loops from self-recursive rules.

### 3.2 Rules and handlers

#### `BoxRules`

The first set of rules applied to **every box node**, optionally with `/;` conditions or `:>`. The RHS may be a string, `TypstRaw[string]`, or another box tree (which continues to be rendered recursively, and the newly produced boxes are intercepted by the rules again).

```wl
MathemeToTypst[HoldForm[1/2],
  "BoxRules" -> {FractionBox[n_, d_] :> "myfrac(" <> ToString[n] <> ", " <> ToString[d] <> ")"}]
```

This is a **code-plane** option: the native path returns `Stage -> Config, Field -> "BoxRules"` whenever `BoxRules` is non-empty, and falls back to WL. WL rules can contain arbitrary evaluation, side effects, and state dependencies, which Rust cannot prove equivalent without executing WL. **The native path does not promise equivalence with general `BoxRules`.**

#### `TemplateRules`

Overrides templates by `TemplateBox` tag. Keys support two forms, with the following priority:

1. `"tag/arity"` exact key (arity is the number of arguments);
2. `"tag"` wildcard key (overrides all arities of that tag);
3. Built-in semantic templates (`Abs`, `Conjugate`, `Quantity`, etc.);
4. The generated display box table;
5. If none of these apply → hand off to `UnsupportedBoxHandler`.

```wl
MathemeToTypst[HoldForm[Abs[x]], "TemplateRules" -> {"Abs" -> "myabs"}]
(* myabs *)

MathemeToTypst[HoldForm[Abs[x]],
  "TemplateRules" -> {"Abs" -> "generic", "Abs/1" -> "exact"}]
(* exact *)
```

Handler types:

| Form | Behavior | Native |
|---|---|---|
| String | Returned as-is, with no slot substitution | Claimed |
| `TypstTemplate[body]` / `TypstTemplate[body, sep]` | Fill tinytemplate's `{n}` / `{rest}` slots with the already-rendered string arguments | Claimed |
| `StringTemplate` / `TemplateObject` | `TemplateApply[handler, convertInsideDelim /@ args]` | Fallback |
| Function | `handler[args, convertInsideDelim]`; may return a string, `TypstRaw`, or boxes | Fallback |

> A plain string handler does not replace `#`, `TemplateSlot`, or `{1}` with arguments. If you need interpolation and want to stay on the native path, use the dedicated `TypstTemplate` values below; Wolfram's `StringTemplate` and function handlers still fall back to WL.

##### `TypstTemplate`

`TypstTemplate` is a Typst source template, not a Wolfram `StringTemplate`. Its arguments are **already rendered into strings** before substitution, so replacement is pure string concatenation and executes no WL code. The template body uses the **value-interpolation subset** of [tinytemplate](https://docs.rs/tinytemplate/1.2.1/tinytemplate/syntax/index.html):

- `{1}`, `{2}`, `{3}`, etc. are 1-based positional slots referring to the already-rendered arguments;
- `{rest}` inserts **all remaining arguments not consumed by fixed slots**, joined by `", "` by default; `TypstTemplate[body, sep]` overrides the separator with `sep`;
- A literal left brace in the template is written as `\{` (tinytemplate's escaping rule); `\{` does not consume a slot number;
- Only value interpolation is supported: tinytemplate's block syntax (`{{ if ... }}`, `{{ for ... }}`, etc.), unknown slot names, and out-of-range slots are rejected during configuration decoding and trigger fallback.

```wl
BoxesToTypst[TemplateBox[{"x", "y"}, "MyTag"],
  "TemplateRules" -> {"MyTag" -> TypstTemplate["f({1}, {2})"]}]
(* f(x, y) *)

BoxesToTypst[TemplateBox[{"x", "y", "z"}, "MyTag"],
  "TemplateRules" -> {"MyTag" -> TypstTemplate["row({1}; {rest})", "; "]}]
(* row(x; y; z) *)
```

The number of slots need not match the `TemplateBox` arity: fixed slots take values as needed and remaining arguments go to `{rest}`. The priority of the exact key `"tag/n"` over the wildcard key `"tag"` is unchanged.

> The pure WL reference path implements the same subset via `typstTemplateApply`, so the result is identical with or without the LibraryLink library.

#### `CharacterRules`

Overrides the Typst mapping of a single character. The key is a **single-character string** and the value is a Typst fragment (which may include trailing whitespace).

```wl
BoxesToTypst[RowBox[{"\[Pi]"}], "CharacterRules" -> {"\[Pi]" -> "pi.alt "}]
(* pi.alt *)
```

It merges with the character overrides produced by `ConstantStyle` / `DifferentialStyle` / `BlackboardStyle` / `ScriptStyle` / `TransposeSymbol`; user rules are written last and therefore have the highest priority. The native path receives the **delta between the effective char map and the default char map**, not the option name itself.

#### `OperatorNames`

Custom operator names. These may be a list of strings (automatically mapped to `op("name")`), a list of `name -> typst` rules, or an association. The key is the **operator name string**, kept separate from the character map.

```wl
BoxesToTypst[RowBox[{"myop", "(", "x", ")"}], "OperatorNames" -> {"myop"}]
(* op("myop")(x) *)

BoxesToTypst[RowBox[{"myop", " ", "x"}], "OperatorNames" -> {"myop" -> "op(\"MY\")"}]
(* op("MY") x *)
```

#### `UnknownCharacterHandler`

Called when an unmapped Wolfram private-use-area character is encountered:

- `Automatic` (default): emit a `TypstForm::unkchar` message and output a printable text form;
- `"Ignore"`: output an empty string;
- `"Unicode"`: output `#"\u{XXXX}"`;
- Other functions: called with the character as argument, and the return value is treated as a string.

Non-`Automatic` values are code-plane → fallback to WL.

#### `UnsupportedBoxHandler`

Called when a box has no matching rendering rule:

- `Automatic` (default): emit a `TypstForm::unspt` message and output an empty string;
- A function: called with the box tree; a string result is used directly, any other result is converted with `ToString`.

Non-`Automatic` values likewise fall back to WL. Note that the native path already falls back when it encounters an unknown box **itself**, so this handler is never executed on the native fast path.

#### `NativeDiagnostics`

Default `False`. When set to `True`, a message is emitted each time the native path gives up and falls back to WL:

```
TypstForm::nativefallback: Native TypstForm path unavailable (`1`/`2`): `3`; using the WL renderer.
```

The three parameters are `Stage`, `Field`, and `Reason`. For example, `BoxRules` gives `Config / BoxRules / BoxRules needs WL evaluation`. It affects only messages, does not change the conversion result, and does not enter the native wire.

```wl
MathemeToTypst[HoldForm[1/2],
  "BoxRules" -> {FractionBox[n_, d_] :> "x"},
  "NativeDiagnostics" -> True]
```

### 3.3 Style switches

The native implementation of every switch is tested character-by-character against the WL reference renderer (`tests/wolfram/TypstFormNativeParityTests.wl`).

#### `DelimiterStyle`

| Value | Behavior |
|---|---|
| `"Semantic"` (default) | Semantic functions: `abs(x)`, `norm(x)`, `floor(x)`, `ceil(x)` |
| `"Explicit"` | Explicit delimiters: `lr(\|x\|)`, `lr(bar.v.double x bar.v.double)`, `lr(floor.l x floor.r)` |

It also affects semantic delimiter pairs in `RowBox` and the `Abs` / `Norm` / `Floor` / `Ceiling` templates.

```wl
MathemeToTypst[HoldForm[Abs[x]], "DelimiterStyle" -> "Explicit"]  (* lr(|x|) *)
```

#### `FractionStyle`

`"Fraction"` (default) outputs `frac(a, b)`; `"Slash"` outputs `(a)/(b)`.

```wl
MathemeToTypst[HoldForm[1/2], "FractionStyle" -> "Slash"]  (* (1)/(2) *)
```

#### `MatrixDelimiter`

With `Automatic` (default), `( GridBox )`, `[ GridBox ]`, `| GridBox |`, etc. are folded into `mat(...)`; giving bracket strings explicitly disables that folding and preserves the outer delimiters:

```wl
MathemeToTypst[HoldForm[{{a, b}, {c, d}}] // MatrixForm, "MatrixDelimiter" -> Automatic]
```

Note that string values must be escaped according to Typst syntax, e.g. `"\"[\""`.

#### `PreserveStyle`

`True` (default) preserves `StyleBox` / `Cell` bold / italic / underline / color; `False` ignores styles and renders only the inner boxes.

```wl
BoxesToTypst[StyleBox["x", FontWeight -> Bold], "PreserveStyle" -> False]  (* x *)
```

#### `StripContext`

`True` (default) truncates a context-qualified name such as ``MyPkg`Private`x`` to its last part, `x`; `False` outputs the full string literal.

```wl
BoxesToTypst[RowBox[{"MyPkg`x"}], "StripContext" -> False]  (* "MyPkg`x" *)
```

#### `ConjugateStyle`

`"Superscript"` (default) outputs `x^*`; `"Overline"` outputs `overline(x)`.

#### `MultiLetterStyle`

Affects only **pure-ASCII multi-letter identifiers** (such as `"abc"`), not quoted strings, Greek words, or mixed multi-character sequences.

| Value | Output |
|---|---|
| `"Quoted"` (default) | `"abc"` |
| `"Italic"` | `italic("abc")` |
| `"Upright"` | `upright("abc")` |

#### `TransposeSymbol`

Custom superscript symbol for transpose, default `"upright(T)"`. It is a **dual-path** option: it both writes a character-map override (for `\uf3c7`) and changes the superscript of the `Transpose` template. Both paths are sent with the same patch, to avoid semantic inconsistency from changing only one of them.

```wl
MathemeToTypst[HoldForm[Transpose[x]], "TransposeSymbol" -> "t"]  (* x^t *)
```

### 3.4 Character styles

These four options generate character-map deltas via `buildTypstCharMap`; the native path consumes the deltas rather than reading the option names. Unrecognized values already take the default on the WL side, so they produce no delta and cannot cause divergence between the native and WL paths.

| Parameter | Default | Non-default value | Effect |
|---|---|---|---|
| `ConstantStyle` | `"Italic"` | `"Upright"` | `e` / `i` / `j` → `upright(e)`, etc. |
| `DifferentialStyle` | `"Upright"` | `"Italic"` | Differential `d` / `D` → `d ` / `D ` |
| `BlackboardStyle` | `"Function"` | `"Shorthand"` | Use shorthand character mapping for double-struck letters |
| `ScriptStyle` | `"Calligraphic"` | `"Script"` | Use the handwritten-style letter mapping |

```wl
MathemeToTypst[E, "ConstantStyle" -> "Upright"]  (* upright(e) *)
```

## 4. Native fast path: why some options fall back

The Rust renderer splits configuration into four planes:

| Plane | Contents | How it enters the native path |
|---|---|---|
| **Generation plane** | `Head` lists, default char/operator/template tables, declarative option schema | Generated at compile time; not redeclared in WL |
| **State plane** | `matrix cell` / `cases cell` / `quantity unit` / `delimiter depth` | Not transferred; non-default state falls back on the WL side |
| **Data plane** | Char/operator deltas, pure-string template overrides, claimed switches | Passed in the `"Config"` association |
| **Code plane** | `BoxRules`, function-style templates, the two `*Handler` options | Not transferred; always fail-closed fallback |

The patch is computed from the **effective configuration**, not from "which keys the user explicitly passed". Each option's plane (Expression / Data / Code / Diagnostic), wire field, switch key, and claim status are declared by Rust's `OPTIONS` schema and generated into WL; `nativeConfigPatch` walks that table instead of maintaining hand-written switch or handler lists. Consequently `SetOptions[TypstForm, ...]` and inheritance from nested calls are automatically reflected in the patch. A misspelled option name does not silently "turn off the fast path"; it is explicitly rejected by `nativeConfigPatch`, and with `NativeDiagnostics` enabled you will see that misspelled key as `Field`. The wire version is `2` (upgraded when `TypstTemplate` value types were added).

The failure response has this structure:

```wl
<|"Supported" -> False, "Stage" -> "Config" | "State" | "Render" | "Ast",
  "Field" -> "BoxRules", "Reason" -> "..."|>
```

Fallback is silent by default, and the output matches the WL reference path.

## 5. Common recipes

```wl
(* 1. slash fractions + explicit absolute-value delimiters *)
MathemeToTypst[HoldForm[x/(1 + Abs[y])],
  "FractionStyle" -> "Slash",
  "DelimiterStyle" -> "Explicit"]

(* 2. set an operator name for a custom function and italicize multi-letter identifiers *)
BoxesToTypst[RowBox[{"myfunc", "(", "abc", ")"}],
  "OperatorNames" -> {"myfunc" -> "op(\"myfunc\")"},
  "MultiLetterStyle" -> "Italic"]

(* 3. provide a fixed output for a specific arity of a tag *)
MathemeToTypst[HoldForm[Abs[x]],
  "TemplateRules" -> {"Abs/1" -> "customAbs"}]

(* 4. investigate why the native path was not taken *)
MathemeToTypst[HoldForm[1/2],
  "BoxRules" -> {FractionBox[n_, d_] :> "x"},
  "NativeDiagnostics" -> True]
```

## 6. Verification and artifacts

- `tests/wolfram/TypstFormTests.wl`: pure-WL correctness and customization tests (no compiled library needed).
- `tests/wolfram/TypstFormNativeParityTests.wl`: requires a built library under `output/Matheme/LibraryResources/...`; performs character-by-character native vs WL comparisons for every claimed option.
- `Kernel/ArgumentTypes.wl` and `Kernel/TypstForm/NativeCapabilities.wl` are generated artifacts, generated respectively from Rust's call-argument schema and the `OPTIONS` in `crates/matheme-box/src/schema.rs`. The latter contains the wire version and the full option schema (`Plane` / `Kind` / `Wire` / `Key` / `Claimed`). Changes to native capabilities must be made in Rust and the generator rerun; do not hand-edit the generated WL files.
- `crates/matheme-box/src/tables.json` is a snapshot generated by `scripts/generate-box-tables.wl` from the WL default tables; `build.nu` regenerates it on demand when source hashes change (`--no-wolfram` only warns). On load, Rust verifies that the top-level key set matches `TABLE_KEYS` in the source; when adding a table you must update the generation script, the Rust loader, and `TABLE_KEYS`.
