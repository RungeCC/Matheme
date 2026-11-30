(* ::Package:: *)

(* Native vs WL parity for every claimed TypstForm configuration field.
   Unlike TypstFormTests.wl this suite requires the compiled matheme LibraryLink
   library, because it compares the Rust renderer with the WL reference on the
   same box tree. Run with:

     wolframscript -code 'Get["tests/wolfram/TypstFormNativeParityTests.wl"];
       Print[Runge`Matheme`TypstFormNativeParityTests`RunTypstFormNativeParityTests[]]' *)

Get[FileNameJoin[{DirectoryName[DirectoryName[$InputFileName]], "bootstrap.wl"}]];

BeginPackage["Runge`Matheme`TypstFormNativeParityTests`", {"Runge`Matheme`"}];

RunTypstFormNativeParityTests::usage =
  "RunTypstFormNativeParityTests[] compares the native renderer with the WL reference for all claimed options.";

Begin["`Private`"];

tf = "Runge`Matheme`PackageScope`";
patchFn = Symbol[tf <> "nativeConfigPatch"];
defaults = Symbol[tf <> "$typstBoxOptionDefaults"];
withCfg = Symbol[tf <> "withTypstConfig"];
convertFn = Symbol[tf <> "convertBox"];
stripFn = Symbol[tf <> "stripIdentityBoxes"];
callFunction = Runge`Matheme`PackageScope`callFunction;

wlResult[boxes_, opts_List] := withCfg[
  defaults, opts,
  Function[cfg, StringTrim[convertFn[stripFn[boxes]]]]
];

(* Mirrors production: `convertBoxNative` receives already-stripped boxes, so
   the native side is compared on the same input the entry points send it. *)
nativeResult[boxes_, opts_List] := withCfg[
  defaults, opts,
  Function[cfg, Module[{patch = patchFn[cfg], res},
    If[Head[patch] === Failure, Return[Failure["Config", patch[[2]]]]];
    res = callFunction["boxesToTypst", <|"Boxes" -> stripFn[boxes], "Config" -> patch|>];
    If[TrueQ[Lookup[res, "Supported", False]], Lookup[res, "Result"],
      Failure[Lookup[res, "Stage", "?"], <|
        "Field" -> Lookup[res, "Field", "?"],
        "Reason" -> Lookup[res, "Reason", "?"]
      |>]]
  ]]
];

(* The expected strings are the same goldens pinned by
   crates/matheme-box/tests/parity_goldens.rs; update both in the same commit.
   Self-consistency alone cannot catch the two engines drifting together. *)
parityCases = {
  {"Unicode-Script-Before-Group", RowBox[{SuperscriptBox["x", "\[Alpha]"], "(", "y", ")"}],
    {"CharacterRules" -> <|"\[Alpha]" -> "\[Alpha]"|>}, "x^\[Alpha] (y)"},
  {"Dotted-Script-Before-Prime", SuperscriptBox[SuperscriptBox["x", "\[Alpha]"], "\[Prime]"],
    {"CharacterRules" -> <|"\[Alpha]" -> "arrow.r"|>}, "(x^arrow.r)'"},
  {"Operator-Script-Before-Group", RowBox[{SuperscriptBox["x", "+"], "(", "y", ")"}],
    {}, "x^+ (y)"},
  {"FractionStyle-Slash", FractionBox["1", "2"], {"FractionStyle" -> "Slash"},
    "(1)/(2)"},
  {"ConjugateStyle-Overline", TemplateBox[{"x"}, "Conjugate"], {"ConjugateStyle" -> "Overline"},
    "overline(x)"},
  {"TransposeSymbol-template", TemplateBox[{"x"}, "Transpose"], {"TransposeSymbol" -> "t"},
    "x^t"},
  {"TransposeSymbol-character", RowBox[{FromCharacterCode[16^^f3c7]}], {"TransposeSymbol" -> "t"},
    "t"},
  {"MultiLetterStyle-Italic", RowBox[{"abc"}], {"MultiLetterStyle" -> "Italic"},
    "italic(\"abc\")"},
  {"MultiLetterStyle-Upright", RowBox[{"abc"}], {"MultiLetterStyle" -> "Upright"},
    "upright(\"abc\")"},
  {"StripContext-False", RowBox[{"MyPkg`x"}], {"StripContext" -> False},
    "\"MyPkg`x\""},
  {"PreserveStyle-False", StyleBox["x", FontWeight -> Bold], {"PreserveStyle" -> False},
    "x"},
  {"DelimiterStyle-Explicit-row",
    RowBox[{FromCharacterCode[16^^230a], "x", FromCharacterCode[16^^230b]}],
    {"DelimiterStyle" -> "Explicit"},
    "lr(floor.l x floor.r)"},
  {"DelimiterStyle-Explicit-template", TemplateBox[{"x"}, "Abs"], {"DelimiterStyle" -> "Explicit"},
    "lr(|x|)"},
  {"MatrixDelimiter-explicit",
    RowBox[{"(", GridBox[{{"a", "b"}, {"c", "d"}}], ")"}],
    {"MatrixDelimiter" -> "\"[\""},
    "(mat(delim: #none, a, b; c, d))"},
  {"ConstantStyle-Upright", RowBox[{FromCharacterCode[16^^f74d]}], {"ConstantStyle" -> "Upright"},
    "upright(e)"},
  {"DifferentialStyle-Italic", RowBox[{FromCharacterCode[16^^f74c]}], {"DifferentialStyle" -> "Italic"},
    "d"},
  {"CharacterRules", RowBox[{"\[Pi]"}], {"CharacterRules" -> {"\[Pi]" -> "pi.alt "}},
    "pi.alt"},
  {"OperatorNames", RowBox[{"myop"}], {"OperatorNames" -> {"myop"}},
    "op(\"myop\")"},
  {"TemplateRules-arity-key", TemplateBox[{"x"}, "Abs"],
    {"TemplateRules" -> {"Abs" -> "generic", "Abs/1" -> "exact"}},
    "exact"},
  {"TypstTemplate-fixed", TemplateBox[{"x", "y"}, "MyTag"],
    {"TemplateRules" -> {"MyTag" -> TypstTemplate["f({1}, {2})"]}},
    "f(x, y)"},
  {"TypstTemplate-rest", TemplateBox[{"x", "y", "z"}, "MyTag"],
    {"TemplateRules" -> {"MyTag" -> TypstTemplate["row({1}; {rest})", "; "]}},
    "row(x; y; z)"},
  {"Integral-AdjacentScripts",
    RowBox[{SubsuperscriptBox["\[Integral]", "0", "1"],
      RowBox[{RowBox[{SuperscriptBox["x", "\[Alpha]"], " ",
          SuperscriptBox[RowBox[{"(", RowBox[{"1", "-", "x"}], ")"}], "\[Beta]"]}],
        RowBox[{FromCharacterCode[16^^f74c], "x"}]}]}],
    {},
    "integral_0^1 x^alpha (1 - x)^beta thin dif x"},
  {"Prime-AfterSubscript",
    RowBox[{SuperscriptBox[SubscriptBox["f", "y"],
        FromCharacterCode[16^^2032]], "(", "x", ")"}],
    {},
    "(f_y)'(x)"},
  {"BareSubscript-BeforeGroup",
    RowBox[{SubscriptBox["Y", "2"], "(", "x", ")"}],
    {},
    "Y_2 (x)"},
  {"Call-InsideSubscript",
    SubscriptBox["Y", RowBox[{"2", "(", "x", ")"}]],
    {},
    "Y_(2(x))"},
  {"ExplicitSpace-BetweenSubscripts",
    RowBox[{TemplateBox[{"a", "m + n"}, "Pochhammer"], " ",
      TemplateBox[{"c", "d"}, "Pochhammer"]}],
    {},
    "(a)_(m + n) (c)_d"}
};

