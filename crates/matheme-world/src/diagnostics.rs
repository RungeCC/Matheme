//! Diagnostics in the shape used by `typst-cli`.
//!
//! Typst 0.15 spans are `DiagSpan`, not plain `Span`: a numbered span must be
//! resolved through `Source::range`, an external span already carries a byte
//! range, and a detached span points nowhere. This module produces both a
//! stable structured form and a codespan report with ASCII snippet borders.

use std::collections::HashMap;
use std::io::{self, Write};
use std::ops::Range;

use codespan_reporting::diagnostic::{Diagnostic as Report, Label};
use codespan_reporting::files::{Error as FilesError, Files};
use codespan_reporting::term::{self, termcolor::Buffer};
use typst::World;
use typst::diag::{FileError, Severity, SourceDiagnostic};
use typst::syntax::{DiagSpan, DiagSpanKind, FileId, Lines, Spanned};
use typst_kit::diagnostics::DiagnosticWorld;

use crate::world::MathemeWorld;

/// A resolved source location: user-facing file name, 1-based line/column,
/// byte range and the text of the containing line.
#[derive(Debug, Clone)]
pub struct Location {
    /// Display name of the file (`<typst source>` for the in-memory main file).
    pub file: String,
    /// 1-based line number.
    pub line: i64,
    /// 1-based byte column within the line.
    pub column: i64,
    /// Half-open byte range `(start, end)` in the source.
    pub range: (usize, usize),
    /// Text of the containing line, without its trailing newline.
    pub text: String,
}

/// An advisory note attached to a [`Diagnostic`], optionally tied to a source
/// location.
#[derive(Debug, Clone)]
pub struct Hint {
    /// The hint text.
    pub message: String,
    /// Where the hint applies, if the span could be resolved.
    pub location: Option<Location>,
}

/// One frame of the trace attached to a [`Diagnostic`].
#[derive(Debug, Clone)]
pub struct Trace {
    /// Human-readable description of the frame, e.g. a function name.
    pub kind: String,
    /// Where the frame occurred, if the span could be resolved.
    pub location: Option<Location>,
    /// Text of the line at `location`, or an empty string.
    pub text: String,
}

/// Diagnostic severity level (host-agnostic).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiagnosticSeverity {
    /// An error that prevents a successful compilation.
    Error,
    /// A non-fatal issue; compilation continues.
    Warning,
    /// An advisory note, not a warning.
    Hint,
}

impl DiagnosticSeverity {
    /// Display name: `"Error"`, `"Warning"` or `"Hint"`.
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Error => "Error",
            Self::Warning => "Warning",
            Self::Hint => "Hint",
        }
    }

    /// Plain-text report prefix: `error`, `warning` or `hint`.
    pub const fn report_prefix(self) -> &'static str {
        match self {
            Self::Error => "error",
            Self::Warning => "warning",
            Self::Hint => "hint",
        }
    }
}

/// Subsystem that produced a [`Diagnostic`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiagnosticSource {
    /// Emitted by the Typst compiler, evaluator, or exporter.
    Typst,
    /// Emitted by the native vector graphics exporter (`matheme-graphics`).
    Graphics,
    /// Emitted while converting values between the host language and Typst.
    Conversion,
    /// Emitted by package resolution, Universe index, or offline download policy.
    Package,
    /// Emitted by host-environment discovery or bridge runtime checks.
    Host,
}

impl DiagnosticSource {
    /// Display name of the producing subsystem (`Typst`, `Graphics`, ...).
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Typst => "Typst",
            Self::Graphics => "Graphics",
            Self::Conversion => "Conversion",
            Self::Package => "Package",
            Self::Host => "Host",
        }
    }
}

/// A host-agnostic diagnostic record: severity, producer, message and optional
/// source location, hints and trace.
#[derive(Debug, Clone)]
pub struct Diagnostic {
    /// Error, warning or hint.
    pub severity: DiagnosticSeverity,
    /// Subsystem that produced the diagnostic.
    pub source: DiagnosticSource,
    /// Human-readable message.
    pub message: String,
    /// Resolved source location, if the diagnostic has a resolvable span.
    pub location: Option<Location>,
    /// Advisory notes, often suggesting a fix.
    pub hints: Vec<Hint>,
    /// Typst trace frames recorded for the diagnostic.
    pub trace: Vec<Trace>,
}

/// Resolve a diagnostic span the same way `typst-kit`'s `WorldFiles::range`
/// does.
fn resolve_span(span: DiagSpan, world: &MathemeWorld) -> Option<(FileId, Range<usize>)> {
    match span.get() {
        DiagSpanKind::Detached => None,
        DiagSpanKind::Number { id, num, sub_range } => {
            let source = world.source(id).ok()?;
            source.range(num, sub_range).map(|range| (id, range))
        }
        DiagSpanKind::Range { id, range } => Some((id, range)),
    }
}

