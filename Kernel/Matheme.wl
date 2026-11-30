(* ::Package:: *)

(* Package entry point. Failure handling lives in Errors.wl; compilation and
   vector result handling in Compile.wl; the WSTP bridge in Core.wl. Private
   code raises Failure objects and public functions return them through
   Handle[_Failure]. *)

(* A reload must close any open WSTP link / DLL reference first, then drop
   both public and private symbols before re-defining them. *)
If[MemberQ[$Packages, "Runge`Matheme`"],
  (* Best-effort shutdown: a stale link must not prevent reloading. *)
  Quiet[Runge`Matheme`MathemeClose[]];
  Unprotect["Runge`Matheme`*", "Runge`Matheme`Private`*", "Runge`Matheme`Private`TypstForm`*"];
  ClearAll["Runge`Matheme`*", "Runge`Matheme`Private`*", "Runge`Matheme`Private`TypstForm`*"]
];

BeginPackage["Runge`Matheme`", {"Wolfram`ErrorTools`"}];

MathemeCompile::usage = "MathemeCompile[source, opts] compiles Typst source to \"PDF\", \"SVG\", \"HTML\", or \"Graphics\" (with optional \"Evaluate\", \"Pages\", \"PDFStandard\", \"PDFTags\", \"CreationTimestamp\", \"Features\", \"Inputs\", \"BasePath\", \"AllowDownloads\", and \"TypstTemplate\"). Paged formats return \"Pages\" (exported page count) and \"TotalPages\" (full compiled page count).";
MathemeToGraphics::usage = "MathemeToGraphics[source, opts] compiles Typst source and returns vector Graphics pages (directly from Typst's Frame tree by default, or imported when \"Format\" is \"SVG\" or \"PDF\"). Rejects non-vector formats such as \"HTML\".";
TypstForm::usage = "TypstForm[expr, opts] prints as a customizable Typst math expression representation of expr.";
MathemeToTypst::usage = "MathemeToTypst[expr, opts] converts expr to a Typst math String. Supports customization via \"Form\", \"ExpressionRules\", \"BoxRules\", \"TemplateRules\", \"CharacterRules\", \"OperatorNames\", \"DelimiterStyle\", \"FractionStyle\", \"ConstantStyle\", \"DifferentialStyle\", \"TransposeSymbol\", \"ConjugateStyle\", \"BlackboardStyle\", \"ScriptStyle\", \"MultiLetterStyle\", \"MatrixDelimiter\", \"PreserveStyle\", \"StripContext\", \"UnknownCharacterHandler\", and \"UnsupportedBoxHandler\".";
BoxesToTypst::usage = "BoxesToTypst[boxes, opts] converts a Wolfram Language Box expression to a Typst math String.";
TypstRaw::usage = "TypstRaw[str] embeds a literal Typst math fragment verbatim inside expressions converted by TypstForm or MathemeToTypst.";
TypstTemplate::usage = "TypstTemplate[body] is a Typst source template with tinytemplate value slots: {1}, {2}, ... for already-rendered string arguments and {rest} for the remaining arguments joined by a separator (default \", \"). A literal opening brace is written as \\{. TypstTemplate[body, sep] overrides the separator. It is a native data value, not Wolfram StringTemplate.";
MakeTypst::usage = "MakeTypst[expr] (or MakeTypst[expr, conv]) is an extensible UpValue formatting hook checked by TypstForm and MathemeToTypst before boxing expr.";
MathemeVersion::usage = "MathemeVersion[] returns version metadata for Matheme, Typst, LibraryLink, and WSTP.";
SetMatheme::usage = "SetMatheme[] returns the active compiler settings Association. SetMatheme[key -> val, ...] updates process-wide settings (Null resets a field) and returns <|\"Changed\" -> ..., \"Settings\" -> ...|>.";
ResetMatheme::usage = "ResetMatheme[] restores user settings to defaults and returns <|\"Changed\" -> ..., \"Settings\" -> ...|>";
MathemeReloadFonts::usage = "MathemeReloadFonts[] rescans configured font sources and returns face counts.";
MathemeReloadPackages::usage = "MathemeReloadPackages[] rebuilds the package loader and clears the cached Universe index.";
MathemeWarmup::usage = "MathemeWarmup[opts] eagerly initializes \"Fonts\", \"Packages\", and \"PackageIndex\" caches.";
MathemeQueryFonts::usage = "MathemeQueryFonts[filters] queries cached font metadata without loading font files.";
MathemeQueryPackages::usage = "MathemeQueryPackages[filters] queries cached local and Universe package metadata.";
ClearMathemeCache::usage = "ClearMathemeCache[targets] drops \"Fonts\", \"Packages\", \"Memoization\", or All caches without unloading the library.";
MathemeClose::usage = "MathemeClose[] clears all caches, closes the WSTP link, and unloads the DLL.";

