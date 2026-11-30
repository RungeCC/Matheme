(* ::Package:: *)
(* SPF loader. PackageInitialize scans every .wl under Kernel/ (three levels
   deep), so CompletionData.wl (generator-only) and the generated
   NativeCapabilities.wl (loaded conditionally by TypstForm.wl) are excluded.
   Completions.wl is also excluded: it must run after the package context is
   finalized, in the caller's context, not as an SPF source file. *)

(* IgnoreFiles rejects names that do not exist, so only list the generated
   capability file when the generator has actually produced it. Keep every
   symbol local to avoid leaking names from the loader into Global`. *)
Module[{dir = DirectoryName[$InputFileName], ignored},
  (* A reload must drop protected public/package symbols first, otherwise SPF
     cannot re-install their definitions. File-local private symbols are
     recreated from scratch by PackageInitialize, so they need no clearing. *)
  If[MemberQ[$Packages, "Runge`Matheme`"],
    Quiet[Runge`Matheme`MathemeClose[]];
    Unprotect["Runge`Matheme`*", "Runge`Matheme`PackageScope`*"];
    ClearAll["Runge`Matheme`*", "Runge`Matheme`PackageScope`*"]
  ];

  ignored = {"CompletionData.wl", "Completions.wl"};
  If[FileExistsQ[FileNameJoin[{dir, "TypstForm", "NativeCapabilities.wl"}]],
    AppendTo[ignored, "TypstForm/NativeCapabilities.wl"]
  ];
  PackageInitialize["Runge`Matheme`", <|
    "HiddenImports" -> {"Wolfram`ErrorTools`"},
    "IgnoreFiles" -> ignored,
    "LoadFirstFiles" -> "Declarations.wl",
    "LoadLastFiles" -> "Finalize.wl"
  |>];
];

(* FrontEnd completions register after EndPackage, in the caller's context. *)
Get[FileNameJoin[{DirectoryName[$InputFileName], "Completions.wl"}]];
