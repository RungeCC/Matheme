---
title: "Settings and Caches"
date: "2026-11-29"
status: "current"
lang: en
---

# Settings and Caches

Settings are process-wide and affect all subsequent compilation calls. The configuration does not read environment variables — the host language cannot observe the environment reliably or distinguish stale values from explicit settings; modify it via `SetMatheme`.

```wolfram
SetMatheme[]                                              (* view current effective settings *)
SetMatheme["SystemFonts" -> False, "FontPaths" -> {"D:/fonts"}];
MathemeQueryFonts[<|"Family" -> "libertinus"|>];
MathemeQueryPackages[<|"Name" -> "cetz"|>];
ClearMathemeCache["Fonts"];
```

## 1. Setting keys

| Key | Default | Meaning |
| --- | --- | --- |
| `"FontPaths"` | `{}` | Additional font directories; highest priority |
| `"SystemFonts"` | `True` | Whether to scan system fonts |
| `"EmbeddedFonts"` | `True` | Whether to use Typst's built-in fonts (Libertinus, New Computer Modern, DejaVu Sans Mono) |
| `"PackagePath"` | `Null` | Package data directory; `Null` uses Typst's platform default path |
| `"PackageCache"` | `Null` | Package cache directory; `Null` uses Typst's platform default path |
| `"Proxy"` | `Null` | Download proxy URL; an empty string or `Null` means direct connection, ignoring environment proxies |
| `"Downloads"` | `False` | Whether to allow downloads without a per-call opt-in |

`SetMatheme[]` returns an Association of effective settings that also includes the read-only `"HostFontPaths"` (font directories provided by the host application, owned by the bridge layer and not part of the user patch).

`SetMatheme[key -> val, ...]` returns `<|"Changed" -> <|"Fonts" -> …, "Packages" -> …, "Downloads" -> …|>, "Settings" -> …|>`. `Null` resets a single field to its built-in default; `ResetMatheme[]` resets all user fields. Font-related setting changes advance the font generation, automatically invalidating the `matheme-graphics` cache on the next export.

## 2. Query

### Fonts: `MathemeQueryFonts`

Reads cached metadata only; does not load font files.

| Filter | Meaning |
| --- | --- |
| `"Family"` | Font family name |
| `"Source"` | Source (enum value) |
| `"Resident"` | Whether it is resident |
| `"Character"` | Contains the specified character |
| `"Offset"` / `"MaxResults"` | Pagination; `"MaxResults" -> All` returns everything |

The default is `"MaxResults" -> 50`, which avoids transferring the entire font table over WSTP at once.

### Packages: `MathemeQueryPackages`

Queries local and Universe package metadata.

| Filter | Meaning |
| --- | --- |
| `"Name"` / `"Namespace"` / `"Version"` | Filter by name, namespace, or version |
| `"Origin"` | Source (enum value) |
| `"Offset"` / `"MaxResults"` | Pagination, default 50 |
| `"AllowDownloads"` | Whether downloads are allowed during the query |
| `"Refresh"` | Whether to refresh the Universe index |

The two query endpoints have separate parameter models and result structures; they share no filters.

## 3. Cache lifecycle

| Function | Action |
| --- | --- |
| `MathemeWarmup[opts]` | Warm up the `"Fonts"`, `"Packages"`, and `"PackageIndex"` caches (all by default) |
| `MathemeReloadFonts[]` | Rescan font sources and return the face count for each source |
| `MathemeReloadPackages[]` | Rebuild the package loader and clear the Universe index cache |
| `ClearMathemeCache[targets]` | Clear `"Fonts"`, `"Packages"`, `"Memoization"`, or `All`; does not unload the shared library |
| `MathemeClose[]` | Clear caches, close the WSTP link, and unload the DLL |

```wolfram
MathemeWarmup["Fonts" -> True, "Packages" -> False];
MathemeReloadFonts[]    (* <|"Fonts" -> …, "FontCounts" -> <|"Custom" -> …, "Host" -> …, "Embedded" -> …, "System" -> …, "Total" -> …|>|> *)
ClearMathemeCache[All];
```

The shared library is loaded lazily on first call. `MathemeClose[]` releases the DLL and should be called before rebuilding the library; the next call reloads it and restores the native `TypstForm` fast path.

`MathemeVersion[]` returns version information for Matheme, Typst, LibraryLink, and WSTP.
