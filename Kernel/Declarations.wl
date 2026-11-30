(* ::Package:: *)
(* SPF declarations. Centralized here so every implementation file stays free
   of context boilerplate. Public symbols become Runge`Matheme`*; package-scoped
   symbols shared across files live in Runge`Matheme`PackageScope`.
   File-local helpers need no declaration: SPF makes them private to one file. *)

PackageImport["Wolfram`ErrorTools`"]

PackageExported[{BoxesToTypst, ClearMathemeCache, MakeTypst, MathemeCallError, MathemeClose,
  MathemeCompile, MathemeCompileError, MathemeDiagnostic, MathemeInternalError,
  MathemeLibraryError, MathemeQueryFonts, MathemeQueryPackages,
  MathemeReloadFonts, MathemeReloadPackages, MathemeToGraphics, MathemeToTypst,
  MathemeVersion, MathemeWarmup, ResetMatheme, SetMatheme, TypstForm, TypstRaw,
  TypstTemplate}]

PackageScoped[{
  $argumentTypes, $call, $compileOptionDefaults, $compileOptionNames, $displayNames, $errorTags, $library,
  $libraryFileName, $libraryRoot, $typstActiveConfig, $typstArrows, $typstBasicEscapes, $typstBoxHeads, $typstBoxOptionDefaults,
  $typstBuiltinOperators, $typstCaligraphicLetters, $typstCharMap, $typstCustomOperators, $typstDefaultCharMap,
  $typstDefaultOperatorMap, $typstDoubleStruckLetters, $typstDoubleStruckShorthands, $typstEvalDepth, $typstExprOptionDefaults,
  $typstFormalLetters, $typstGothicLetters, $typstGreekLetters, $typstGreekWords, $typstInCasesCell, $typstInDelimiterDepth,
  $typstInMatrixCell, $typstInQuantityUnit, $typstInfixSpacedOps, $typstLeftDelimiters, $typstMatchingDelimiter,
  $typstMatrixDelimiterSpec, $typstMaxEvalDepth, $typstMiscSymbols, $typstNativeConfigVersion, $typstNativeDiagnostics,
  $typstNativeOptionSchema, $typstNativePatchCache, $typstNoLeadingSpaceBefore, $typstNoTrailingSpaceAfter,
  $typstOperatorMap, $typstOperators, $typstRelations, $typstRightDelimiters, $typstScriptStyleLetters, $typstSemanticDelimiterFunctions,
  $typstSpaces, $typstTemplateMap, $typstTemplateRegistry, applyTemplate, applyTypstStyles, applyUserTemplateRule,
  backendFailureExtras, backendFailureTemplate, buildTypstCharMap, buildTypstOperatorMap, callFailureTemplate,
  callFunction, callUnchecked, checkArgumentTypes, checkOptionRules, checkedArgumentRules, combineHeld, compileChecked,
  compileSource, containsUpValueSymbolQ, convertBox, convertBoxCore, convertBoxNative, convertBuiltinTemplate,
  convertInsideDelim, convertStyleOrCell, convertTemplateBox, delimiterBoxQ, diagnosticText, enumOption,
  escapeTypstString, explicitParenthesizedBoxQ, exprMayHaveMakeTypstQ, fallthroughFailure, findMatchingDelimiterSpan,
  fixWhitespace, formatDelimitedExpr, formatDiagnosticCell, formatMatrixBox, formatMultiLetterIdent, formatPiecewiseBox,
  formatRowElements, formatScriptBaseBox, formatStringToken, formatWolframNumberString, handleUnknownPuaChar,
  handleUnsupportedBox, invalidArgumentsTemplate, invisibleSpacerQ, issueDiagnostics, issueWarning, joinTypstTokens,
  libraryFailureTemplate, loadFunctions, makeBoxesPreprocessed, makeCallFailure, makeFailureTemplate, makeIconizedObject,
  makeMiTeXTemplate, makeScript, makeScriptAlphabet, makeScriptString, mapTypstChar, matrixPaddingSpacerQ,
  nativeConfigPatch, nativeFallback, nativeMapDiff, nativeStateQ, normalizeRuleAssoc, normalizeRuleList,
  normalizeTimestamp, optionName, preprocessChildren, preprocessHeld, puaCodeQ, raiseBackendError, raiseCallError,
  raiseFailure, raiseLibraryError, raiseUnknownTemplate, releaseFailure, resolveTypstConfig, scriptAtEndQ,
  singleGridInsideQ, stripIdentityBoxes, stripOuterQuotes, symbolHasMakeTypstQ, testNextNumber, tightCallPrefixQ,
  toGraphics, tryMakeTypst, typstFormToString, typstTemplateApply, unaryContextTokenQ, uncropGraphics, validBoundsQ,
  validateOutputOptions, withTypstConfig, wolframColorToTypst, wrapPreprocessedResult, wrapRaisedWith
}]
