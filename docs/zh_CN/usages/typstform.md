---
title: "TypstForm 参数指南"
date: "2026-11-29"
status: "current"
lang: zh_CN
---

# TypstForm 参数指南

本文说明 `TypstForm` / `MathemeToTypst` / `BoxesToTypst` 的全部选项、取值格式，以及每个选项在**原生 Rust 渲染路径**与 **WL 参考路径**之间的分工。

## 1. 三个入口

| 入口 | 输入 | 支持的选项 | 说明 |
|---|---|---|---|
| `BoxesToTypst[boxes, opts]` | 已生成的 Wolfram Box 表达式 | `$typstBoxOptionDefaults` | 直接渲染盒子，不经过表达式预处理。 |
| `MathemeToTypst[expr, opts]` | 普通 Wolfram 表达式 | `$typstExprOptionDefaults`（含 `Form` / `ExpressionRules`） | 先 `MakeBoxes`，再渲染。 |
| `TypstForm[expr, opts]` | 普通 Wolfram 表达式 | 同上 | 格式化包装；`SetOptions[TypstForm, ...]` 对 `typstFormToString` 与 `MathemeCompile` 同样生效。 |

所有参数都以**字符串键**的规则形式传入：

```wl
MathemeToTypst[HoldForm[Integrate[Sin[x], {x, 0, Infinity}]]]

MathemeToTypst[HoldForm[1/2], "FractionStyle" -> "Slash"]

BoxesToTypst[RowBox[{"a", "+", "b"}], "OperatorNames" -> {"myop"}]

SetOptions[TypstForm, "DelimiterStyle" -> "Explicit"];
TypstForm[HoldForm[Abs[x]]]   (* 输出 lr(|x|) *)
```

选项也可以写成规则列表。嵌套调用会继承当前生效配置；只有显式传入的键才会覆盖它。

> **HoldForm 建议**：需要保留未求值的表达式形状（如 `1/2`、`Abs[x]`、`HoldForm` 下的自定义符号）时，用 `HoldForm[expr]` 包住输入。

## 2. 选项总览

"原生"一列说明该选项的非默认值能否由 Rust 渲染器直接执行。标为"回落"时，输出完全由 WL 参考渲染器产生——语义不变，但失去原生快路径。

| 参数 | 默认值 | 取值 / 格式 | 原生 |
|---|---|---|---|
| `Form` | `TraditionalForm` | `MakeBoxes` 的 form | 表达式层，不进原生 wire |
| `ExpressionRules` | `{}` | 规则列表，作用于未求值表达式 | 表达式层，不进原生 wire |
| `BoxRules` | `{}` | 盒子模式 → 字符串 / `TypstRaw` / 盒子 | **回落** |
| `TemplateRules` | `<\|\|>` | `"tag"` / `"tag/arity"` → 字符串或 `TypstTemplate[...]` | 认领；`StringTemplate` / 函数型回落 |
| `CharacterRules` | `<\|\|>` | `"字符"` → `"Typst token"` | 认领（char map 差量） |
| `OperatorNames` | `{}` | 字符串列表或规则列表 / association | 认领（operator map 差量） |
| `DelimiterStyle` | `"Semantic"` | `"Semantic"` / `"Explicit"` | 认领 |
| `FractionStyle` | `"Fraction"` | `"Fraction"` / `"Slash"` | 认领 |
| `MatrixDelimiter` | `Automatic` | `Automatic` 或字符串（如 `"\"[\""`） | 认领 |
| `PreserveStyle` | `True` | `True` / `False` | 认领 |
| `StripContext` | `True` | `True` / `False` | 认领 |
| `ConjugateStyle` | `"Superscript"` | `"Superscript"` / `"Overline"` | 认领 |
| `MultiLetterStyle` | `"Quoted"` | `"Quoted"` / `"Italic"` / `"Upright"` | 认领 |
| `TransposeSymbol` | `"upright(T)"` | Typst 表达式字符串 | 认领（双路径） |
| `ConstantStyle` | `"Italic"` | `"Italic"` / `"Upright"` | 认领（char map 差量） |
| `DifferentialStyle` | `"Upright"` | `"Upright"` / `"Italic"` | 认领（char map 差量） |
| `BlackboardStyle` | `"Function"` | `"Function"` / `"Shorthand"` | 认领（char map 差量） |
| `ScriptStyle` | `"Calligraphic"` | `"Calligraphic"` / `"Script"` | 认领（char map 差量） |
| `UnknownCharacterHandler` | `Automatic` | `Automatic` / `"Ignore"` / `"Unicode"` / 函数 | **回落** |
| `UnsupportedBoxHandler` | `Automatic` | `Automatic` / 函数 | **回落** |
| `NativeDiagnostics` | `False` | `True` / `False` | 仅控制诊断消息，不影响输出 |

