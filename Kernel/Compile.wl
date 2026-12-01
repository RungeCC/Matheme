(* ::Package:: *)

(* SPF declarations for this file. Only symbols genuinely shared with
   other source files are listed here; every other helper stays private
   to this file. *)
PackageImport["Wolfram`ErrorTools`"]
PackageExported[{
  MathemeCompile, MathemeToGraphics
}]

(* Compilation pipeline, Typst templates, and vector result handling for
   MathemeCompile / MathemeToGraphics. An SPF source file: every helper here is
   private to this file.

   The two entry points share the low-level plumbing (compileSource,
   applyTemplate, normalizeTimestamp, callUnchecked) but not their contracts:
   MathemeCompile returns whatever "Format" asks for, while MathemeToGraphics
   owns a graphics-specific template set, a page setup built from the notebook
   palette, and a single-page promise. *)

(* ------------------------------------------------------------------------ *)
(* Templates                                                                *)
(* ------------------------------------------------------------------------ *)

typstPageSetup[fill_String] :=
  "#set page(width: auto, height: auto, margin: 0pt, fill: " <> fill <> ")\n";

escapeTypstString[text_String] := StringReplace[text, {"\\" -> "\\\\", "\"" -> "\\\""}];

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

(* MathemeToGraphics: one vector Graphics page, produced from a template set of
   its own rather than MathemeCompile's.
 *
 * The contract is deliberately narrower than MathemeCompile's:
 *   - the page always hugs its content (width/height auto, no margin), so the
 *     call can promise exactly one page. A source that produces more is a
 *     backend-reported error, not a multi-page result;
 *   - the template registry below is graphics-specific and is selected from
 *     the source head, so a String is Typst markup, TypstForm[...] is Typst
 *     math, and TeXForm[...] is TeX math handed to mitex;
 *   - Background and Foreground default to the notebook's colors.
 *     FontSize and FontFamily can override Typst's text settings;
 *   - Magnification is applied here, by scaling ImageSize: native frames are
 *     resolution independent (Thickness is a fraction of the plot width and
 *     glyphs are paths), so scaling the viewport magnifies everything at once;
 *   - warnings follow the "WarningHandler" option, while a fatal error always
 *     comes back as a Failure.
 *)

(* ------------------------------------------------------------------------ *)
(* MathemeToGraphics: options                                               *)
(* ------------------------------------------------------------------------ *)

$graphicsOptionDefaults = {
  "Inputs" -> <||>,
  "BasePath" -> Automatic,
  "AllowDownloads" -> False,
  "TypstTemplate" -> Automatic,
  "Format" -> "Graphics",
  "Background" -> Automatic,
  "Foreground" -> Automatic,
  "FontSize" -> Automatic,
  "FontFamily" -> Automatic,
  "Magnification" -> 1,
  "WarningHandler" -> Automatic,
  "CreationTimestamp" -> Automatic,
  "Features" -> {},
  "Evaluate" -> None
};
Options[MathemeToGraphics] = $graphicsOptionDefaults;
$graphicsOptionNames = Keys[$graphicsOptionDefaults];

(* Options decoded by the backend "compile" action. Everything else is consumed
   by this file; "Format" is validated against the vector subset separately. *)
$graphicsBackendOptions =
  {"Inputs", "BasePath", "AllowDownloads", "CreationTimestamp", "Features", "Evaluate"};

$graphicsFormats = <|"graphics" -> "graphics", "vector" -> "graphics", "svg" -> "svg", "pdf" -> "pdf"|>;

raiseGraphicsFormatError[value_] := raiseCallError[
  "\"Format\" must be \"Graphics\", \"SVG\", or \"PDF\"; got `Value`.",
  <|"Value" -> value|>
];

normalizeGraphicsFormat[format_String] := Module[{key = ToLowerCase[format]},
  If[KeyExistsQ[$graphicsFormats, key], $graphicsFormats[key], raiseGraphicsFormatError[format]]
];
normalizeGraphicsFormat[other_] := raiseGraphicsFormatError[other];