RunTypstFormNativeParityTests[] := Module[{tests, report},
  tests = Join[
    VerificationTest[
      (* Parity compares strings; backend degradation warnings are expected
         and are not part of the comparison. *)
      Quiet[nativeResult[#[[2]], #[[3]]] === wlResult[#[[2]], #[[3]]] === #[[4]],
        {Runge`Matheme`MathemeDiagnostic::warning}],
      True,
      TestID -> "Parity-" <> #[[1]]
    ] & /@ parityCases,
    {
      VerificationTest[
        nativeResult[FractionBox["1", "2"], {"BoxRules" -> {FractionBox[n_, d_] :> "myfrac"}}],
        Failure["Config", <|"Field" -> "BoxRules", "Reason" -> "BoxRules needs WL evaluation"|>],
        TestID -> "Parity-BoxRules-FailsClosed"
      ],
      VerificationTest[
        nativeResult[TemplateBox[{"x"}, "MyTag"],
          {"TemplateRules" -> {"MyTag" -> StringTemplate["{{1}}"]}}],
        Failure["Config", <|
          "Field" -> "TemplateRules", "Reason" -> "template handler needs WL evaluation"
        |>],
        TestID -> "Parity-WolframStringTemplate-FailsClosed"
      ]
    }
  ];
  report = TestReport[tests];
  <|
    "AllPassed" -> TrueQ[
      report["TestsFailedCount"] == 0 && report["TestsSucceededCount"] == Length[tests]
    ],
    "Succeeded" -> report["TestsSucceededCount"],
    "Failed" -> report["TestsFailedCount"],
    "Failures" -> Join[
      report["TestsFailedWrongResultsKeys"],
      report["TestsFailedWithMessagesKeys"],
      report["TestsNotEvaluatedKeys"]
    ]
  |>
];

End[];
EndPackage[];