## 3. 参数详解

### 3.1 表达式层：`Form` 与 `ExpressionRules`

这两个选项只在表达式进入 `MakeBoxes` **之前**生效，不参与盒子渲染，也不会发送到原生渲染器。

- **`Form`**：传给 `MakeBoxes[expr, form]` 的 form，默认 `TraditionalForm`。
- **`ExpressionRules`**：在**未求值**的表达式树顶向下逐节点尝试的第一组规则。命中后结果可以是字符串（直接作为 Typst 原文）、`TypstRaw[string]`、盒子表达式，或继续递归处理的普通表达式。它的优先级高于用户的 `MakeTypst` UpValues。

```wl
f /: MakeTypst[f[x_]] := "custom(" <> ToString[x] <> ")";

MathemeToTypst[HoldForm[f[2]]]                              (* 使用 UpValue *)
MathemeToTypst[HoldForm[f[2]], "ExpressionRules" -> {}]     (* 同上 *)
MathemeToTypst[HoldForm[f[2]],
  "ExpressionRules" -> {f[x_] :> TypstRaw["mine(" <> ToString[x] <> ")"]}]
```

递归深度受内部 `$typstMaxEvalDepth`（64）限制，防止规则自递归导致死循环。

### 3.2 规则与处理器

#### `BoxRules`

对**每一个盒子节点**应用的第一组规则，可带 `/;` 条件或 `:>`。RHS 可以是字符串、`TypstRaw[string]`，或另一个盒子树（继续递归渲染，且渲染出的新盒子仍会被规则再次拦截）。

```wl
MathemeToTypst[HoldForm[1/2],
  "BoxRules" -> {FractionBox[n_, d_] :> "myfrac(" <> ToString[n] <> ", " <> ToString[d] <> ")"}]
```

这是**代码平面**选项：原生路径遇到非空 `BoxRules` 一律返回 `Stage -> Config, Field -> "BoxRules"` 并回落到 WL。原因是 WL 规则可以包含任意求值、副作用与状态依赖，Rust 无法在不执行 WL 的前提下证明等价。**原生路径不承诺与通用 `BoxRules` 等价**。

#### `TemplateRules`

按 `TemplateBox` 的 tag 覆盖模板。键支持两种形式，优先级为：

1. `"tag/arity"` 精确键（arity 是参数个数）；
2. `"tag"` 通配键（覆盖该 tag 的所有 arity）；
3. 内建语义模板（`Abs`、`Conjugate`、`Quantity` 等）；
4. 生成的显示盒表；
5. 都没有 → 交给 `UnsupportedBoxHandler`。

```wl
MathemeToTypst[HoldForm[Abs[x]], "TemplateRules" -> {"Abs" -> "myabs"}]
(* myabs *)

MathemeToTypst[HoldForm[Abs[x]],
  "TemplateRules" -> {"Abs" -> "generic", "Abs/1" -> "exact"}]
(* exact *)
```

handler 类型：

| 形式 | 行为 | 原生 |
|---|---|---|
| 字符串 | 原样返回，不做槽位替换 | 认领 |
| `TypstTemplate[body]` / `TypstTemplate[body, sep]` | 用 tinytemplate 的 `{n}` / `{rest}` 槽位填入已渲染的字符串参数 | 认领 |
| `StringTemplate` / `TemplateObject` | `TemplateApply[handler, convertInsideDelim /@ args]` | 回落 |
| 函数 | `handler[args, convertInsideDelim]`；可返回字符串、`TypstRaw` 或盒子 | 回落 |

> 纯字符串 handler 不会把 `#`、`TemplateSlot` 或 `{1}` 替换成参数。需要插值且希望留在原生路径时，请用下面专门的 `TypstTemplate` 值；Wolfram 的 `StringTemplate` 与函数型 handler 仍会回落 WL。

