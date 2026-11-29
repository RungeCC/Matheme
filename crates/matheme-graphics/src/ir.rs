//! Host-agnostic vector graphics intermediate representation (IR).
//!
//! All coordinates are expressed in Typst points (`pt`) in a Y-Up Cartesian
//! coordinate system with `(0, 0)` at the page's bottom-left corner.

use std::sync::Arc;

use typst::foundations::Bytes;
use typst::visualize::{Color, FillRule};

/// RGBA color with components in `0.0..=1.0` (sRGB, straight/unpremultiplied alpha).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Rgba {
    /// Red channel in `0.0..=1.0` (sRGB).
    pub r: f64,
    /// Green channel in `0.0..=1.0` (sRGB).
    pub g: f64,
    /// Blue channel in `0.0..=1.0` (sRGB).
    pub b: f64,
    /// Alpha channel in `0.0..=1.0`, where `1.0` is fully opaque.
    pub a: f64,
}

impl Rgba {
    /// Convert a Typst [`Color`] to straight-alpha sRGB, preserving its alpha.
    pub fn from_color(color: &Color) -> Self {
        let rgb = color.to_rgb();
        Self {
            r: f64::from(rgb.red),
            g: f64::from(rgb.green),
            b: f64::from(rgb.blue),
            a: f64::from(rgb.alpha),
        }
    }

    /// Multiply the alpha channel by `opacity` (clamped to `0.0..=1.0`),
    /// leaving the RGB channels unchanged.
    pub fn with_opacity(self, opacity: f64) -> Self {
        Self {
            a: (self.a * opacity).clamp(0.0, 1.0),
            ..self
        }
    }

    /// Linearly interpolate two RGBA colors in sRGB space.
    pub fn lerp(self, other: Self, t: f64) -> Self {
        let t = t.clamp(0.0, 1.0);
        let u = 1.0 - t;
        Self {
            r: self.r * u + other.r * t,
            g: self.g * u + other.g * t,
            b: self.b * u + other.b * t,
            a: self.a * u + other.a * t,
        }
    }

    /// Quantize to `[R, G, B, A]` bytes in `0..=255`.
    pub fn to_u8_rgba(self) -> [u8; 4] {
        let q = |v: f64| -> u8 { (v.clamp(0.0, 1.0) * 255.0).round() as u8 };
        [q(self.r), q(self.g), q(self.b), q(self.a)]
    }
}

/// How the ends of a stroked open subpath are terminated.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LineCapStyle {
    /// Flat end at the path endpoint, with no extension beyond it.
    Butt,
    /// Semicircular cap of radius `thickness / 2` beyond the endpoint.
    Round,
    /// Square cap extending `thickness / 2` beyond the endpoint.
    Square,
}

/// How consecutive segments of a stroked path are joined at a vertex.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LineJoinStyle {
    /// Sharp corner extended to the intersection of the offset edges, limited
    /// by the stroke's `miter_limit`.
    Miter,
    /// Rounded join with radius `thickness / 2`.
    Round,
    /// Flat beveled corner between the two offset edges.
    Bevel,
}

/// Rule used to decide which regions of a filled path are painted.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WindingRule {
    /// Fill where the signed winding number is non-zero (Typst's default).
    NonZero,
    /// Fill where the number of path crossings is odd.
    EvenOdd,
}

impl From<FillRule> for WindingRule {
    fn from(rule: FillRule) -> Self {
        match rule {
            FillRule::NonZero => Self::NonZero,
            FillRule::EvenOdd => Self::EvenOdd,
        }
    }
}

/// Solid-color stroke appearance for a path.
#[derive(Debug, Clone, PartialEq)]
pub struct StrokeStyle {
    /// Stroke color in straight-alpha sRGB.
    pub color: Rgba,
    /// Line thickness in Typst points (`pt`).
    pub thickness: f64,
    /// Cap style applied at the ends of open subpaths.
    pub cap: LineCapStyle,
    /// Join style applied at path vertices.
    pub join: LineJoinStyle,
    /// Miter length limit as a multiple of `thickness`; values below `1.0` are
    /// clamped to `1.0` when constructing a kurbo stroke.
    pub miter_limit: f64,
    /// Optional `(dash_array_in_pt, phase_in_pt)`.
    pub dash: Option<(Vec<f64>, f64)>,
}

/// One segment of a [`Subpath`], starting from the previous endpoint.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Segment {
    /// Straight line to `[x, y]` in page Y-Up points.
    Line([f64; 2]),
    /// Cubic Bézier to `end` with control points `c1` and `c2`, all in page
    /// Y-Up points.
    Cubic([f64; 2], [f64; 2], [f64; 2]),
}

