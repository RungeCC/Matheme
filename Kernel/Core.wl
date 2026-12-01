(* ::Package:: *)

(* SPF declarations for this file. Only symbols genuinely shared with
   other source files are listed here; every other helper stays private
   to this file. *)
PackageImport["Wolfram`ErrorTools`"]
PackageExported[{
  MathemeClose
}]
PackageScoped[{
  $argumentTypes, $call, $displayNames, $library, $libraryFileName, callFunction, callUnchecked,
  checkArgumentTypes, checkOptionRules, checkedArgumentRules, customWarningHandlerQ,
  emitWarnings, enumOption, loadFunctions, warningDiagnostics
}]

(* Core WSTP bridge, library lifecycle, and diagnostics.
   An SPF source file: cross-file helpers are declared PackageScoped here;
   the rest stay private to this file. Failure tags, templates, and warning
   emission live in Errors.wl. *)

$displayNames = <|
  "compile" -> "MathemeCompile",
  "boxesToTypst" -> "BoxesToTypst",
  "version" -> "MathemeVersion",
  "settings" -> "SetMatheme",
  "setSettings" -> "SetMatheme",
  "resetSettings" -> "ResetMatheme",
  "warmup" -> "MathemeWarmup",
  "reloadFonts" -> "MathemeReloadFonts",
  "reloadPackages" -> "MathemeReloadPackages",
  "queryFonts" -> "MathemeQueryFonts",
  "queryPackages" -> "MathemeQueryPackages",
  "clearCache" -> "ClearMathemeCache",
  "close" -> "MathemeClose"
|>;

$libraryFileName = Switch[$OperatingSystem,
  "Windows", "matheme.dll",
  "MacOSX", "matheme.dylib",
  _, "matheme.so"
];

(* Installed paclets keep LibraryResources next to Kernel/. Source-tree calls
   load the SPF package through Kernel/init.wl and use the assembled library
   under output/. *)
