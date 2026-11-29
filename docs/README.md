---
title: "Matheme Documentation Overview"
date: "2026-11-29"
status: "current"
lang: en
---

# Matheme Documentation Overview

> The Chinese version lives at [zh_CN/README.md](zh_CN/README.md).

This directory contains the documentation for the Wolfram Language side. Public API documentation for the Rust side is written directly in the source and maintained as [rustdoc](https://doc.rust-lang.org/rustdoc/), so it is not kept here.

```sh
cargo doc --no-deps --open   # Generate local Rust API documentation
```

> These Markdown documents are provisional. Wolfram help notebooks will be written later; when that happens, the notebooks will be authoritative, and this directory will remain as source-side documentation.



## Entry Points

| Category | Document | Contents |
| --- | --- | --- |
| Development | [development.md](development.md) | Environment setup, build, test, release workflow, repository layout, and generated files |
| Usage | [usages/index.md](usages/index.md) | Overview of the public Wolfram API and the entry point for topic-based reading |
| Internal | [internal/README.md](internal/README.md) | Architecture, WL package structure, WSTP bridge protocol, and error classification |
