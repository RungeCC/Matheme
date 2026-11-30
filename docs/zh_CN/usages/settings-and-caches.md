---
title: "设置与缓存"
date: "2026-11-29"
status: "current"
lang: zh_CN
---

# 设置与缓存

设置是进程级的，影响后续所有编译调用。配置不读取环境变量——宿主语言无法可靠观察环境，也无法区分遗留值与显式设定；请通过 `SetMatheme` 修改。

```wolfram
SetMatheme[]                                              (* 查看当前有效设置 *)
SetMatheme["SystemFonts" -> False, "FontPaths" -> {"D:/fonts"}];
MathemeQueryFonts[<|"Family" -> "libertinus"|>];
MathemeQueryPackages[<|"Name" -> "cetz"|>];
ClearMathemeCache["Fonts"];
```

## 1. 设置键

| 键 | 默认 | 含义 |
| --- | --- | --- |
| `"FontPaths"` | `{}` | 额外字体目录，优先级最高 |
| `"SystemFonts"` | `True` | 是否扫描系统字体 |
| `"EmbeddedFonts"` | `True` | 是否使用 Typst 内置字体（Libertinus、New Computer Modern、DejaVu Sans Mono） |
| `"PackagePath"` | `Null` | 包数据目录；`Null` 使用 Typst 平台默认路径 |
| `"PackageCache"` | `Null` | 包缓存目录；`Null` 使用 Typst 平台默认路径 |
| `"Proxy"` | `Null` | 下载代理 URL；空字符串或 `Null` 表示直连且忽略环境代理 |
| `"Downloads"` | `False` | 是否允许不带逐次 opt-in 的下载 |

`SetMatheme[]` 返回有效设置 Association，其中还包含只读的 `"HostFontPaths"`（宿主应用提供的字体目录，由桥接层拥有，不属于用户补丁）。

`SetMatheme[key -> val, ...]` 返回 `<|"Changed" -> <|"Fonts" -> …, "Packages" -> …, "Downloads" -> …|>, "Settings" -> …|>`。`Null` 把单个字段重置为内置默认值；`ResetMatheme[]` 重置全部用户字段。字体相关设置变化会推进字体 generation，自动使 `matheme-graphics` 侧的缓存在下次导出时失效。

## 2. 查询

### 字体：`MathemeQueryFonts`

只读缓存元数据，不加载字体文件。

| 过滤器 | 含义 |
| --- | --- |
| `"Family"` | 字体族名 |
| `"Source"` | 来源（枚举值） |
| `"Resident"` | 是否已驻留 |
| `"Character"` | 包含指定字符 |
| `"Offset"` / `"MaxResults"` | 分页；`"MaxResults" -> All` 返回全部 |

默认 `"MaxResults" -> 50`，避免一次把完整字体表经 WSTP 传回。

### 包：`MathemeQueryPackages`

查询本地与 Universe 包元数据。

| 过滤器 | 含义 |
| --- | --- |
| `"Name"` / `"Namespace"` / `"Version"` | 按名称、命名空间、版本过滤 |
| `"Origin"` | 来源（枚举值） |
| `"Offset"` / `"MaxResults"` | 分页，默认 50 |
| `"AllowDownloads"` | 查询时是否允许下载 |
| `"Refresh"` | 是否刷新 Universe 索引 |

两个查询端点有各自独立的参数模型与结果结构，互不共享过滤器。

## 3. 缓存生命周期

| 函数 | 作用 |
| --- | --- |
| `MathemeWarmup[opts]` | 预热 `"Fonts"`、`"Packages"`、`"PackageIndex"` 缓存（默认全部） |
| `MathemeReloadFonts[]` | 重新扫描字体来源，返回各来源的 face 计数 |
| `MathemeReloadPackages[]` | 重建包加载器并清除 Universe 索引缓存 |
| `ClearMathemeCache[targets]` | 清除 `"Fonts"`、`"Packages"`、`"Memoization"` 或 `All`，不卸载共享库 |
| `MathemeClose[]` | 清空缓存、关闭 WSTP 链接并卸载 DLL |

```wolfram
MathemeWarmup["Fonts" -> True, "Packages" -> False];
MathemeReloadFonts[]    (* <|"Fonts" -> …, "FontCounts" -> <|"Custom" -> …, "Host" -> …, "Embedded" -> …, "System" -> …, "Total" -> …|>|> *)
ClearMathemeCache[All];
```

共享库第一次调用时惰性加载。`MathemeClose[]` 释放 DLL，重新构建库之前应先调用；下一次调用会重新加载，并恢复原生 `TypstForm` 快路径。

`MathemeVersion[]` 返回 Matheme、Typst、LibraryLink 与 WSTP 的版本信息。
