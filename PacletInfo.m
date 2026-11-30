Paclet[
  Name -> "Runge/Matheme",
  PublisherID -> "Runge",
  Version -> "0.1.0",
  MathematicaVersion -> "13.0+",
  Description -> "Typst typesetting bridge for the Wolfram Language.",
  Creator -> "Runge",
  License -> "Apache-2.0",
  Extensions -> {
    {"Kernel", Root -> "Kernel", Context -> {{"Runge`Matheme`", "init.wl"}}},
    {"LibraryResources", Root -> "LibraryResources"},
    (* Merged into the FrontEnd's specialArgFunctions table. *)
    {"AutoCompletionData", Root -> "AutoCompletionData"}
  }
]