/// A connected contour of line and cubic Bézier segments.
#[derive(Debug, Clone, PartialEq)]
pub struct Subpath {
    /// Starting point `[x, y]` in page Y-Up points.
    pub start: [f64; 2],
    /// Segments in order, each beginning at the previous endpoint.
    pub segments: Vec<Segment>,
    /// Whether an implicit line connects the final endpoint back to `start`.
    pub closed: bool,
}

/// How a gradient behaves outside its `[0, 1]` parameter domain.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GradientSpread {
    /// Extend the color of the nearest end stop.
    Pad,
    /// Mirror the stop sequence across each domain boundary.
    Reflect,
    /// Tile the stop sequence periodically.
    Repeat,
}

/// One color stop at normalized offset `0.0..=1.0`.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct GradientStop {
    /// Position along the gradient axis in `0.0..=1.0`.
    pub offset: f64,
    /// Color at `offset`; intermediate colors are linearly interpolated.
    pub color: Rgba,
}

/// Host-agnostic vector gradient definition in page Y-Up point coordinates.
#[derive(Debug, Clone, PartialEq)]
pub enum GradientPaint {
    /// Linear gradient where parameter `s(p) = (p - origin) · grad` in page Y-Up
    /// coordinates. Exact under arbitrary rotation, reflection, non-uniform
    /// scaling, and skew.
    Linear {
        /// Point in page Y-Up points where the gradient parameter `s = 0`.
        origin: [f64; 2],
        /// Gradient vector in page Y-Up points defining
        /// `s(p) = (p - origin) · grad`.
        grad: [f64; 2],
        /// Color stops along the parameter `s`.
        stops: Vec<GradientStop>,
        /// Behavior outside `s ∈ [0, 1]`.
        spread: GradientSpread,
    },
    /// Two-circle radial gradient defined in local space mapped to page Y-Up
    /// coordinates by column-major affine `local_to_page`.
    Radial {
        /// Column-major affine `[sx, ky, kx, sy, tx, ty]` mapping local space
        /// into page Y-Up points.
        local_to_page: [f64; 6],
        /// Center `[x, y]` of the outer circle in local coordinates.
        center: [f64; 2],
        /// Radius of the outer circle in local points.
        radius: f64,
        /// Center `[x, y]` of the inner (focal) circle in local coordinates.
        focal_center: [f64; 2],
        /// Radius of the inner (focal) circle in local points.
        focal_radius: f64,
        /// Color stops along the radial parameter.
        stops: Vec<GradientStop>,
        /// Behavior outside the stop domain.
        spread: GradientSpread,
    },
    /// Conic (sweep) gradient around `center` in local space mapped to page
    /// Y-Up coordinates by column-major affine `local_to_page`.
    Conic {
        /// Affine mapping local container `[0..1]^2` (Y-Down) to page Y-Up points.
        local_to_page: [f64; 6],
        /// Container physical `[width, height]` in local points before extra transform.
        container_size: [f64; 2],
        /// Center in local normalized `[0..1]^2` coordinates.
        center: [f64; 2],
        /// Typst conic start angle in radians (CW from left in container space).
        angle: f64,
        /// Color stops indexed by normalized sweep angle in `0.0..=1.0`.
        stops: Vec<GradientStop>,
    },
}

/// Repeating 2D vector tiling (Typst `tiling(...)` or SVG `<pattern>`).
#[derive(Debug, Clone, PartialEq)]
pub struct TilingPaint {
    /// Tile cell primitives extracted in the tile's linear-transformed page
    /// orientation with tile origin at `(0, 0)`.
    pub primitives: Vec<VectorPrimitive>,
    /// Tile cell clip dimensions `[w, h]` in local tile coordinates (before
    /// `grid_to_page`).
    pub tile_size: [f64; 2],
    /// Lattice step `[step_x, step_y]` (`size + spacing`) in local tile coordinates.
    pub step: [f64; 2],
    /// Phase offset `[ox, oy]` in local tile coordinates.
    pub offset: [f64; 2],
    /// Column-major affine mapping local tile lattice coordinates `(gx, gy)`
    /// into page Y-Up point coordinates.
    pub grid_to_page: [f64; 6],
}

/// Fill or stroke paint style.
#[derive(Debug, Clone, PartialEq)]
pub enum PaintStyle {
    /// Uniform straight-alpha sRGB fill color.
    Solid(Rgba),
    /// Vector gradient fill.
    Gradient(GradientPaint),
    /// Repeating vector tiling pattern fill.
    Tiling(Box<TilingPaint>),
}

impl PaintStyle {
    /// Return the fill color if `self` is [`PaintStyle::Solid`], else `None`.
    pub fn as_solid(&self) -> Option<Rgba> {
        match *self {
            Self::Solid(c) => Some(c),
            _ => None,
        }
    }
}