fn location(id: FileId, range: Range<usize>, world: &MathemeWorld) -> Option<Location> {
    let source = world.source(id).ok()?;
    let lines = source.lines();
    let (line, column) = lines.byte_to_line_column(range.start)?;
    let line_range = lines.line_to_range(line).unwrap_or_else(|| range.clone());
    let text = lines
        .text()
        .get(line_range)
        .unwrap_or("")
        .trim_end_matches(['\r', '\n'])
        .to_owned();

    Some(Location {
        file: world.name(id),
        line: line as i64 + 1,
        column: column as i64 + 1,
        range: (range.start, range.end),
        text,
    })
}

fn hint_location(
    hint: &Spanned<typst::diag::EcoString, DiagSpan>,
    world: &MathemeWorld,
) -> Option<Location> {
    let (id, range) = resolve_span(hint.span, world)?;
    location(id, range, world)
}

fn trace_location(
    point: &Spanned<typst::diag::Tracepoint>,
    world: &MathemeWorld,
) -> Option<Location> {
    let (id, range) = resolve_span(point.span.into(), world)?;
    location(id, range, world)
}

/// Convert a Typst [`SourceDiagnostic`] into a [`Diagnostic`], resolving its
/// span (and those of its hints and trace) through `world`.
pub fn from_typst(diag: &SourceDiagnostic, world: &MathemeWorld) -> Diagnostic {
    let location =
        resolve_span(diag.span, world).and_then(|(id, range)| location(id, range, world));

    Diagnostic {
        severity: match diag.severity {
            Severity::Error => DiagnosticSeverity::Error,
            Severity::Warning => DiagnosticSeverity::Warning,
        },
        source: DiagnosticSource::Typst,
        message: diag.message.to_string(),
        hints: diag
            .hints
            .iter()
            .map(|hint| Hint {
                message: hint.v.to_string(),
                location: hint_location(hint, world),
            })
            .collect(),
        trace: diag
            .trace
            .iter()
            .map(|point| {
                let location = trace_location(point, world);
                Trace {
                    kind: point.v.to_string(),
                    text: location
                        .as_ref()
                        .map(|loc| loc.text.clone())
                        .unwrap_or_default(),
                    location,
                }
            })
            .collect(),
        location,
    }
}

fn non_typst(
    severity: DiagnosticSeverity,
    source: DiagnosticSource,
    message: impl Into<String>,
) -> Diagnostic {
    Diagnostic {
        severity,
        source,
        message: message.into(),
        location: None,
        hints: vec![],
        trace: vec![],
    }
}

/// A non-Typst diagnostic with error severity.
pub fn error(source: DiagnosticSource, message: impl Into<String>) -> Diagnostic {
    non_typst(DiagnosticSeverity::Error, source, message)
}

/// A non-Typst diagnostic with warning severity.
pub fn warning(source: DiagnosticSource, message: impl Into<String>) -> Diagnostic {
    non_typst(DiagnosticSeverity::Warning, source, message)
}

/// A non-Typst diagnostic with hint severity (advisory note, not a warning).
pub fn hint(source: DiagnosticSource, message: impl Into<String>) -> Diagnostic {
    non_typst(DiagnosticSeverity::Hint, source, message)
}

/// Format a single non-Typst diagnostic line (`error:` / `warning:` / `hint:`).
pub fn format_line(diag: &Diagnostic) -> String {
    format!("{}: {}\n", diag.severity.report_prefix(), diag.message)
}

// Numbered spans are relative to the parsed source, which may have its BOM
// removed. External byte ranges can also refer to files Typst never parsed.
struct DiagnosticFiles<'a> {
    world: &'a MathemeWorld,
    sources: HashMap<FileId, Lines<String>>,
}

impl DiagnosticFiles<'_> {
    fn span(&mut self, span: DiagSpan) -> Option<(FileId, Range<usize>)> {
        let (id, range) = resolve_span(span, self.world)?;
        if matches!(span.get(), DiagSpanKind::Number { .. })
            && let std::collections::hash_map::Entry::Vacant(entry) = self.sources.entry(id)
            && let Ok(source) = self.world.source(id)
        {
            entry.insert(source.lines().clone());
        }
        Some((id, range))
    }
}

impl<'a> Files<'a> for DiagnosticFiles<'_> {
    type FileId = FileId;
    type Name = String;
    type Source = Lines<String>;

    fn name(&self, id: FileId) -> Result<String, FilesError> {
        Ok(self.world.name(id))
    }

    fn source(&self, id: FileId) -> Result<Self::Source, FilesError> {
        if let Some(lines) = self.sources.get(&id) {
            return Ok(lines.clone());
        }
        self.world
            .file(id)
            .and_then(|bytes| bytes.lines().map_err(Into::into))
            .map_err(|error| match error {
                FileError::NotFound(_) => FilesError::FileMissing,
                other => io::Error::other(other).into(),
            })
    }

    fn line_index(&self, id: FileId, given: usize) -> Result<usize, FilesError> {
        let lines = self.source(id)?;
        lines.byte_to_line(given).ok_or(FilesError::IndexTooLarge {
            given,
            max: lines.len_bytes(),
        })
    }

    fn line_range(&self, id: FileId, given: usize) -> Result<Range<usize>, FilesError> {
        let lines = self.source(id)?;
        lines.line_to_range(given).ok_or(FilesError::LineTooLarge {
            given,
            max: lines.len_lines(),
        })
    }

    fn column_number(&self, id: FileId, _: usize, given: usize) -> Result<usize, FilesError> {
        let lines = self.source(id)?;
        lines.byte_to_column(given).ok_or_else(|| {
            if given <= lines.len_bytes() {
                FilesError::InvalidCharBoundary { given }
            } else {
                FilesError::IndexTooLarge {
                    given,
                    max: lines.len_bytes(),
                }
            }
        })
    }
}

