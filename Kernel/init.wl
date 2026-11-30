(* ::Package:: *)
(* SPF loader. PackageInitialize scans every .wl under Kernel/ (three levels
   deep). Each source file declares its own PackageExported / PackageScoped /
   PackageImport symbols; undeclared helpers stay private to their file.
   Three files are excluded from the scan:
     - CompletionData.wl is generator-only input, not runtime code;
     - TypstForm/NativeCapabilities.wl is generated and loaded conditionally
       by TypstForm.wl via Get;
     - Completions.wl must run after the package is finalized, in the caller's
       context, so it is loaded explicitly at the end of this loader.
   Finalize.wl runs last and seals the public API. *)

(* IgnoreFiles rejects names that do not exist, so only list the generated
   capability file when the generator has actually produced it. Keep every
   symbol local to avoid leaking names from the loader into Global`. *)
Module[{dir = DirectoryName[$InputFileName], ignored},
  (* A reload must drop protected public/package symbols first, otherwise SPF
     cannot re-install their definitions. File-local private symbols are
     overwritten when PackageInitialize reads their files again. *)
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
    "IgnoreFiles" -> ignored,
    "LoadLastFiles" -> "Finalize.wl"
  |>];
];

(* FrontEnd completions register in the caller's context, after the package
   context has been finalized. *)
Get[FileNameJoin[{DirectoryName[$InputFileName], "Completions.wl"}]];