$graphicsWarningHandlers = {"Message", "Print", "Notebook", "Failure", "Quiet"};

raiseWarningHandlerError[value_] := raiseCallError[
  "\"WarningHandler\" must be Automatic, None, \"Message\", \"Print\", \"Notebook\", \"Failure\", \"Quiet\", or a function; got `Value`.",
  <|"Value" -> value|>
];

normalizeWarningHandler[Automatic] := Automatic;
normalizeWarningHandler[None] := None;
normalizeWarningHandler[handler_String] := Module[{canonical},
  canonical = SelectFirst[$graphicsWarningHandlers,
    StringMatchQ[handler, #, IgnoreCase -> True] &, $Failed];
  If[canonical === $Failed, raiseWarningHandlerError[handler]];
  canonical
];
normalizeWarningHandler[handler_] := If[customWarningHandlerQ[handler],
  handler,
  raiseWarningHandlerError[handler]
];

normalizeMagnification[Automatic] := 1;
normalizeMagnification[value_] := If[NumericQ[value] && TrueQ[value > 0],
  N[value],
  raiseCallError["\"Magnification\" must be a positive number; got `Value`.",
    <|"Value" -> value|>]
];

(* ------------------------------------------------------------------------ *)
(* MathemeToGraphics: templates                                             *)
(* ------------------------------------------------------------------------ *)

graphicsMiTeXBody[fnName_String] := Function[source,
  mitexImport[fnName] <> "#" <> fnName <> "(\"" <> escapeTypstString[source] <> "\")"];

(* Each body receives the rendered source and returns the page content. The
   page setup is prepended separately so one place owns the single-page
   contract and the palette. *)
$graphicsTemplateBodies = <|
  "Math" -> Function[source, "$ " <> source <> " $"],
  "InlineMath" -> Function[source, "$" <> source <> "$"],
  "Content" -> Function[source, source],
  "TeXMath" -> graphicsMiTeXBody["mitex"],
  "TeXInlineMath" -> graphicsMiTeXBody["mi"],
  "TeXContent" -> graphicsMiTeXBody["mitext"]
|>;

(* MathemeCompile's preset names stay valid so an existing call keeps working;
   they now resolve to the graphics bodies above. *)
$graphicsTemplateAliases = <|
  "Equation" -> "Math",
  "InlineEquation" -> "InlineMath",
  "Text" -> "Content",
  "MiTeXEquation" -> "TeXMath",
  "MiTeXInlineEquation" -> "TeXInlineMath",
  "MiTeXText" -> "TeXContent"
|>;

$graphicsTemplateKeys = Join[Keys[$graphicsTemplateBodies], Keys[$graphicsTemplateAliases]];

canonicalGraphicsTemplate[name_String] := Module[{canonical},
  canonical = Replace[name, Normal[$graphicsTemplateAliases]];
  If[MemberQ[Keys[$graphicsTemplateBodies], canonical],
    canonical,
    raiseCallError[
      "Unknown \"TypstTemplate\" `Name`. Available keys: `Keys`.",
      <|"Name" -> name, "Keys" -> StringRiffle[$graphicsTemplateKeys, ", "]|>]
  ]
];

(* The source head picks the default body: a bare String is Typst markup, a
   TypstForm is Typst math, and a TeXForm is TeX math for mitex. *)
defaultGraphicsTemplate[_String] := "Content";
defaultGraphicsTemplate[_TypstForm] := "Math";
defaultGraphicsTemplate[_TeXForm] := "TeXMath";
defaultGraphicsTemplate[_] := "Content";

(* TeXForm[expr] defers TeX generation to Wolfram's own formatter and then hands
   the result to mitex; a String argument is already TeX and is kept verbatim. *)
graphicsSourceText[source : (_String | _TypstForm)] := compileSource[source];
graphicsSourceText[TeXForm[tex_String]] := tex;
graphicsSourceText[TeXForm[expr_]] := Module[{tex = Check[Quiet[ToString[expr, TeXForm]], $Failed]},
  If[!StringQ[tex],
    raiseCallError["Could not convert `Expression` to TeX.", <|"Expression" -> HoldForm[expr]|>]
  ];
  tex
];

(* Typst math stays in Typst and TeX goes through mitex; mixing the two
   silently renders glyph soup, so a preset that names the wrong language is
   rejected. A String source is accepted by every template because only the
   caller knows whether it is Typst markup or TeX. *)
checkTemplateLanguage[source_, canonical_String] := Module[{language},
  language = If[StringStartsQ[canonical, "TeX"], "TeX", "Typst"];
  Which[
    Head[source] === TypstForm && language === "TeX",
      raiseCallError[
        "Template `Template` reads TeX, but the source is a TypstForm; use \"Math\", \"InlineMath\", or \"Content\".",
        <|"Template" -> canonical|>],
    Head[source] === TeXForm && language === "Typst",
      raiseCallError[
        "Template `Template` reads Typst, but the source is a TeXForm; use \"TeXMath\", \"TeXInlineMath\", or \"TeXContent\".",
        <|"Template" -> canonical|>]
  ]
];

renderGraphicsSource[source_, template_, setup_String] := Module[{body, text, canonical},
  text = graphicsSourceText[source];
  body = Replace[template, Automatic :> defaultGraphicsTemplate[source]];
  Which[
    body === None,
      text,
    StringQ[body],
      canonical = canonicalGraphicsTemplate[body];
      checkTemplateLanguage[source, canonical];
      setup <> $graphicsTemplateBodies[canonical][text],
    MatchQ[body, _StringTemplate | _TemplateObject | _Function],
      setup <> requireTemplateString[applyTemplate[body, text]],
    True,
      raiseCallError[
        "\"TypstTemplate\" must be Automatic, None, a built-in name (`Keys`), a template, or a function; got `Type`.",
        <|"Keys" -> StringRiffle[$graphicsTemplateKeys, ", "], "Type" -> Head[body]|>]
  ]
];

(* ------------------------------------------------------------------------ *)
(* MathemeToGraphics: notebook palette and text settings                    *)
(* ------------------------------------------------------------------------ *)

(* Effective notebook colours. CurrentValue covers notebook-level settings,
   AbsoluteOptions resolves values inherited from the stylesheet, and a plain
   Options lookup is the last resort. Without a FrontEnd every probe fails and
   the caller keeps a transparent page and Typst's default ink. *)
notebookStyleValue[option_Symbol] := Module[{nb, value},
  nb = Quiet[Check[EvaluationNotebook[], $Failed]];
  If[Head[nb] =!= NotebookObject, Return[$Failed]];
  value = Quiet[Check[CurrentValue[nb, option], $Failed]];
  If[ColorQ[value], Return[value]];
  value = Replace[Quiet[Check[AbsoluteOptions[nb, option], $Failed]],
    {{(_ -> v_)} :> v, _ :> $Failed}];
  If[ColorQ[value], Return[value]];
  Replace[Quiet[Check[Options[nb, option], $Failed]], {{(_ -> v_)} :> v, _ :> $Failed}]
];

typstColor[color_?ColorQ, alpha_ : Automatic] := Module[{channels, bytes},
  channels = List @@ ColorConvert[color, RGBColor];
  If[alpha =!= Automatic, channels = Append[Take[channels, 3], alpha]];
  bytes = Round[255. Clip[channels, {0., 1.}]];
  "rgb(\"#" <> StringJoin[IntegerString[#, 16, 2] & /@ bytes] <> "\")"
];

(* A hex literal such as "#1e1e1e" is wrapped in rgb() because Typst reads a
   leading # as code; every other String is inserted as a Typst paint
   expression, e.g. "rgb(250, 250, 245)" or "luma(240)". *)
hexPaintQ[paint_String] := StringMatchQ[paint,
  RegularExpression["#(?:[0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})"]];

notebookPaint[option_Symbol] := With[{value = notebookStyleValue[option]},
  If[ColorQ[value], typstColor[value], None]
];
resolvePaint[Automatic, "Background"] := notebookPaint[Background];
resolvePaint[Automatic, "Foreground"] := notebookPaint[FontColor];
resolvePaint[None, _] := None;
resolvePaint[Opacity[alpha_?NumericQ, color_?ColorQ], _] := typstColor[color, alpha];
resolvePaint[color_?ColorQ, _] := typstColor[color];
resolvePaint[paint_String, _] := If[hexPaintQ[paint], "rgb(\"" <> paint <> "\")", paint];
resolvePaint[other_, option_String] := raiseCallError[
  "\"`Option`\" must be Automatic, None, a color, or a Typst paint String; got `Value`.",
  <|"Option" -> option, "Value" -> other|>
];

trimNumber[text_String] := If[StringTake[text, -1] === ".", StringDrop[text, -1], text];
plainNumber[value_?NumericQ] := trimNumber[ToString[NumberForm[N[value], {Infinity, 4}]]];

resolveFontSize[Automatic | None] := None;
resolveFontSize[size_?NumericQ] := If[TrueQ[size > 0],
  plainNumber[size] <> "pt",
  raiseCallError["\"FontSize\" must be a positive number of printer's points; got `Value`.",
    <|"Value" -> size|>]
];
resolveFontSize[other_] := raiseCallError[
  "\"FontSize\" must be Automatic, None, or a number of printer's points; got `Value`.",
  <|"Value" -> other|>
];

resolveFontFamily[Automatic | None] := None;
resolveFontFamily[name_String] := "\"" <> escapeTypstString[name] <> "\"";
resolveFontFamily[names : {__String}] := "(" <> StringRiffle[resolveFontFamily /@ names, ", "] <> ")";
resolveFontFamily[other_] := raiseCallError[
  "\"FontFamily\" must be Automatic, None, a font name String, or a list of font names; got `Value`.",
  <|"Value" -> other|>
];

graphicsPageSetup[args_Association] := Module[
  {fill, textFill, size, family, text},
  fill = resolvePaint[args["Background"], "Background"];
  textFill = resolvePaint[args["Foreground"], "Foreground"];
  size = resolveFontSize[args["FontSize"]];
  family = resolveFontFamily[args["FontFamily"]];
  text = StringRiffle[
    DeleteCases[{
      If[textFill === None, "", "fill: " <> textFill],
      If[size === None, "", "size: " <> size],
      If[family === None, "", "font: " <> family]
    }, ""],
    ", "];
  typstPageSetup[Replace[fill, None -> "none"]] <>
    If[text === "", "", "#set text(" <> text <> ")\n"]
];

(* ------------------------------------------------------------------------ *)
(* MathemeToGraphics: result assembly                                       *)
(* ------------------------------------------------------------------------ *)

validBoundsQ[bounds_] := MatrixQ[bounds, NumericQ] && Dimensions[bounds] === {2, 2};

replaceGraphicsOptions[g_Graphics, overrides_Association] := Graphics[
  First[g], Sequence @@ Normal[Join[Association[Rest[List @@ g]], overrides]]
];

(* SVG/PDF importers report only the page box as PlotRange, which can clip
   descenders. Native "Graphics" results already carry backend bounds; for
   imported pages, union the page box with the content bounds reported by
   AbsoluteOptions and pin ImageSize / padding to that box. *)
uncropGraphics[g_Graphics] := Module[
  {origPR, absOpts, absPR, boxes, x0, x1, y0, y1, w, h},
  origPR = PlotRange /. Options[g, PlotRange];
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
    replaceGraphicsOptions[g, <|
      PlotRange -> {{x0, x1}, {y0, y1}},
      PlotRangePadding -> None,
      ImagePadding -> None,
      ImageSize -> {w, h},
      AspectRatio -> Automatic
    |>],
    issueWarning["MathemeToGraphics",
      "Could not determine numeric PlotRange bounds; falling back to PlotRange -> All."];
    replaceGraphicsOptions[g, <|
      PlotRange -> All,
      PlotRangePadding -> None,
      ImagePadding -> None,
      AspectRatio -> Automatic
    |>]
  ]
];

(* Magnification scales the viewport. Native frames express Thickness as a
   fraction of the plot width and glyphs as paths, so this magnifies strokes,
   glyphs, and spacing together instead of thinning them against a larger
   canvas. Imported SVG/PDF pages carry an ImageSize from uncropGraphics. *)
magnifyGraphics[g_Graphics, 1 | 1.] := g;
magnifyGraphics[g_Graphics, magnification_?NumericQ] := Module[
  {size = ImageSize /. Options[g, ImageSize]},
  If[!MatchQ[size, {_?NumericQ, _?NumericQ}],
    issueWarning["MathemeToGraphics",
      "Cannot apply \"Magnification\" because the graphics has no numeric ImageSize."];
    Return[g]
  ];
  replaceGraphicsOptions[g, <|ImageSize -> magnification * size|>]
];

graphicsListQ[pages_] := ListQ[pages] && AllTrue[pages, MatchQ[#, _Graphics] &];

graphicsPages[result_Association] := Module[{graphics, svg, pdf, imported},
  graphics = Lookup[result, "Graphics", Null];
  If[graphicsListQ[graphics], Return[graphics]];
  svg = Lookup[result, "SVG", Null];
  If[ListQ[svg],
    imported = ImportString[#, {"SVG", "Graphics"}] & /@ svg;
    If[!graphicsListQ[imported],
      raiseCallError["Failed to import SVG output as Graphics."]
    ];
    Return[Map[uncropGraphics, imported]]
  ];
  pdf = Lookup[result, "PDF", Null];
  If[Head[pdf] === ByteArray,
    imported = ImportByteArray[pdf, {"PDF", "PageGraphics"}];
    If[!graphicsListQ[imported], raiseCallError["Failed to import PDF bytes as Graphics."]];
    Return[Map[uncropGraphics, imported]]
  ];
  raiseCallError["MathemeToGraphics received an unsupported compilation result format."]
];

(* The public shape: on a clean single-page result only "Graphics" survives, so
   res[["Graphics", 1]] is the page. Diagnostics, the formatted report, and a
   requested "Evaluate" result are kept because dropping them would lose data
   the caller asked for. *)
graphicsResult[result_Association, magnification_] := Module[{pages = graphicsPages[result]},
  If[Length[pages] =!= 1,
    raiseSinglePageError[Length[pages], KeyTake[result, {"Diagnostics", "FormattedCell"}]]
  ];
  Join[
    <|"Graphics" -> {magnifyGraphics[First[pages], magnification]}|>,
    KeyTake[result, {"Diagnostics", "FormattedCell", "Evaluated"}]
  ]
];

(* ------------------------------------------------------------------------ *)
(* MathemeToGraphics: entry point                                           *)
(* ------------------------------------------------------------------------ *)

toGraphicsChecked[source_, raw_List] := Module[
  {args, backend, format, handler, magnification, setup, rendered},
  args = compileOptions[MathemeToGraphics, raw, $graphicsOptionNames];
  backend = KeyTake[args, $graphicsBackendOptions];
  checkArgumentTypes["compile", backend];
  format = normalizeGraphicsFormat[args["Format"]];
  handler = normalizeWarningHandler[args["WarningHandler"]];
  magnification = normalizeMagnification[args["Magnification"]];
  setup = graphicsPageSetup[args];
  rendered = renderGraphicsSource[source, args["TypstTemplate"], setup];
  graphicsResult[
    callUnchecked["compile",
      Join[backend, <|"Source" -> rendered, "Format" -> format, "SvgForGraphics" -> format === "svg"|>],
      handler, "MathemeToGraphics"],
    magnification
  ]
];

MathemeToGraphics[source : (_String | _TypstForm | _TeXForm), opts___] :=
  Handle[_Failure] @ toGraphicsChecked[source, {opts}];

MathemeToGraphics[___] :=
  fallthroughFailure[MathemeToGraphics,
    "a Typst source String, a TypstForm expression, or a TeXForm expression followed by option rules"];