##### `TypstTemplate`

`TypstTemplate` 是 Typst 源码模板，不是 Wolfram `StringTemplate`。它的参数在填入前**已经渲染成字符串**，因此替换只是字符串拼接，不执行任何 WL 代码。模板体使用 [tinytemplate](https://docs.rs/tinytemplate/1.2.1/tinytemplate/syntax/index.html) 的**值插值子集**：

- `{1}`、`{2}`、`{3}` 等是 1 基位置槽位，引用已渲染的参数；
- `{rest}` 插入**未被固定槽位使用**的所有剩余参数，默认用 `", "` 连接；`TypstTemplate[body, sep]` 用 `sep` 覆盖连接符；
- 模板中的字面左花括号写成 `\{`（tinytemplate 的转义规则）；`\{` 不会占用槽位编号；
- 只支持值插值：tinytemplate 的块语法（`{{ if ... }}`、`{{ for ... }}` 等）、未知槽名和越界槽位都会在配置解码阶段被拒绝并回落。

```wl
BoxesToTypst[TemplateBox[{"x", "y"}, "MyTag"],
  "TemplateRules" -> {"MyTag" -> TypstTemplate["f({1}, {2})"]}]
(* f(x, y) *)

BoxesToTypst[TemplateBox[{"x", "y", "z"}, "MyTag"],
  "TemplateRules" -> {"MyTag" -> TypstTemplate["row({1}; {rest})", "; "]}]
(* row(x; y; z) *)
```

槽位个数不必与 `TemplateBox` 的 arity 相同：固定槽位按需取值，剩余参数交给 `{rest}`。精确键 `"tag/n"` 与通配键 `"tag"` 的优先级不变。

> 纯 WL 参考路径由 `typstTemplateApply` 实现同一个子集，因此有无 LibraryLink 库都得到相同结果。

#### `CharacterRules`

覆盖单个字符的 Typst 映射，键是**单字符字符串**，值是 Typst 片段（可含尾随空格）。

```wl
BoxesToTypst[RowBox[{"\[Pi]"}], "CharacterRules" -> {"\[Pi]" -> "pi.alt "}]
(* pi.alt *)
```

它与 `ConstantStyle` / `DifferentialStyle` / `BlackboardStyle` / `ScriptStyle` / `TransposeSymbol` 产生的字符覆盖合并，用户规则最后写入，因此优先级最高。原生路径接收的是**生效 char map 与默认 char map 的差量**，不是选项名本身。

#### `OperatorNames`

自定义算子名。可以是字符串列表（自动映射为 `op("name")`）、`name -> typst` 规则列表，或 association。键是**算子名字符串**，与字符映射分开。

```wl
BoxesToTypst[RowBox[{"myop", "(", "x", ")"}], "OperatorNames" -> {"myop"}]
(* op("myop")(x) *)

BoxesToTypst[RowBox[{"myop", " ", "x"}], "OperatorNames" -> {"myop" -> "op(\"MY\")"}]
(* op("MY") x *)
```

#### `UnknownCharacterHandler`

遇到未映射的 Wolfram 私有区字符时调用：

- `Automatic`（默认）：发 `TypstForm::unkchar` 消息，并输出可打印的文本形式；
- `"Ignore"`：输出空字符串；
- `"Unicode"`：输出 `#"\u{XXXX}"`；
- 其他函数：以字符为参数调用，返回值按字符串处理。

非 `Automatic` 值属于代码平面 → 回落 WL。

#### `UnsupportedBoxHandler`

遇到没有对应渲染规则的盒子时调用：

- `Automatic`（默认）：发 `TypstForm::unspt` 消息并输出空字符串；
- 函数：以盒子树为参数调用，字符串结果直接使用，其他结果 `ToString`。

非 `Automatic` 值同样回落 WL。注意：原生路径遇到未知盒子**本身**就会回落，因此该 handler 在原生快路径上永远不会被执行。

#### `NativeDiagnostics`

默认 `False`。设为 `True` 时，每次原生路径放弃并回落 WL，都会发出消息：

```
TypstForm::nativefallback: Native TypstForm path unavailable (`1`/`2`): `3`; using the WL renderer.
```

三个参数分别是 `Stage`、`Field` 和 `Reason`。例如 `BoxRules` 会给出 `Config / BoxRules / BoxRules needs WL evaluation`。它只影响消息，不改变转换结果，也不进入原生 wire。

```wl
MathemeToTypst[HoldForm[1/2],
  "BoxRules" -> {FractionBox[n_, d_] :> "x"},
  "NativeDiagnostics" -> True]
```

### 3.3 风格开关

所有开关的原生实现都经过与 WL 参考渲染器的逐字符对照测试（`tests/wolfram/TypstFormNativeParityTests.wl`）。

#### `DelimiterStyle`

| 值 | 行为 |
|---|---|
| `"Semantic"`（默认） | 语义函数：`abs(x)`、`norm(x)`、`floor(x)`、`ceil(x)` |
| `"Explicit"` | 显式分隔符：`lr(\|x\|)`、`lr(bar.v.double x bar.v.double)`、`lr(floor.l x floor.r)` |

同时影响 `RowBox` 中的语义分隔符对和 `Abs` / `Norm` / `Floor` / `Ceiling` 模板。

```wl
MathemeToTypst[HoldForm[Abs[x]], "DelimiterStyle" -> "Explicit"]  (* lr(|x|) *)
```

#### `FractionStyle`

`"Fraction"`（默认）输出 `frac(a, b)`；`"Slash"` 输出 `(a)/(b)`。

```wl
MathemeToTypst[HoldForm[1/2], "FractionStyle" -> "Slash"]  (* (1)/(2) *)
```

#### `MatrixDelimiter`

`Automatic`（默认）时，`( GridBox )`、`[ GridBox ]`、`| GridBox |` 等会被折叠成 `mat(...)`；显式给出括号字符串时禁用该折叠，保留外层分隔符：

```wl
MathemeToTypst[HoldForm[{{a, b}, {c, d}}] // MatrixForm, "MatrixDelimiter" -> Automatic]
```

注意字符串值需要按 Typst 语法转义，例如 `"\"[\""`。

#### `PreserveStyle`

`True`（默认）保留 `StyleBox` / `Cell` 的 bold / italic / underline / color；`False` 忽略样式，只渲染内部盒子。

```wl
BoxesToTypst[StyleBox["x", FontWeight -> Bold], "PreserveStyle" -> False]  (* x *)
```

#### `StripContext`

`True`（默认）把上下文限定名 ``MyPkg`Private`x`` 截断为最后一段 `x`；`False` 输出完整字符串字面量。

```wl
BoxesToTypst[RowBox[{"MyPkg`x"}], "StripContext" -> False]  (* "MyPkg`x" *)
```

#### `ConjugateStyle`

`"Superscript"`（默认）输出 `x^*`；`"Overline"` 输出 `overline(x)`。

#### `MultiLetterStyle`

只影响**纯 ASCII 多字母标识符**（如 `"abc"`），不影响引号字符串、希腊词或多字符混合序列。

| 值 | 输出 |
|---|---|
| `"Quoted"`（默认） | `"abc"` |
| `"Italic"` | `italic("abc")` |
| `"Upright"` | `upright("abc")` |

#### `TransposeSymbol`

自定义转置的上标符号，默认 `"upright(T)"`。它是**双路径**选项：既写入字符映射（`\uf3c7` 的覆盖），也改变 `Transpose` 模板的上标。两条路径随同一个补丁下发，避免只改一处导致语义不一致。

```wl
MathemeToTypst[HoldForm[Transpose[x]], "TransposeSymbol" -> "t"]  (* x^t *)
```

### 3.4 字符样式

这四个选项通过 `buildTypstCharMap` 生成字符映射差量，原生路径消费差量而非读取选项名。未识别的值在 WL 侧本来就走默认，因此不会产生差量，也不会造成原生与 WL 分歧。

| 参数 | 默认 | 非默认值 | 效果 |
|---|---|---|---|
| `ConstantStyle` | `"Italic"` | `"Upright"` | `e` / `i` / `j` → `upright(e)` 等 |
| `DifferentialStyle` | `"Upright"` | `"Italic"` | 微分 `d` / `D` → `d ` / `D ` |
| `BlackboardStyle` | `"Function"` | `"Shorthand"` | 使用双线字母的简写字符映射 |
| `ScriptStyle` | `"Calligraphic"` | `"Script"` | 使用手写体字母映射 |

```wl
MathemeToTypst[E, "ConstantStyle" -> "Upright"]  (* upright(e) *)
```

## 4. 原生快速路径：为什么有些选项会回落

Rust 渲染器把配置分成四个平面：

| 平面 | 内容 | 如何进入原生路径 |
|---|---|---|
| **生成平面** | `Head` 名单、默认 char/operator/template 表、声明式选项 schema | 编译期生成，WL 不重复声明 |
| **状态平面** | `matrix cell` / `cases cell` / `quantity unit` / `delimiter depth` | 不传；非默认状态直接在 WL 侧回落 |
| **数据平面** | char/operator 差量、纯字符串模板覆盖、已认领开关 | 随 `"Config"` association 传入 |
| **代码平面** | `BoxRules`、函数型模板、两个 `*Handler` | 不传；一律 fail-closed 回落 |

补丁由**生效配置**计算，而不是"用户显式传了哪些键"。每个选项的平面（Expression / Data / Code / Diagnostic）、wire 字段、开关键和认领状态都由 Rust 的 `OPTIONS` schema 声明并生成到 WL；`nativeConfigPatch` 遍历这张表，不再手写开关名单或处理器名单。因此 `SetOptions[TypstForm, ...]` 与嵌套调用继承都会自动反映到补丁里。拼错的选项名不会表现为"悄悄关掉快路径"，而是被 `nativeConfigPatch` 明确拒绝；开启 `NativeDiagnostics` 即可看到 `Field` 是那个拼错的键。wire 版本为 `2`（加入 `TypstTemplate` 值类型后升级）。

失败响应的结构为：

```wl
<|"Supported" -> False, "Stage" -> "Config" | "State" | "Render" | "Ast",
  "Field" -> "BoxRules", "Reason" -> "..."|>
```

默认静默回落，输出与 WL 参考路径一致。

## 5. 常见配方

```wl
(* 1. 斜线分数 + 显式绝对值括号 *)
MathemeToTypst[HoldForm[x/(1 + Abs[y])],
  "FractionStyle" -> "Slash",
  "DelimiterStyle" -> "Explicit"]

(* 2. 给自定义函数指定算子名，并用斜体多字母标识符 *)
BoxesToTypst[RowBox[{"myfunc", "(", "abc", ")"}],
  "OperatorNames" -> {"myfunc" -> "op(\"myfunc\")"},
  "MultiLetterStyle" -> "Italic"]

(* 3. 为某个 tag 的特定 arity 提供固定输出 *)
MathemeToTypst[HoldForm[Abs[x]],
  "TemplateRules" -> {"Abs/1" -> "customAbs"}]

(* 4. 排查为什么没走原生路径 *)
MathemeToTypst[HoldForm[1/2],
  "BoxRules" -> {FractionBox[n_, d_] :> "x"},
  "NativeDiagnostics" -> True]
```

## 6. 验证与生成物

- `tests/wolfram/TypstFormTests.wl`：纯 WL 正确性与定制测试（不依赖编译库）。
- `tests/wolfram/TypstFormNativeParityTests.wl`：需要已构建于 `output/Matheme/LibraryResources/...` 的库，对每个认领选项做原生 vs WL 逐字符对照。
- `Kernel/ArgumentTypes.wl` 与 `Kernel/TypstForm/NativeCapabilities.wl` 是生成物，分别由 Rust 的调用参数 schema 和 `crates/matheme-box/src/schema.rs` 的 `OPTIONS` 生成。后者包含 wire 版本与完整选项 schema（`Plane` / `Kind` / `Wire` / `Key` / `Claimed`）。新增或改动原生能力只能改 Rust 并重新运行生成器，不要手改 WL 生成物。
- `crates/matheme-box/src/tables.json` 是 `scripts/generate-box-tables.wl` 从 WL 默认表生成的快照，`build.nu` 会在源哈希变化时按需重新生成（`--no-wolfram` 只警告）。Rust 加载时会校验顶层键集合与源码中的 `TABLE_KEYS` 一致；新增表必须同时更新生成脚本、Rust 加载器和 `TABLE_KEYS`。
