(* ::Package:: *)
(* Isolated FrontEnd for rasterization-based tests.

   Rasterize, PDF/SVG page-image import, and several Export paths implicitly
   launch a hidden Wolfram FrontEnd. That process reads the caller's FrontEnd
   preference directory, so the caller's notebook theme, background, and
   custom FrontEnd settings leak into every rasterized pixel. Pinning a few
   Rasterize options masks symptoms but does not isolate the FrontEnd.

   Developer`InstallFrontEnd is the hook used both by UsingFrontEnd and by the
   implicit Rasterize path. Launching it with -preferencesDirectory pointing
   at a private, freshly created directory starts the hidden FrontEnd with a
   pristine "Wolfram Default" theme, independent of the caller's preferences.

   Call InstallCleanTestFrontEnd[] once at the top of any suite that rasterizes
   content, before the first Rasterize/ImportByteArray PDF call. *)

BeginPackage["MathemeTestCleanFrontEnd`"];

InstallCleanTestFrontEnd::usage =
  "InstallCleanTestFrontEnd[] restarts the implicit FrontEnd with a private, empty preferences directory so that Rasterize is independent of the caller's FrontEnd settings. Returns the directory on success, $Failed otherwise.";
InstallCleanTestFrontEnd::failed =
  "Cannot start an isolated FrontEnd (`1`); rasterized comparisons would depend on the caller's preferences.";

Begin["`Private`"];

(* Keep the guard across repeated Get of this file: several suites load it in
   one kernel and must not restart / close a FrontEnd another suite installed. *)
If[!ValueQ[$directory], $directory = None];
If[!ValueQ[$installed], $installed = False];

InstallCleanTestFrontEnd[] := Module[{result, dir},
  If[TrueQ[$installed] && StringQ[$directory] && DirectoryQ[$directory],
    Return[$directory]
  ];

  dir = Quiet[CreateDirectory[]];
  If[Head[dir] =!= String,
    Message[InstallCleanTestFrontEnd::failed, "cannot create preferences directory"];
    Return[$Failed]
  ];

  (* A FrontEnd already attached to this kernel keeps serving implicit
     Rasterize calls, so close it before starting the isolated one. *)
  Quiet[Developer`UninstallFrontEnd[]];

  result = Quiet[Developer`InstallFrontEnd[
    Developer`LaunchFlags -> {"-preferencesDirectory", dir},
    Developer`ForceLaunch -> True
  ]];

  If[Head[result] =!= LinkObject,
    Message[InstallCleanTestFrontEnd::failed, ToString[result]];
    $installed = False;
    Return[$Failed]
  ];

  $directory = dir;
  $installed = True;
  dir
];

End[];
EndPackage[];
