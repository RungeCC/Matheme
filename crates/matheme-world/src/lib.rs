//! Typst world, fonts, package loading and configuration. This crate knows
//! nothing about Wolfram Language; the WSTP bridge lives in the `matheme`
//! crate and only supplies host-specific paths (e.g. Wolfram's bundled fonts)
//! through [`settings::set_host_font_paths`].

mod cache;
pub mod compile;
pub mod diagnostics;
pub mod fonts;
mod loader;
pub mod packages;
pub mod query;
pub mod settings;
pub mod world;

pub use fonts::{
    FontCache, FontCounts, cached_counts, font_cache, font_counts, font_generation, reload_fonts,
    reset as reset_fonts, warmup_fonts,
};
pub use packages::{
    CallDownloadScope, PackageStatus, enter_call_downloads, package_status,
    prefetch_universe_index, reload_packages, reset as reset_packages, warmup_packages,
};
pub use settings::{
    Applied, Changes, Patch, Settings, Update, apply, set_host_font_paths, settings,
};
pub use world::{MAIN_SOURCE_NAME, MathemeWorld, WorldDate, datetime_from_unix};

fn deserialize_name<T: serde::de::DeserializeOwned>(name: &str) -> Option<T> {
    use serde::de::value::{Error, StrDeserializer};

    T::deserialize(StrDeserializer::<Error>::new(&name.to_ascii_lowercase())).ok()
}

/// Which process-wide caches to drop in [`clear_caches`].
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct CacheSelection {
    /// Whether to drop the font book and its lazily loaded faces.
    pub fonts: bool,
    /// Whether to drop the package loader and its cached metadata.
    pub packages: bool,
    /// Whether to evict all memoized compilation results (comemo).
    pub memoization: bool,
}

impl CacheSelection {
    /// Select every cache domain.
    pub const fn all() -> Self {
        Self {
            fonts: true,
            packages: true,
            memoization: true,
        }
    }

    /// Whether no cache domain was selected.
    pub const fn is_empty(&self) -> bool {
        !self.fonts && !self.packages && !self.memoization
    }
}

/// Individual process-wide cache domains that can be cleared.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CacheTarget {
    /// The font book and its lazily loaded faces.
    Fonts,
    /// The package loader, including the Universe index and metadata.
    Packages,
    /// Typst's memoized compilation results (comemo).
    Memoization,
}

impl CacheTarget {
    /// Stable display name of the cache domain, e.g. `"Memoization"`.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Fonts => "Fonts",
            Self::Packages => "Packages",
            Self::Memoization => "Memoization",
        }
    }
}

/// Drop the selected process-wide caches and return the targets cleared.
pub fn clear_caches(selection: CacheSelection) -> Vec<CacheTarget> {
    let mut cleared = Vec::with_capacity(3);
    if selection.fonts {
        reset_fonts();
        cleared.push(CacheTarget::Fonts);
    }
    if selection.packages {
        reset_packages();
        cleared.push(CacheTarget::Packages);
    }
    if selection.memoization {
        comemo::evict(0);
        cleared.push(CacheTarget::Memoization);
    }
    cleared
}

/// Drop every process-wide cache: the font book and its lazily loaded faces,
/// the package loader (including the Universe index) and typst's memoized
/// compilation results (comemo). The next compilation rebuilds what it needs
/// from the current settings.
///
/// This is the host-facing "give the memory back" entry point; it is cheap to
/// call and safe to interleave with compilations.
pub fn reset_caches() {
    clear_caches(CacheSelection::all());
}

/// Evict memoized compilation results older than `max_age` generations so
/// long-lived sessions do not retain every historical compilation in memory.
pub fn evict_caches(max_age: usize) {
    comemo::evict(max_age);
}
