(* ::Package:: *)
(* Self-contained loader shared by every Matheme test suite.

   A suite must not depend on the caller having Get an init.m from a build
   output or from another installation: that silently tests whatever code
   happens to be assembled there. Resolve the checkout root from this file's
   own location and load the kernel sources directly. Backend suites still
   locate the native library through Kernel/Core.wl, which prefers the built
   output/Matheme/LibraryResources for source-tree runs. *)

(* Keep this context outside Runge`Matheme`: Matheme.wl's reload path clears
   every Runge`Matheme`* symbol, which would erase the marker below. *)
Begin["MathemeTestBootstrap`Private`"];

$testRoot = DirectoryName[DirectoryName[$InputFileName]];

(* Always load this checkout's sources, even if some other init.m has already
   loaded a different Matheme build. Guard with a private marker (not with
   $Packages) so repeated Get of several suites in one kernel stays cheap while
   a foreign package can never shadow the code under test. *)
If[!TrueQ[$loadedFromThisCheckout],
  Get[FileNameJoin[{$testRoot, "Kernel", "Matheme.wl"}]];
  $loadedFromThisCheckout = True
];

End[];
