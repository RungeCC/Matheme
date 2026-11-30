---
title: "内部说明总览"
date: "2026-11-29"
status: "current"
lang: zh_CN
---

# 内部说明总览

本文描述实现结构，面向维护者。公开行为以 [使用说明](../usages/index.md) 和源码 rustdoc 为准。

## 1. 分层

```
┌──────────────────────────────────────────────────────────────┐
│ Wolfram 用户代码                                             │
│   MathemeCompile / TypstForm / SetMatheme / …                │
├──────────────────────────────────────────────────────────────┤
│ Kernel/  —— WL 包                                            │
│   init.wl（加载器）Errors.wl（模板/warning）Core.wl（桥接）   │
│   Compile.wl（编译与矢量结果）TypstForm.wl  Completions.wl      │
├──────────────────────────────────────────────────────────────┤
│ WSTP LibraryFunction —— 单个 LinkObject 函数 matheme_call    │
├──────────────────────────────────────────────────────────────┤
│ crates/matheme —— action 表、参数解码、统一结果信封           │
├──────────────┬──────────────┬──────────────┬─────────────────┤
│ matheme-world│ matheme-box  │matheme-graphics │ matheme-wl   │
│ Typst World  │ Box → Typst  │ Frame → Graphics│ Expr 子集     │
│ 字体/包/缓存  │ 原生渲染器    │ 几何/字形/LRU   │ 解码器        │
├──────────────┴──────────────┴──────────────┴─────────────────┤
│ matheme-wstp —— WSTP 链接封装、内核会话、安装探测              │
└──────────────────────────────────────────────────────────────┘
```

`matheme-wl` 刻意不依赖 Typst World 与 WSTP 传输，只提供对原始表达式的零拷贝包装；`matheme-world` 不认识 Wolfram Language，宿主字体路径由桥接层通过 `settings::set_host_font_paths` 注入。这条边界使得两端可以独立测试。

## 2. crate 职责

| crate | 职责 |
| --- | --- |
| `matheme` | 唯一的 cdylib。导出 `matheme_call`，`wl_actions!` 声明 action 名、参数结构体与 handler，`wl_args!` 声明解码器。 |
| `matheme-world` | 进程级设置与缓存、字体扫描、包加载、Typst world 构造、编译/导出/求值、查询与诊断。 |
| `matheme-wl` | Wolfram `Expr` 子集、`Normal`、`Entry`/`Rule`、`Symbol`、模板值与组合解码器。 |
| `matheme-box` | Wolfram Box → Typst 的静态并行渲染器；无法执行的选项/盒子报 `Unsupported`，由 WL 参考渲染器接管。 |
| `matheme-graphics` | Typst `PagedDocument` → 宿主无关矢量 IR，再编码为 `` System`Graphics ``；含 winding、笔画包围盒与字形缓存。 |
| `matheme-wstp` | WSTP 链接封装、持久 `KernelSession`、协议符号与 Wolfram 安装探测。供 `matheme` 与 `matheme-cli` 共用。 |
| `matheme-cli` | 独立命令行前端，通过 WSTP 与 Wolfram Kernel 通信，用于开发调试。 |

## 3. 一次编译调用

1. Wolfram 侧 `Kernel/Compile.wl` 收集选项，做选项名、类型与格式冲突检查，必要时套用 `TypstTemplate`；
2. `Kernel/Core.wl` 把参数装配为 `<|"Action" -> "compile", "Arguments" -> …|>` 信封，惰性加载共享库并调用；
3. `matheme::call::serve` 解析信封并注入宿主字体路径，执行 action；`"AllowDownloads"` 的逐次放行由 `matheme-world` 的编译入口处理；
4. `matheme-world` 构造/复用 world，运行 Typst 编译、导出与 `Evaluate`，收集诊断；
5. `matheme-graphics` 在 `"Graphics"` 格式下直接从 `Frame` 树生成矢量表达式；
6. 结果以统一 Association 写回；`Kernel/Core.wl` 发出 warning 消息，把失败映射为用 `Kernel/Errors.wl` 模板构造的 ErrorTools `Failure`。

细节见 [WL 层](wl-layer.md) 与 [WSTP 桥接协议](bridge.md)。

## 4. 不变量与边界

- **单一入口**：Rust 侧只导出一个 LinkObject 函数，所有动作走同一条信封/结果管线。
- **单一真相源**：action 名、参数结构、宿主字体需求在 `wl_actions!` 中声明；`Kernel/Core.wl` 的 `$displayNames` 必须有对应 key。参数模式经 schema 生成器导出到 `Kernel/ArgumentTypes.wl`。
- **静态盒表一致性**。`matheme-box` 嵌入 `tables.json`。哈希不匹配且可以使用 Wolfram 时，构建脚本会重新生成快照。若记录的哈希仍与源文件不符，构建会失败。
- **原生/回落分工**：`matheme-box` 执行不了的选项或盒子必须显式报 `Unsupported`，不能静默忽略；WL 参考渲染器保证语义等价。
- **缓存失效**：字体设置变化推进 generation，使 `matheme-graphics` 的派生缓存自动失效。
