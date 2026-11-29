# Repository workflow

- Use Git actively. Inspect `git status`, `git diff`, and `git diff --cached` before committing. Stage changes by path or hunk and preserve existing user changes. Commit each validated unit of work with a descriptive message.
- Enable the repository's pre-commit hook with `git config --local core.hooksPath .githooks`. Git runs `cargo fmt --all` before committing and requires `cargo clippy --workspace --all-targets --all-features` to succeed.
- The hook stages formatting for Rust files already fully staged. Resolve partial staging of a Rust file before committing so its unstaged edits stay out of the commit.

## Docs

- `docs/` is the canonical documentation and is written in pure English.
- `docs/zh_CN/` mirrors the same structure in Chinese. Keep both trees in sync: apply every documentation change to both languages.
- Do not mix Chinese and English prose in one file. Keep code identifiers, file paths, option names and values, commands, and code blocks verbatim in both languages.
- Markdown pitfalls: in GFM tables, escape a `|` inside inline code as `\|` or the cell is split; code spans containing a literal backtick must use double-backtick delimiters (for example ``Runge`Matheme```), or the backtick leaks into prose. Check every table row after editing.
