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

   Load suites that rasterize content in a dedicated command-line kernel,
   before the first Rasterize/ImportByteArray PDF call. *)

BeginPackage["MathemeTestCleanFrontEnd`"];

InstallCleanTestFrontEnd::usage =
  "InstallCleanTestFrontEnd[] starts an isolated FrontEnd in a dedicated command-line kernel and returns its preferences directory, or $Failed.";
InstallCleanTestFrontEnd::failed =
  "Cannot use an isolated FrontEnd (`1`). Run the rasterization suite in a fresh command-line kernel.";

Begin["`Private`"];

(* Several suites can reuse the same isolated FrontEnd in one test kernel. *)
If[!ValueQ[$directory], $directory = None];
If[!ValueQ[$link], $link = None];

InstallCleanTestFrontEnd[] := Module[{result, dir, links},
  (* An implicit FrontEnd can leave $FrontEnd set to Null, but has an open
     WSTP link. The parent link alone is normal for wolframscript. *)
  links = DeleteCases[Links[], $ParentLink];
  If[TrueQ[$Notebooks] || MatchQ[Quiet[$FrontEnd], _FrontEndObject],
    Message[InstallCleanTestFrontEnd::failed, "a FrontEnd is attached"];
    Return[$Failed]
  ];
  If[links === {$link} && StringQ[$directory] && DirectoryQ[$directory],
    Return[$directory]
  ];
  If[links =!= {},
    Message[InstallCleanTestFrontEnd::failed, "the kernel already has an active WSTP link"];
    Return[$Failed]
  ];

  dir = Quiet[CreateDirectory[]];
  If[Head[dir] =!= String,
    Message[InstallCleanTestFrontEnd::failed, "cannot create preferences directory"];
    Return[$Failed]
  ];

  result = Quiet[Developer`InstallFrontEnd[
    Developer`LaunchFlags -> {"-preferencesDirectory", dir},
    Developer`ForceLaunch -> True
  ]];

  If[Head[result] =!= LinkObject,
    Message[InstallCleanTestFrontEnd::failed, ToString[result]];
    Return[$Failed]
  ];

  $directory = dir;
  $link = result;
  dir
];

End[];
EndPackage[];