MathemeLibraryError::usage = "MathemeLibraryError is the Failure tag for library load, WSTP transport, or bridge protocol errors.";
MathemeCallError::usage = "MathemeCallError is the Failure tag for invalid arguments, options, or settings.";
MathemeCompileError::usage = "MathemeCompileError is the Failure tag for Typst compilation, export, and evaluation errors.";
MathemeInternalError::usage = "MathemeInternalError is the Failure tag for unexpected internal backend panics or invariant violations.";
MathemeDiagnostic::usage = "MathemeDiagnostic::warning is issued for non-fatal warning diagnostics.";
TypstForm::unspt = "TypstForm of `1` is not supported.";
TypstForm::nativefallback = "Native TypstForm path unavailable (`1` `2` at `3`): `4`; using the WL renderer.";
TypstForm::unkchar = "Unmapped Wolfram private-use character `1` (`2`) encountered in TypstForm; falling back to text literal.";

Begin["`Private`"];

Get[FileNameJoin[{DirectoryName[$InputFileName], "Errors.wl"}]];
Get[FileNameJoin[{DirectoryName[$InputFileName], "Core.wl"}]];
Get[FileNameJoin[{DirectoryName[$InputFileName], "ArgumentTypes.wl"}]];
Get[FileNameJoin[{DirectoryName[$InputFileName], "Compile.wl"}]];

(* ------------------------------------------------------------------------ *)
(* State, queries, and cache lifecycle                                      *)
(* ------------------------------------------------------------------------ *)

MathemeVersion[] := callFunction["version"];

SetMatheme[] := With[{res = callFunction["settings"]},
  If[AssociationQ[res] && KeyExistsQ[res, "Settings"],
    res["Settings"],
    res
  ]
];
SetMatheme[opts__] := checkedArgumentRules["setSettings", {opts}];

ResetMatheme[] := callFunction["resetSettings"];

MathemeReloadFonts[] := callFunction["reloadFonts"];
MathemeReloadPackages[] := callFunction["reloadPackages"];

ClearMathemeCache[] := ClearMathemeCache[All];
ClearMathemeCache["All"] := ClearMathemeCache[All];
ClearMathemeCache[All] := checkedArgumentRules["clearCache", {"Targets" -> All}];
ClearMathemeCache[target_String] := ClearMathemeCache[{target}];
ClearMathemeCache[targets_] := checkedArgumentRules["clearCache", {"Targets" -> targets}];
ClearMathemeCache[other__] := makeCallFailure["ClearMathemeCache expects at most one argument."];

MathemeQueryFonts[filters_Association] := checkedArgumentRules["queryFonts", Normal[filters]];
MathemeQueryFonts[arg___] := checkedArgumentRules["queryFonts", {arg}];

MathemeQueryPackages[filters_Association] := checkedArgumentRules["queryPackages", Normal[filters]];
MathemeQueryPackages[arg___] := checkedArgumentRules["queryPackages", {arg}];

Options[MathemeWarmup] = {"Fonts" -> True, "Packages" -> True, "PackageIndex" -> True};
MathemeWarmup[opts___] := Handle[_Failure] @ Module[
  {rules, args, names = Keys[$argumentTypes["warmup"]]},
  rules = First[checkOptionRules[{opts}, names]];
  args = AssociationThread[names, OptionValue[MathemeWarmup, rules, names]];
  checkArgumentTypes["warmup", args];
  callUnchecked["warmup", args]
];

(* ------------------------------------------------------------------------ *)
(* Package conventions                                                      *)
(* ------------------------------------------------------------------------ *)

Scan[
  Function[f, SyntaxInformation[f] = {"ArgumentsPattern" -> {_, OptionsPattern[]}}],
  {MathemeCompile, MathemeToGraphics, TypstForm, MathemeToTypst, BoxesToTypst}
];
SyntaxInformation[TypstRaw] = {"ArgumentsPattern" -> {_}};
SyntaxInformation[MakeTypst] = {"ArgumentsPattern" -> {_, _.}};
SyntaxInformation[MathemeWarmup] = {"ArgumentsPattern" -> {OptionsPattern[]}};
SyntaxInformation[SetMatheme] = {"ArgumentsPattern" -> {OptionsPattern[]}};
Scan[
  Function[f, SyntaxInformation[f] = {"ArgumentsPattern" -> {}}],
  {MathemeVersion, ResetMatheme, MathemeReloadFonts,
   MathemeReloadPackages, MathemeClose}
];
Scan[
  Function[f, SyntaxInformation[f] = {"ArgumentsPattern" -> {___}}],
  {MathemeQueryFonts, MathemeQueryPackages, ClearMathemeCache}
];

Get[FileNameJoin[{DirectoryName[$InputFileName], "TypstForm.wl"}]];

End[];

(* Public functions and the public failure/message symbols are read-only. *)
Scan[
  SetAttributes[#, {Protected, ReadProtected}] &,
  {MathemeCompile, MathemeToGraphics, TypstForm, MathemeToTypst, BoxesToTypst,
   TypstRaw, MakeTypst,
   MathemeVersion, SetMatheme, ResetMatheme, MathemeReloadFonts,
   MathemeReloadPackages, MathemeWarmup, MathemeQueryFonts,
   MathemeQueryPackages, ClearMathemeCache, MathemeClose}
];
Scan[Protect, {MathemeLibraryError, MathemeCallError, MathemeCompileError,
  MathemeInternalError, MathemeDiagnostic}];

EndPackage[];

(* Register FrontEnd argument completions when loaded via Get["Runge`Matheme`"]
   (which resolves directly to Kernel/Matheme.wl) or via direct Get. *)
Get[FileNameJoin[{DirectoryName[$InputFileName], "Completions.wl"}]];