/// Clip region enclosing child primitives.
#[derive(Debug, Clone, PartialEq)]
pub enum ClipRegion {
    /// Axis-aligned rectangle `[[x_min, x_max], [y_min, y_max]]`.
    Rect([[f64; 2]; 2]),
    /// Arbitrary closed curve clip path (already resolved to EvenOdd winding),
    /// paired with both its geometric bounding box (`bounds`) and its
    /// control-point bounding box (`ctrl_bounds`).
    Path {
        /// Closed contours forming the clip path, resolved to EvenOdd winding.
        subpaths: Vec<Subpath>,
        /// Geometric bounding box `[[x_min, x_max], [y_min, y_max]]`.
        bounds: [[f64; 2]; 2],
        /// Control-point bounding box used by Wolfram Language to keep gradient
        /// and texture alignment exact.
        ctrl_bounds: [[f64; 2]; 2],
    },
}

impl ClipRegion {
    /// Return the geometric bounding box `[[x_min, x_max], [y_min, y_max]]`.
    pub fn bounds(&self) -> [[f64; 2]; 2] {
        match self {
            Self::Rect(b) => *b,
            Self::Path { bounds, .. } => *bounds,
        }
    }
}

/// Encoded container format for fallback embedded images (e.g. embedded SVG
/// `<image>` assets or rasterized/vector PDF fallbacks).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EmbeddedImageFormat {
    /// Portable Network Graphics (PNG).
    Png,
    /// Joint Photographic Experts Group (JPEG), from `.jpg` or `.jpeg`.
    Jpg,
    /// Graphics Interchange Format (GIF).
    Gif,
    /// WebP format.
    Webp,
    /// Scalable Vector Graphics (SVG).
    Svg,
}

impl EmbeddedImageFormat {
    pub(crate) fn from_extension(ext: &str) -> Option<Self> {
        match ext.to_ascii_lowercase().as_str() {
            "png" => Some(Self::Png),
            "jpg" | "jpeg" => Some(Self::Jpg),
            "gif" => Some(Self::Gif),
            "webp" => Some(Self::Webp),
            "svg" => Some(Self::Svg),
            _ => None,
        }
    }
}

/// Decoded 8-bit top-down row-major pixel buffer (`channels` ∈ `{1, 2, 3, 4}`:
/// Grayscale, Grayscale+Alpha, RGB, RGBA).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RasterPixels {
    /// Image width in pixels.
    pub width: u32,
    /// Image height in pixels.
    pub height: u32,
    /// Bytes per pixel: `1` (gray), `2` (gray+alpha), `3` (RGB), or `4` (RGBA).
    pub channels: u8,
    /// Top-down row-major 8-bit samples, shared via [`Arc`].
    pub data: Arc<[u8]>,
}

/// Payload carried by [`VectorPrimitive::Image`].
#[derive(Debug, Clone, PartialEq)]
pub enum ImagePayload {
    /// Already-decoded 8-bit pixels (Typst `ImageKind::Raster`, with EXIF
    /// orientation already applied), transferred as a packed WXF `NumericArray`.
    Raster(RasterPixels),
    /// Encoded container bytes (embedded `<image>` inside SVG or PDF fallback).
    Encoded {
        /// Container format of `data`.
        format: EmbeddedImageFormat,
        /// Raw encoded image bytes.
        data: Bytes,
    },
}

/// Lightweight, non-owning key identifying a normalized unit-em glyph outline
/// within a live font generation. Holds zero `Font` / byte-buffer references
/// and zero raw pointers (content-hashed to avoid allocator ABA collisions).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct UnitGlyphKey {
    /// Monotonic font-generation counter, bumped when fonts change so cached
    /// outlines are invalidated.
    pub font_gen: u64,
    /// Content hash of the font's bytes.
    pub font_hash: u64,
    /// Index of the face within the font file.
    pub face_index: u32,
    /// Hash of the active font variation settings.
    pub variations_hash: u64,
    /// Glyph identifier within the face.
    pub glyph_id: u16,
}

/// Identifies a specific glyph under a specific quantized 2x2 linear
/// transformation, invariant to page translation `(tx, ty)`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct GlyphKey {
    /// Identity of the normalized unit-em outline.
    pub unit: UnitGlyphKey,
    /// Quantized `[sx, ky, kx, sy]` scaled by `LINEAR_QUANT_SCALE`.
    pub linear_q: [i64; 4],
}

impl GlyphKey {
    pub(crate) fn from_quantized(unit: UnitGlyphKey, linear_q: [i64; 4]) -> Self {
        Self { unit, linear_q }
    }
}

