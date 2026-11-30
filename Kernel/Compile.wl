(* ::Package:: *)

(* SPF declarations for this file. Only symbols genuinely shared with
   other source files are listed here; every other helper stays private
   to this file. *)
PackageImport["Wolfram`ErrorTools`"]
PackageExported[{
  MathemeCompile, MathemeToGraphics
}]

(* Compilation pipeline and Typst templates for MathemeCompile /
   MathemeToGraphics. An SPF source file: cross-file helpers are declared
   PackageScoped here; the rest stay private to this file. *)

(* ------------------------------------------------------------------------ *)
(* Templates                                                                *)
(* ------------------------------------------------------------------------ *)

makeMiTeXTemplate[fnName_String] := TemplateObject[{
    "#set page(width: auto, height: auto, margin: 0pt, fill: none)\n",
    "#import \"@preview/mitex:0.2.7\": " <> fnName <> "\n",
    "#" <> fnName <> "(\"", TemplateSlot[1], "\")"},
  CombinerFunction -> StringJoin,
  InsertionFunction -> (StringReplace[TextString[#], {"\\" -> "\\\\", "\"" -> "\\\""}] &),
  MetaInformation -> <| |>
];

$typstTemplateRegistry = <|
  "Equation" -> StringTemplate["#set page(width: auto, height: auto, margin: 0pt, fill: none)\n$ `` $"],
  "InlineEquation" -> StringTemplate["#set page(width: auto, height: auto, margin: 0pt, fill: none)\n$``$"],
  "Text" -> StringTemplate["#set page(width: auto, height: auto, margin: 0pt, fill: none)\n``"],
  "MiTeXEquation" -> makeMiTeXTemplate["mitex"],
  "MiTeXInlineEquation" -> makeMiTeXTemplate["mi"],
  "MiTeXText" -> makeMiTeXTemplate["mitext"]
|>;

raiseUnknownTemplate[name_] := raiseCallError[
  "Unknown \"TypstTemplate\" `Name`. Available keys: `Keys`.",
  <|
    "Name" -> name,
    "Keys" -> StringRiffle[Keys[$typstTemplateRegistry], ", "]
  |>
];

applyTemplate[None, source_String] := source;
applyTemplate[name_String, source_String] := Module[{template},
  template = Lookup[$typstTemplateRegistry, name, $Failed];
  If[template === $Failed, raiseUnknownTemplate[name]];
  applyTemplate[template, source]
];
applyTemplate[template_StringTemplate, source_String] := TemplateApply[template, source];
applyTemplate[template_TemplateObject, source_String] := TemplateApply[template, source];
applyTemplate[template_Function, source_String] := template[source];
applyTemplate[other_, _String] := raiseCallError[
  "\"TypstTemplate\" must be None, a built-in template name (`Keys`), or a template; got `Type`.",
  <|
    "Keys" -> StringRiffle[Keys[$typstTemplateRegistry], ", "],
    "Type" -> Head[other]
  |>
];

(* ------------------------------------------------------------------------ *)
(* Compilation                                                              *)
(* ------------------------------------------------------------------------ *)

(* Invalid dates are call errors, not silent $Failed values. Only the two
   known DateObject messages are suppressed; our own Failure reports them. *)
normalizeTimestamp[dt_DateObject] := Module[{unix, tz},
  unix = Check[Quiet[UnixTime[dt], {UnixTime::arg, DateObject::date}], $Failed];
  If[!IntegerQ[unix],
    raiseCallError["Invalid DateObject for \"CreationTimestamp\"."]
  ];
  tz = Check[Quiet[DateValue[dt, "TimeZone"], {DateValue::arg, DateObject::date}], $Failed];
  If[NumericQ[tz], <|"Unix" -> unix, "OffsetMinutes" -> Round[60 * tz]|>, unix]
];
normalizeTimestamp[value_] := value;

$compileOptionDefaults = {
  "Inputs" -> <||>,
  "BasePath" -> Automatic,
  "AllowDownloads" -> False,
  "TypstTemplate" -> Automatic,
  "Format" -> "PDF",
  "Pages" -> All,
  "PDFStandard" -> Automatic,
  "PDFTags" -> True,
  "CreationTimestamp" -> Automatic,
  "Features" -> {},
  "Evaluate" -> None
};
Options[MathemeCompile] = $compileOptionDefaults;
Options[MathemeToGraphics] = $compileOptionDefaults /. ("Format" -> "PDF") -> ("Format" -> "Graphics");
$compileOptionNames = Append[
  DeleteCases[Keys[$argumentTypes["compile"]], "Source" | "SvgForGraphics"],
  "TypstTemplate"
];

validateOutputOptions[args_Association, api_Symbol] := Module[
  {format = ToLowerCase[args["Format"]], filtered = !MatchQ[args["Pages"], All | Automatic]},
  If[api === MathemeToGraphics && format === "html",
    raiseCallError["MathemeToGraphics requires a vector output format."]
  ];
  If[format === "html" && filtered,
    raiseCallError["\"Pages\" filtering is not supported for HTML output."]
  ];
  If[format === "pdf" && filtered && args["PDFTags"],
    raiseCallError["PDF page filtering requires \"PDFTags\" -> False."]
  ];
  If[format =!= "pdf" &&
      (!MatchQ[args["PDFStandard"], Automatic | None | {}] || !args["PDFTags"]),
    raiseCallError["\"PDFStandard\" and \"PDFTags\" apply only to PDF output."]
  ]
];

compileSource[source_String] := source;
compileSource[TypstForm[expr_, opts___]] := Module[{rules, names},
  {rules, names} = checkOptionRules[{opts}, First /@ Options[TypstForm]];
  names = DeleteDuplicates[names];
  If[names === {},
    Runge`Matheme`PackageScope`typstFormToString[expr],
    Runge`Matheme`PackageScope`typstFormToString[
      expr, Sequence @@ Thread[names -> OptionValue[TypstForm, rules, names]]]
  ]
];

compileChecked[api_Symbol, source_, raw_List] := Module[
  {rules, args, template, rendered},
  rules = First[checkOptionRules[raw, $compileOptionNames]];
  args = AssociationThread[$compileOptionNames, OptionValue[api, rules, $compileOptionNames]];
  AssociateTo[args, {
    "BasePath" -> Replace[args["BasePath"], Automatic :> Directory[]],
    "CreationTimestamp" -> normalizeTimestamp[args["CreationTimestamp"]],
    "Features" -> Replace[args["Features"], name_String :> {name}]
  }];
  checkArgumentTypes["compile", KeyDrop[args, "TypstTemplate"]];
  validateOutputOptions[args, api];
  template = Replace[args["TypstTemplate"],
    Automatic :> If[Head[source] === TypstForm, "Equation", None]];
  rendered = applyTemplate[template, compileSource[source]];
  If[!StringQ[rendered], raiseCallError["\"TypstTemplate\" must produce a string."]];
  If[api === MathemeToGraphics && ToLowerCase[args["Format"]] === "svg",
    AssociateTo[args, "SvgForGraphics" -> True]
  ];
  callUnchecked["compile", Append[KeyDrop[args, "TypstTemplate"], "Source" -> rendered]]
];

(* Every public entry point has an explicit fallthrough: wrong argument shapes
   produce a Failure instead of an unevaluated call. *)
MathemeCompile[source : (_String | _TypstForm), opts___] :=
  Handle[_Failure] @ compileChecked[MathemeCompile, source, {opts}];

MathemeCompile[___] :=
  fallthroughFailure[MathemeCompile,
    "a Typst source String or TypstForm expression followed by option rules"];

(* ------------------------------------------------------------------------ *)
(* MathemeToGraphics                                                        *)
(* ------------------------------------------------------------------------ *)

validBoundsQ[bounds_] := MatrixQ[bounds, NumericQ] && Dimensions[bounds] === {2, 2};

(* SVG/PDF importers report only the page box as PlotRange, which can clip
   descenders. Native "Graphics" results already carry backend bounds; for
   imported pages, union the page box with the content bounds reported by
   AbsoluteOptions and pin ImageSize / padding to that box. *)
uncropGraphics[g_Graphics] := Module[
  {opts, origPR, absOpts, absPR, boxes, x0, x1, y0, y1, w, h},
  opts = Association[Rest[List @@ g]];
  origPR = Lookup[opts, PlotRange, None];
  absOpts = Check[
    AbsoluteOptions[Graphics[First[g], PlotRange -> All, PlotRangePadding -> None], PlotRange],
    $Failed
  ];
  absPR = If[absOpts === $Failed, None, PlotRange /. absOpts];
  boxes = Select[{origPR, absPR}, validBoundsQ];
  If[Length[boxes] > 0,
    {x0, x1} = MinMax[Flatten[boxes[[All, 1]]]];
    {y0, y1} = MinMax[Flatten[boxes[[All, 2]]]];
    w = Max[1., x1 - x0];
    h = Max[1., y1 - y0];
    Graphics[
      First[g],
      Sequence @@ Normal[Join[opts, <|
        PlotRange -> {{x0, x1}, {y0, y1}},
        PlotRangePadding -> None,
        ImagePadding -> None,
        ImageSize -> {w, h},
        AspectRatio -> Automatic
      |>]]
    ],
    issueWarning["MathemeToGraphics",
      "Could not determine numeric PlotRange bounds; falling back to PlotRange -> All."];
    Graphics[
      First[g],
      Sequence @@ Normal[Join[opts, <|
        PlotRange -> All,
        PlotRangePadding -> None,
        ImagePadding -> None,
        AspectRatio -> Automatic
      |>]]
    ]
  ]
];
uncropGraphics[other_] := other;

toGraphics[result_] := Module[{graphics, pdf, svg, info, imported},
  If[FailureQ[result] || !AssociationQ[result], Return[result]];
  graphics = Lookup[result, "Graphics", Null];
  pdf = Lookup[result, "PDF", Null];
  svg = Lookup[result, "SVG", Null];
  info = KeyDrop[result, {"PDF", "SVG", "Graphics"}];
  Which[
    ListQ[graphics] && AllTrue[graphics, Head[#] === Graphics &],
      result,
    ListQ[svg],
      imported = ImportString[#, {"SVG", "Graphics"}] & /@ svg;
      If[!AllTrue[imported, Head[#] === Graphics &],
        raiseCallError["Failed to import SVG output as Graphics."]
      ];
      Join[<|"Graphics" -> Map[uncropGraphics, imported]|>, info],
    Head[pdf] === ByteArray,
      imported = ImportByteArray[pdf, {"PDF", "PageGraphics"}];
      If[!ListQ[imported],
        raiseCallError["Failed to import PDF bytes as Graphics."]
      ];
      Join[<|"Graphics" -> Map[uncropGraphics, imported]|>, info],
    True,
      raiseCallError["MathemeToGraphics received an unsupported compilation result format."]
  ]
];

MathemeToGraphics[source : (_String | _TypstForm), opts___] :=
  Handle[_Failure] @ toGraphics[compileChecked[MathemeToGraphics, source, {opts}]];

MathemeToGraphics[___] :=
  fallthroughFailure[MathemeToGraphics,
    "a Typst source String or TypstForm expression followed by option rules"];
