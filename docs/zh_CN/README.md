---
title: "Matheme 文档总览"
date: "2026-11-29"
status: "current"
lang: zh_CN
---

# Matheme 文档总览

本目录收录 Wolfram Language 侧的文档。Rust 侧的公开 API 文档直接写在源码里，以 [rustdoc](https://doc.rust-lang.org/rustdoc/) 形式维护，不放在这里。

```sh
cargo doc --no-deps --open   # 生成本地 Rust API 文档
```

> 这些 Markdown 文档是临时形态。后续会编写 Wolfram 帮助笔记本（help notebooks），届时以笔记本为准，本目录保留为源码侧的说明。

## 入口

| 分类 | 文档 | 内容 |
| --- | --- | --- |
| 开发 | [development.md](development.md) | 环境准备、构建、测试、发布流程，仓库布局与生成文件 |
| 使用 | [usages/index.md](usages/index.md) | 公开 Wolfram API 总览，按主题阅读的入口 |
| 内部 | [internal/README.md](internal/README.md) | 架构、WL 包结构、WSTP 桥接协议与错误分类 |
