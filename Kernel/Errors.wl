(* ::Package:: *)

(* SPF declarations for this file. Only symbols genuinely shared with
   other source files are listed here; every other helper stays private
   to this file. *)
PackageImport["Wolfram`ErrorTools`"]
PackageExported[{
  MathemeDiagnostic
}]
PackageScoped[{
  fallthroughFailure, issueWarning, makeCallFailure, raiseBackendError, raiseCallError,
  raiseLibraryError
}]

(* Error handling layer for Runge`Matheme`. An SPF source file: shared
   helpers are declared PackageScoped in this file; the rest are private.

   The model follows Wolfram/ErrorTools and the Error.wl design used by
   RungeCC/Morphe: private code raises Failure objects, public entry points
   catch them with Handle[_Failure] and return them normally. Every Failure
   is produced by a template so the tag, message parameters, and auxiliary
   metadata are declared in one place. The ErrorTools version shipped with
   Wolfram 15 has no FailureTemplate API, so the template layer is implemented
   here on top of CreateFailure / Raise / Handle. *)

(* Register the four public failure tags once per package load. *)
Scan[CreateErrorType[#, {}] &,
  {MathemeLibraryError, MathemeCallError, MathemeCompileError, MathemeInternalError}
];

$errorTags = <|
  "Library" -> MathemeLibraryError,
  "Call" -> MathemeCallError,
  "Compile" -> MathemeCompileError,
  "Internal" -> MathemeInternalError
|>;

MathemeDiagnostic::warning = "Matheme `1`: `2`";

(* A template is a native WL data value: it carries a tag, a StringTemplate
   body, and extra fields. Calling the value builds a Failure; raising it is
   done explicitly at the private/public boundary. *)
makeFailureTemplate[tag_, template_String, info_Association : <||>] :=
  mathemeFailureTemplate[<|
    "Tag" -> tag,
    "MessageTemplate" -> template,
    "Information" -> info
  |>];

mathemeFailureTemplate[data_Association][
  params : (_Association | _List) : <||>,
  extra_Association : <||>
] := CreateFailure[data["Tag"], Join[
  <|"MessageTemplate" -> data["MessageTemplate"], "MessageParameters" -> params|>,
  data["Information"],
  extra
]];

(* The single construction path: templates never Raise by themselves, so a
   caller can choose to return the Failure or throw it. *)
releaseFailure[
  template_mathemeFailureTemplate,
  params : (_Association | _List) : <||>,
  extra_Association : <||>
] := template[params, extra];

raiseFailure[
  template_mathemeFailureTemplate,
  params : (_Association | _List) : <||>,
  extra_Association : <||>
] := Raise[releaseFailure[template, params, extra]];

(* Like WrapRaisedWith in newer ErrorTools versions: attach context to any
   Failure raised by the wrapped expression. *)
wrapRaisedWith[template_mathemeFailureTemplate, params : (_Association | _List) : <||>] :=
  Handle[{err_Failure :> raiseFailure[template, params, <|"CausedBy" -> err|>]}];

(* ---- Named templates -------------------------------------------------- *)

callFailureTemplate[template_String, info_Association : <||>] :=
  makeFailureTemplate[MathemeCallError, template,
    Join[<|"ErrorKind" -> "Call"|>, info]];

libraryFailureTemplate[] :=
  makeFailureTemplate[MathemeLibraryError, "Matheme library error: `Detail`",
    <|"ErrorKind" -> "Library"|>];

backendFailureTemplate[kind_String] :=
  makeFailureTemplate[Lookup[$errorTags, kind, MathemeLibraryError],
    "Matheme `Operation` failed: `Detail`", <|"ErrorKind" -> kind|>];

invalidArgumentsTemplate[] :=
  makeFailureTemplate[MathemeCallError,
    "`Function` expects `Expected`.", <|"ErrorKind" -> "Call"|>];

(* ---- Public shorthands used by the rest of the WL layer ---------------- *)

makeCallFailure[template_String, params_Association : <||>] :=
  releaseFailure[callFailureTemplate[template], params];

raiseCallError[template_String, params_Association : <||>] :=
  raiseFailure[callFailureTemplate[template], params];

raiseLibraryError[template_String, params_Association : <||>, extra_Association : <||>] :=
  raiseFailure[libraryFailureTemplate[], <|"Detail" -> TemplateApply[StringTemplate[template], params]|>,
    Join[<|"MessageTemplate" -> template, "MessageParameters" -> params|>, extra]];

raiseBackendError[name_String, detail_String, kind_String, extra_Association : <||>] :=
  raiseFailure[backendFailureTemplate[kind],
    <|"Operation" -> Lookup[$displayNames, name, name], "Detail" -> detail|>, extra];

fallthroughFailure[api_Symbol, expected_String] :=
  releaseFailure[invalidArgumentsTemplate[],
    <|"Function" -> SymbolName[Unevaluated[api]], "Expected" -> expected|>];

(* Warnings are messages, hints stay in the result association, and errors are
   carried by Failure objects. This helper is the only warning channel. *)
issueWarning[name_String, detail_String] :=
  Message[MathemeDiagnostic::warning, name, detail];
