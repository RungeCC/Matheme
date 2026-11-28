//! Structured reasons for handing a box tree back to the WL reference renderer.
//!
//! A fallback must say *why* it happened: the old `Unsupported(String)` only
//! carried prose, so the frontend could neither classify nor diagnose a silent
//! loss of the native fast path. Two orthogonal axes locate a failure:
//!
//! - [`Stage`] says *which plane* rejected the input: config decoding, the
//!   WL-to-AST read, or the native [`crate::convert::Converter`];
//! - [`Kind`] says *why*: the input shape is legal but outside the claimed
//!   subset ([`Kind::Unsupported`], the caller falls back), or the input
//!   violates the documented grammar ([`Kind::Malformed`], corrupted data —
//!   never a missing rendering rule).
//!
//! `field` names the responsible object — a config key, a box head, a renderer
//! feature such as a delimiter table or a template tag, or `"Tree"` when the
//! whole input is at fault — and `reason` carries the human-readable detail.
//! Every value is produced by an explicit constructor; there is no generic
//! default, so a sentinel field like the old `field: "Render"` cannot
//! reappear.

use std::fmt;

/// Which plane rejected the input.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Stage {
    /// Config decoding (`Config::from_expr`).
    Config,
    /// The WL-to-AST read (`ast::from_wolfram`).
    Ast,
    /// The native renderer (`convert::Converter`).
    Converter,
}

impl Stage {
    /// The stable wire spelling of this stage: `Config`, `Ast`, or `Converter`.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Config => "Config",
            Self::Ast => "Ast",
            Self::Converter => "Converter",
        }
    }
}

/// Why the input was rejected, orthogonal to [`Stage`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    /// Legal shape, outside the claimed subset: the WL reference renderer
    /// takes over.
    Unsupported,
    /// The input violates the documented grammar (wrong arity, payload of the
    /// wrong kind): mis-shaped data, not a rendering gap. Diagnostics must not
    /// claim a head is "unsupported".
    Malformed,
}

impl Kind {
    /// The stable wire spelling of this kind: `Unsupported` or `Malformed`.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Unsupported => "Unsupported",
            Self::Malformed => "Malformed",
        }
    }
}

impl fmt::Display for Stage {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

impl fmt::Display for Kind {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

/// A structured reason to hand a box tree back to the WL reference renderer.
///
/// [`Stage`] says which plane rejected the input and [`Kind`] says why; `field`
/// names the responsible object and `reason` carries the human-readable detail.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Unsupported {
    /// The plane that rejected the input.
    pub stage: Stage,
    /// Whether the shape is legal but unclaimed, or violates the box grammar.
    pub kind: Kind,
    /// The responsible config key, box head, renderer feature, or `"Tree"`.
    pub field: String,
    /// The human-readable detail.
    pub reason: String,
}

impl Unsupported {
    /// Canonical constructor. Call this when no semantic helper matches; the
    /// axes are always spelled out at the failure site.
    pub fn new(
        stage: Stage,
        kind: Kind,
        field: impl Into<String>,
        reason: impl Into<String>,
    ) -> Self {
        Self {
            stage,
            kind,
            field: field.into(),
            reason: reason.into(),
        }
    }

    /// Config plane, unclaimed field or value: legitimate config the native
    /// renderer declines, so the caller falls back.
    pub fn config(field: impl Into<String>, reason: impl Into<String>) -> Self {
        Self::new(Stage::Config, Kind::Unsupported, field, reason)
    }

    /// Converter plane: a head with no rendering rule.
    pub fn box_head(head: &str, reason: impl Into<String>) -> Self {
        Self::new(Stage::Converter, Kind::Unsupported, head, reason)
    }

    /// Converter plane: a head whose arguments violate the documented grammar
    /// (missing or extra arguments, payload of the wrong kind). Distinct from
    /// [`Unsupported::box_head`] so diagnostics say "malformed" instead of
    /// treating a mis-shaped tree as a missing rendering rule.
    pub fn malformed(head: &str, reason: impl Into<String>) -> Self {
        Self::new(Stage::Converter, Kind::Malformed, head, reason)
    }

    /// Converter plane: a named feature outside the head set — a delimiter
    /// table entry, a template tag, a render-time config re-check, or a
    /// character the tables do not map. `field` names the feature itself.
    pub fn feature(name: impl Into<String>, reason: impl Into<String>) -> Self {
        Self::new(Stage::Converter, Kind::Unsupported, name, reason)
    }
}

impl fmt::Display for Unsupported {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            f,
            "{} {} / {}: {}",
            self.stage, self.kind, self.field, self.reason
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stages_have_stable_wire_names() {
        assert_eq!(Stage::Config.as_str(), "Config");
        assert_eq!(Stage::Ast.as_str(), "Ast");
        assert_eq!(Stage::Converter.as_str(), "Converter");
    }

    #[test]
    fn kinds_have_stable_wire_names() {
        assert_eq!(Kind::Unsupported.as_str(), "Unsupported");
        assert_eq!(Kind::Malformed.as_str(), "Malformed");
    }

    /// A shape violation is malformed input, not a missing rendering rule —
    /// and it happens in the converter plane.
    #[test]
    fn wrong_arity_reports_malformed_in_the_converter_plane() {
        let err = Unsupported::malformed("FractionBox", "expected at least 2 argument(s), got 1");
        assert_eq!(err.stage, Stage::Converter);
        assert_eq!(err.kind, Kind::Malformed);
        assert_eq!(err.field, "FractionBox");
    }

    #[test]
    fn errors_keep_field_and_reason() {
        let err = Unsupported::config("BoxRules", "rule needs WL evaluation");
        assert_eq!(err.stage, Stage::Config);
        assert_eq!(err.kind, Kind::Unsupported);
        assert_eq!(err.field, "BoxRules");
        assert_eq!(err.reason, "rule needs WL evaluation");
    }

    #[test]
    fn display_carries_both_axes() {
        let err = Unsupported::box_head("MysteryBox", "no native rendering rule");
        assert_eq!(
            err.to_string(),
            "Converter Unsupported / MysteryBox: no native rendering rule"
        );
    }
}