fn emit_diagnostics(
    buffer: &mut Buffer,
    world: &MathemeWorld,
    diagnostics: &[SourceDiagnostic],
) -> Result<(), FilesError> {
    let mut files = DiagnosticFiles {
        world,
        sources: HashMap::new(),
    };
    // Notebook Code cells can render Unicode box glyphs at different widths.
    let config = term::Config {
        tab_width: 2,
        chars: term::Chars::ascii(),
        ..Default::default()
    };
    for diagnostic in diagnostics {
        let labels = files
            .span(diagnostic.span)
            .map(|(id, range)| Label::primary(id, range))
            .into_iter()
            .chain(diagnostic.hints.iter().filter_map(|hint| {
                let (id, range) = files.span(hint.span)?;
                Some(Label::secondary(id, range).with_message(&hint.v))
            }))
            .collect();
        let notes = diagnostic
            .hints
            .iter()
            .filter(|hint| hint.span.is_detached())
            .map(|hint| format!("hint: {}", hint.v))
            .collect();
        let report = match diagnostic.severity {
            Severity::Error => Report::error(),
            Severity::Warning => Report::warning(),
        }
        .with_message(&diagnostic.message)
        .with_labels(labels)
        .with_notes(notes);
        term::emit(buffer, &config, &files, &report)?;

        for point in &diagnostic.trace {
            let Some((id, range)) = files.span(point.span.into()) else {
                continue;
            };
            let lines = files.source(id)?;
            let line = files.line_index(id, range.start)?;
            let column = files.column_number(id, line, range.start)?;
            let name = files.name(id)?;
            let mut text = lines.text().get(range).unwrap_or_default().lines();
            writeln!(
                buffer,
                "  {} at {name}:{}:{}",
                point.v,
                line + 1,
                column + 1
            )?;
            write!(buffer, "    {}", text.next().unwrap_or_default())?;
            if let Some(last) = text.next_back().and_then(|line| line.chars().next_back())
                && !last.is_whitespace()
            {
                write!(buffer, "…{last}")?;
            }
            writeln!(buffer)?;
        }
        if !diagnostic.trace.is_empty() {
            writeln!(buffer)?;
        }
    }
    Ok(())
}

/// Render Typst diagnostics using codespan's ASCII borders, then append
/// non-Typst diagnostics as plain `error:` / `warning:` / `hint:` lines.
pub fn format(
    world: &MathemeWorld,
    typst_diags: &[SourceDiagnostic],
    all: &[Diagnostic],
) -> String {
    let mut buffer = Buffer::no_color();
    if let Err(err) = emit_diagnostics(&mut buffer, world, typst_diags) {
        return format!("failed to render diagnostics: {err}");
    }
    let mut text = String::from_utf8_lossy(buffer.as_slice()).into_owned();
    for diag in all.iter().filter(|d| d.source != DiagnosticSource::Typst) {
        text.push_str(&format_line(diag));
    }
    text
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn format_line_renders_distinct_labels_and_prefixes() {
        let err = error(DiagnosticSource::Host, "boom");
        let warn = warning(DiagnosticSource::Graphics, "degraded");
        let note = hint(DiagnosticSource::Package, "enable downloads");

        assert_eq!(format_line(&err), "error: boom\n");
        assert_eq!(format_line(&warn), "warning: degraded\n");
        assert_eq!(format_line(&note), "hint: enable downloads\n");
    }

    #[test]
    fn diagnostic_snippet_borders_are_ascii() {
        let source = "first\n  │ source\nthird\nfourth\n";
        let world = MathemeWorld::new(source.into(), Default::default(), ".".into());
        let span = DiagSpan::from_range(world.main(), 0..source.find("fourth").unwrap());
        let mut diag = SourceDiagnostic::error(span, "bad Typst");
        diag.hints.push(Spanned::new(
            "first hint line\nsecond hint line with ╭ and ·".into(),
            span,
        ));
        let report = format(&world, &[diag], &[]);
        assert!(report.contains("-->"), "{report}");
        assert!(report.contains("first hint line\n"), "{report}");
        assert!(report.contains("second hint line with ╭ and ·"), "{report}");
        assert!(report.contains("│ source"), "{report}");
        let borders = report.replace("│ source", "").replace("╭ and ·", "");
        assert!(!borders.contains(['│', '╭', '╰', '─', '·']), "{report}");
        assert!(report.ends_with('\n'));
    }
}
