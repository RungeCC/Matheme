Paclet[
  Name -> "Runge/Matheme",
  PublisherID -> "Runge",
  Version -> "0.1.0",
  MathematicaVersion -> "15.0+",
  Description -> "Typst typesetting bridge for the Wolfram Language. Matheme code is Apache-2.0. The bundled Wolfram WSTP library is subject to the MathLink License Agreement (see NOTICE).",
  Creator -> "Runge",
  License -> "Apache-2.0 AND LicenseRef-MathLink",
  Extensions -> {
    {"Kernel", Root -> "Kernel", Context -> {{"Runge`Matheme`", "init.wl"}}},
    {"LibraryResources", Root -> "LibraryResources"},
    (* Merged into the FrontEnd's specialArgFunctions table. *)
    {"AutoCompletionData", Root -> "AutoCompletionData"}
  }
]