/// All occurrences of a single [`GlyphKey`] within a coalesced glyph run,
/// sharing one origin-centered outline (`subpaths`) and a list of `[tx, ty]`
/// page translation vectors.
#[derive(Debug, Clone, PartialEq)]
pub struct GlyphInstances {
    /// Shared outline identity and quantized linear transform.
    pub key: GlyphKey,
    /// Unit-em outline translated so the glyph origin is at `(0, 0)`, shared
    /// across all instances.
    pub subpaths: Arc<Vec<Subpath>>,
    /// Page translation `[tx, ty]` for each occurrence of the glyph.
    pub positions: Vec<[f64; 2]>,
}

/// A host-neutral vector/raster drawing primitive on a [`VectorPage`].
#[derive(Debug, Clone, PartialEq)]
pub enum VectorPrimitive {
    /// Instanced text glyphs sharing the same solid fill and solid stroke.
    Glyphs {
        /// Instanced glyphs sharing the same solid fill and stroke.
        glyphs: Vec<GlyphInstances>,
        /// Solid fill color, or `None` for an outline-only run.
        fill: Option<Rgba>,
        /// Solid stroke style, or `None` for no stroke.
        stroke: Option<StrokeStyle>,
    },
    /// One or more compound paths (e.g. a `Shape`, painted text run, or
    /// flattened SVG path).
    Paths {
        /// Compound paths; each inner [`Vec<Subpath>`] is one closed shape.
        paths: Vec<Vec<Subpath>>,
        /// Fill paint, or `None` for no fill.
        fill: Option<PaintStyle>,
        /// Stroke style, or `None` for no stroke.
        stroke: Option<StrokeStyle>,
        /// Winding rule used to resolve the fills.
        winding: WindingRule,
    },
    /// A stroked two-point line segment with solid stroke paint.
    Line {
        /// Start point `[x, y]` in page Y-Up points.
        start: [f64; 2],
        /// End point `[x, y]` in page Y-Up points.
        end: [f64; 2],
        /// Solid stroke style applied to the segment.
        stroke: StrokeStyle,
    },
    /// An embedded image with local `[0..size[0]] × [0..size[1]]` Y-Up frame
    /// and column-major affine `[sx, ky, kx, sy, tx, ty]` mapping into page points.
    Image {
        /// Encoded or decoded image data.
        payload: ImagePayload,
        /// Intrinsic image size `[width, height]` in local points.
        size: [f64; 2],
        /// Column-major affine `[sx, ky, kx, sy, tx, ty]` mapping the local
        /// image frame into page Y-Up points.
        transform: [f64; 6],
    },
    /// Rectangular or arbitrary curved clip region enclosing nested primitives.
    Clip {
        /// Clip region applied to `children`.
        region: ClipRegion,
        /// Primitives drawn inside the clip.
        children: Vec<VectorPrimitive>,
    },
}

/// One exported page in Y-Up point coordinates.
#[derive(Debug, Clone, PartialEq)]
pub struct VectorPage {
    /// Nominal Typst page `[width, height]` in points.
    pub size: [f64; 2],
    /// Union of the page box `[[0, width], [0, height]]` and all visible content
    /// (including stroke envelopes and clipped children), `[[x_min, x_max], [y_min, y_max]]`.
    pub bounds: [[f64; 2]; 2],
    /// Drawing primitives in page Y-Up point coordinates, in paint order.
    pub primitives: Vec<VectorPrimitive>,
}

/// Host-neutral warning describing a Typst visual feature approximated during
/// vector extraction.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DegradationWarning {
    /// Nested tiling exceeded the recursion depth limit and was approximated
    /// by solid gray.
    TilingDepthExceeded,
    /// SVG filters or masks inside an embedded SVG were ignored.
    UnsupportedSvgFeature,
    /// Complex non-zero fill contours could not be resolved to even-odd and
    /// were kept as-is.
    NonZeroWindingApproximated,
    /// An embedded image with an unrecognized format extension was omitted.
    UnsupportedImageFormat,
}

impl DegradationWarning {
    /// Host-neutral human-readable warning text describing the approximation.
    pub fn message(self) -> &'static str {
        match self {
            Self::TilingDepthExceeded => {
                "Deeply nested tiling patterns exceeded the maximum recursion depth and were approximated by solid gray."
            }
            Self::UnsupportedSvgFeature => {
                "Unsupported SVG features (filters/masks) inside embedded SVGs are ignored during vector extraction."
            }
            Self::NonZeroWindingApproximated => {
                "Complex non-zero fill contours exceeded planar winding resolution limits or failed loop closure and were kept as-is."
            }
            Self::UnsupportedImageFormat => {
                "An embedded image used an unsupported format extension and was omitted during vector extraction."
            }
        }
    }
}

/// Complete vector export output plus any fidelity-degradation warnings.
#[derive(Debug, Clone)]
pub struct VectorExport {
    /// Exported pages in document order.
    pub pages: Vec<VectorPage>,
    /// Fidelity-degradation warnings collected while extracting the pages.
    pub warnings: Vec<DegradationWarning>,
}
