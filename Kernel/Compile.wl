(* ::Package:: *)

(* SPF declarations for this file. Only symbols genuinely shared with
   other source files are listed here; every other helper stays private
   to this file. *)
PackageImport["Wolfram`ErrorTools`"]
PackageExported[{MathemeCompile}]
PackageScoped[{
  applyTemplate, compileOptions, compileSource, mitexImport,
  requireTemplateString, typstPageSetup
}]

(* Compilation and the shared source, option, and template helpers. *)

(* ------------------------------------------------------------------------ *)
(* Templates                                                                *)
(* ------------------------------------------------------------------------ *)

typstPageSetup[fill_String] :=
  "#set page(width: auto, height: auto, margin: 0pt, fill: " <> fill <> ")\n";

mitexImport[fnName_String] := "#import \"@preview/mitex:0.2.7\": " <> fnName <> "\n";

makeMiTeXTemplate[fnName_String] := TemplateObject[{
    typstPageSetup["none"], mitexImport[fnName],
    "#" <> fnName <> "(\"", TemplateSlot[1], "\")"},
  CombinerFunction -> StringJoin,
  InsertionFunction -> (escapeTypstString[TextString[#]] &),
  MetaInformation -> <| |>
];

$typstTemplateRegistry = <|
  "Equation" -> StringTemplate[typstPageSetup["none"] <> "$ `` $"],
  "InlineEquation" -> StringTemplate[typstPageSetup["none"] <> "$``$"],
  "Text" -> StringTemplate[typstPageSetup["none"] <> "``"],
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
applyTemplate[template : (_StringTemplate | _TemplateObject), source_String] :=
  TemplateApply[template, source];
applyTemplate[template_Function, source_String] := template[source];
applyTemplate[other_, _String] := raiseCallError[
  "\"TypstTemplate\" must be None, a built-in template name (`Keys`), or a template; got `Type`.",
  <|
    "Keys" -> StringRiffle[Keys[$typstTemplateRegistry], ", "],
    "Type" -> Head[other]
  |>
];

requireTemplateString[result_String] := result;
requireTemplateString[_] := raiseCallError["\"TypstTemplate\" must produce a string."];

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
$compileOptionNames = Append[
  DeleteCases[Keys[$argumentTypes["compile"]], "Source" | "SvgForGraphics"],
  "TypstTemplate"
];

validateOutputOptions[args_Association] := Module[
  {format = ToLowerCase[args["Format"]], filtered = !MatchQ[args["Pages"], All | Automatic]},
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

compileOptions[api_Symbol, raw_List, names_List] := Module[{rules, args},
  rules = First[checkOptionRules[raw, names]];
  args = AssociationThread[names, OptionValue[api, rules, names]];
  Join[args, <|
    "BasePath" -> Replace[args["BasePath"], Automatic :> Directory[]],
    "CreationTimestamp" -> normalizeTimestamp[args["CreationTimestamp"]],
    "Features" -> Replace[args["Features"], name_String :> {name}]
  |>]
];

compileChecked[source_, raw_List] := Module[{args, backend, template, rendered},
  args = compileOptions[MathemeCompile, raw, $compileOptionNames];
  backend = KeyDrop[args, "TypstTemplate"];
  checkArgumentTypes["compile", backend];
  validateOutputOptions[args];
  template = Replace[args["TypstTemplate"],
    Automatic :> If[Head[source] === TypstForm, "Equation", None]];
  rendered = requireTemplateString[applyTemplate[template, compileSource[source]]];
  callUnchecked["compile", Append[backend, "Source" -> rendered]]
];

(* Every public entry point has an explicit fallthrough: wrong argument shapes
   produce a Failure instead of an unevaluated call. *)
MathemeCompile[source : (_String | _TypstForm), opts___] :=
  Handle[_Failure] @ compileChecked[source, {opts}];

MathemeCompile[___] :=
  fallthroughFailure[MathemeCompile,
    "a Typst source String or TypstForm expression followed by option rules"];
