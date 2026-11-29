//! Resolves Typst file IDs to the in-memory main source, project files and
//! Typst Universe packages.

use std::path::PathBuf;
use std::sync::Arc;

use typst::diag::{FileError, FileResult, PackageError};
use typst::foundations::Bytes;
use typst::syntax::package::PackageSpec;
use typst::syntax::{FileId, VirtualRoot};
use typst_kit::files::{FileLoader, FsRoot};
use typst_kit::packages::SystemPackages;

use crate::packages::{DownloadBinding, RequestDownloads, active_downloads, package_runtime};

/// File loader for one compilation: the in-memory main source, project files
/// and Typst Universe packages.
pub struct MathemeLoader {
    /// File ID assigned to the in-memory main source.
    pub main: FileId,
    /// UTF-8 bytes of the source text supplied by the caller.
    pub main_bytes: Vec<u8>,
    /// Filesystem root used for project-relative paths.
    pub project: FsRoot,
    /// Process-wide package loader used to resolve package files.
    pub packages: Arc<SystemPackages>,
    download_policy: Option<Arc<RequestDownloads>>,
}

impl MathemeLoader {
    /// Create a loader for `main`, capturing the current per-call download
    /// policy so package lookups use the same permission as the caller.
    pub fn new(main: FileId, source_text: String, base_path: PathBuf) -> Self {
        Self {
            main,
            main_bytes: source_text.into_bytes(),
            project: FsRoot::new(base_path),
            packages: Arc::clone(&package_runtime().packages),
            download_policy: active_downloads(),
        }
    }

    fn package_root(&self, spec: &PackageSpec) -> Result<FsRoot, PackageError> {
        let _binding = self.download_policy.clone().map(DownloadBinding::new);
        self.packages.obtain(spec)
    }

    /// Resolve a file ID to a disk path, for human-readable diagnostic names.
    /// The in-memory main file has no disk path and returns `None`.
    pub fn resolve(&self, id: FileId) -> Option<PathBuf> {
        if id == self.main {
            return None;
        }
        match id.root() {
            VirtualRoot::Project => self.project.resolve(id.vpath()).ok(),
            VirtualRoot::Package(spec) => self
                .package_root(spec)
                .ok()
                .and_then(|root| root.resolve(id.vpath()).ok()),
        }
    }
}

impl FileLoader for MathemeLoader {
    fn load(&self, id: FileId) -> FileResult<Bytes> {
        if id == self.main {
            return Ok(Bytes::new(self.main_bytes.clone()));
        }
        match id.root() {
            VirtualRoot::Project => self.project.load(id.vpath()),
            VirtualRoot::Package(spec) => {
                let root = self.package_root(spec).map_err(FileError::Package)?;
                root.load(id.vpath())
            }
        }
    }
}
