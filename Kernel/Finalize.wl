(* ::Package:: *)
(* Runs last under PackageInitialize: declare argument patterns and seal public
   symbols. Doing this after every source file has been read avoids protecting
   symbols before their definitions are installed. *)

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