$libraryRoot = DirectoryName[$InputFileName, 2];
$library = First[
  Select[
    {
      FindLibrary["matheme"],
      FileNameJoin[{$libraryRoot, "LibraryResources", $SystemID, $libraryFileName}],
      FileNameJoin[{$libraryRoot, "output", "Matheme", "LibraryResources",
        $SystemID, $libraryFileName}]
    },
    StringQ[#] && FileExistsQ[#] &
  ],
  FileNameJoin[{$libraryRoot, "LibraryResources", $SystemID, $libraryFileName}]
];

(* One exported LinkObject LibraryFunction handles all actions. Load lazily so
   MathemeClose can unload the shared library and later calls reload it. *)
$call = Null;

loadFunctions[] := Module[{fn},
  If[Head[$call] === LibraryFunction,
    True,
    (* A missing DLL is reported as a Failure by callUnchecked, not as a raw
       LibraryFunction message. Other load errors are left visible. *)
    fn = Quiet[
      LibraryFunctionLoad[$library, "matheme_call", LinkObject, LinkObject],
      LibraryFunction::noopen
    ];
    If[Head[fn] === LibraryFunction,
      $call = fn;
      True,
      False
    ]
  ]
];

optionName[name_String] := name;
optionName[name_Symbol] := SymbolName[Unevaluated[name]];
optionName[_] := None;

enumOption[names_List] := _String ? (StringMatchQ[#, Alternatives @@ names, IgnoreCase -> True] &);

checkOptionRules[raw_List, allowed_List] := Module[{rules = Flatten[raw], names, unknown},
  If[!AllTrue[rules, MatchQ[#, _Rule | _RuleDelayed] &],
    raiseCallError["Expected option rules."]
  ];
  names = optionName /@ (First /@ rules);
  unknown = Complement[names, allowed];
  If[unknown =!= {},
    raiseCallError["Unknown option(s) `Names`.", <|"Names" -> unknown|>]
  ];
  {rules, names}
];

checkArgumentTypes[action_String, args_Association] := With[{types = $argumentTypes[action]},
  KeyValueMap[
    Function[{name, value}, With[{pattern = types[name]},
      If[!MatchQ[value, pattern],
        raiseCallError["Invalid type for option `Name`. Expected `Type`.",
          <|"Name" -> name, "Type" -> ToString[pattern, InputForm]|>]
      ]
    ]],
    args
  ]
];

diagnosticText[diag_Association] := With[
  {loc = Lookup[diag, "Location", None], message = Lookup[diag, "Message", ""]},
  If[AssociationQ[loc],
    StringRiffle[
      {Lookup[loc, "File", "?"], ToString[Lookup[loc, "Line", 0]],
       ToString[Lookup[loc, "Column", 0]]}, ":"] <> ": " <> message,
    message]
];

(* Warnings reach the caller through a sink chosen by the public API. The
   default (Automatic) issues MathemeDiagnostic::warning messages; "Print" and
   "Notebook" render severity-coloured Code cells the way RungeCC/Morphe's
   Typst error handlers do; "Failure" is escalated by callUnchecked once the
   call itself succeeded; None / "Quiet" suppresses them; any other value is a
   custom function applied to the warning associations. *)
warningDiagnostics[diagnostics_] := Select[
  If[ListQ[diagnostics], diagnostics, {}],
  AssociationQ[#] && Lookup[#, "Severity", None] === "Warning" &
];

diagnosticCell[text_String, opts___Rule] := Cell[
  text,
  "Code",
  opts,
  CellFrame -> 0.5,
  CellFrameColor -> GrayLevel[0.5, 0.25],
  CellFrameMargins -> {{10, 10}, {8, 8}}
];

warningCell[diag_Association] := diagnosticCell[
  diagnosticText[diag], Editable -> False, Background -> RGBColor[1., 0.95, 0.75]
];

frontEndAvailableQ[] := TrueQ[$Notebooks] || MatchQ[Quiet[$FrontEnd], _FrontEndObject];

printDiagnostics[diagnostics_List] := Scan[CellPrint[warningCell[#]] &, diagnostics];

notebookDiagnostics[diagnostics_List] := If[frontEndAvailableQ[],
  CreateDocument[warningCell /@ diagnostics,
    WindowTitle -> "Matheme warnings",
    WindowSize -> {600, All},
    WindowMargins -> {{Automatic, 5}, {5, Automatic}}],
  printDiagnostics[diagnostics]
];

emitWarnings[_, {}, _] := Null;
emitWarnings[operation_String, diagnostics_List, Automatic | "Message"] :=
  Scan[Function[diag, issueWarning[operation, diagnosticText[diag]]], diagnostics];
emitWarnings[_, _, None | "Quiet"] := Null;
emitWarnings[_, diagnostics_List, "Print"] := printDiagnostics[diagnostics];
emitWarnings[_, diagnostics_List, "Notebook"] := notebookDiagnostics[diagnostics];
emitWarnings[_, _, "Failure"] := Null;
(* A custom handler is either a pure function or a symbol with a definition,
   e.g. f[diags_] := ... . An undefined symbol would silently swallow every
   warning, so an unevaluated application is reported instead. *)
customWarningHandlerQ[handler_] := MatchQ[handler, _Function] ||
  (MatchQ[handler, _Symbol] && !MemberQ[{Automatic, None}, handler]);

emitWarnings[_, diagnostics_List, handler_] /; customWarningHandlerQ[handler] := Module[{applied},
  applied = handler[diagnostics];
  If[Head[applied] === handler && Length[DownValues[handler]] === 0,
    raiseCallError[
      "\"WarningHandler\" `Name` is neither a defined function nor a built-in handler.",
      <|"Name" -> ToString[handler, InputForm]|>]
  ];
  applied
];
emitWarnings[_, _, other_] := raiseCallError[
  "\"WarningHandler\" must be Automatic, None, \"Message\", \"Print\", \"Notebook\", \"Failure\", or a function; got `Value`.",
  <|"Value" -> other|>
];

(* Extra fields attached to a backend Failure by its template. *)
backendFailureExtras[operation_, result_] := Join[
  <|
    "Message" -> Lookup[result, "Message", "unknown error"],
    "Operation" -> operation,
    "ErrorKind" -> Lookup[result, "ErrorKind", "Library"],
    "Diagnostics" -> Lookup[result, "Diagnostics", {}]
  |>,
  KeyTake[result, {"FormattedCell"}]
];

(* `operation` names the public function that owns the call, so a shared action
   such as "compile" reports MathemeToGraphics when MathemeToGraphics asked for
   it. *)
callUnchecked[name_String, arguments_Association, warningSink_ : Automatic, operation_ : Automatic] := Module[
  {result, report, warnings, status, op},
  op = Replace[operation, Automatic :> Lookup[$displayNames, name, name]];
  If[!loadFunctions[],
    raiseLibraryError["Could not load the matheme library: `Library`.",
      <|"Library" -> $library|>]
  ];
  result = $call[<|"Action" -> name, "Arguments" -> arguments|>];
  If[!AssociationQ[result],
    (* A transport failure can leave the cached LibraryFunction unusable.
       Cleanup is best effort; the transport error is reported as a Failure. *)
    If[Head[$call] === LibraryFunction, Quiet[LibraryFunctionUnload[$call]]; $call = Null];
    raiseLibraryError["The matheme library returned an unexpected result for `Operation`.",
      <|"Operation" -> op|>,
      <|"Result" -> result|>]
  ];
  report = Lookup[result, "DiagnosticReport", None];
  If[StringQ[report] && StringTrim[report] =!= "",
    AssociateTo[result, "FormattedCell" -> DisplayForm[diagnosticCell[report]]]
  ];
  status = Lookup[result, "Status", "Error"];
  warnings = warningDiagnostics[Lookup[result, "Diagnostics", {}]];
  If[status === "Success" && warningSink === "Failure" && warnings =!= {},
    raiseWarningsAsFailure[op, Length[warnings], KeyTake[result, {"Diagnostics", "FormattedCell"}]]
  ];
  emitWarnings[op, warnings, Replace[warningSink, "Failure" -> Automatic]];
  If[status =!= "Success",
    raiseBackendError[op, Lookup[result, "Message", "unknown error"],
      Lookup[result, "ErrorKind", "Library"], backendFailureExtras[op, result]]
  ];
  KeyDrop[result, {"Status", "DiagnosticReport"}]
];

(* Every public call goes through the same pipeline: success returns the
   association without its internal Status field, failure returns a Failure. *)
callFunction[name_String] := callFunction[name, <||>];
callFunction[name_String, arguments_Association] :=
  Handle[_Failure] @ callUnchecked[name, arguments];

checkedArgumentRules[action_String, raw_List] :=
  Handle[_Failure] @ Module[{rules, names, args},
    {rules, names} = checkOptionRules[raw, Keys[$argumentTypes[action]]];
    names = DeleteDuplicates[names];
    args = If[names === {}, <||>, AssociationThread[names, OptionValue[rules, names]]];
    checkArgumentTypes[action, args];
    callUnchecked[action, args]
  ];

(* Close is deliberately best effort: a failure here must not mask the error
   that caused the shutdown. It is reported as a warning, never swallowed, and
   only the unload's own expected message is suppressed. *)
MathemeClose[] := (
  If[Head[$call] === LibraryFunction,
    With[{res = callFunction["close"]},
      If[FailureQ[res], issueWarning["MathemeClose", res["Message"]]]
    ];
    Quiet[LibraryFunctionUnload[$call]];
    $call = Null
  ];
);
