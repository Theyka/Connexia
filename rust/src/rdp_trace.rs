//! Opt-in hex tracing for the Standard RDP Security (RC4) handshake.
//!
//! This exists to debug legacy servers that reject our Client Info with
//! `ERRINFO_DECRYPT_FAILED`. It is disabled unless the `CONNEXIA_RDP_TRACE`
//! environment variable is set, and appends to
//! `%TEMP%\connexia-rdp-trace.log` (or the path in
//! `CONNEXIA_RDP_TRACE_FILE`).

use std::fs::{File, OpenOptions};
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use std::time::Instant;

fn enabled() -> bool {
    std::env::var_os("CONNEXIA_RDP_TRACE").is_some()
}

fn elapsed_ms() -> u128 {
    static START: OnceLock<Instant> = OnceLock::new();
    START.get_or_init(Instant::now).elapsed().as_millis()
}

fn path() -> &'static PathBuf {
    static PATH: OnceLock<PathBuf> = OnceLock::new();
    PATH.get_or_init(|| {
        std::env::var_os("CONNEXIA_RDP_TRACE_FILE")
            .map(PathBuf::from)
            .unwrap_or_else(|| std::env::temp_dir().join("connexia-rdp-trace.log"))
    })
}

/// Log size after which the file is rotated to `<name>.old`, so the logs cannot
/// grow without bound.
const MAX_LOG_BYTES: u64 = 2 * 1024 * 1024;

fn open_capped(path: &Path) -> Option<File> {
    if std::fs::metadata(path).is_ok_and(|metadata| metadata.len() > MAX_LOG_BYTES) {
        // Best effort: another thread may be rotating or writing right now.
        let mut old = path.as_os_str().to_owned();
        old.push(".old");
        let _ = std::fs::rename(path, old);
    }

    OpenOptions::new().create(true).append(true).open(path).ok()
}

pub fn line(message: &str) {
    if !enabled() {
        return;
    }

    if let Some(mut file) = open_capped(path()) {
        let _ = writeln!(file, "[{:>6}ms] {message}", elapsed_ms());
    }
}

/// Always-on, low-volume clipboard diagnostics. Written to
/// `%TEMP%\connexia-clipboard.log` so clipboard failures can be diagnosed
/// without enabling full protocol tracing.
pub fn clipboard(message: &str) {
    if let Some(mut file) = open_capped(&std::env::temp_dir().join("connexia-clipboard.log")) {
        let _ = writeln!(file, "[{:>6}ms] {message}", elapsed_ms());
    }
}

pub fn hex(label: &str, bytes: &[u8]) {
    if !enabled() {
        return;
    }

    let encoded: String = bytes.iter().map(|byte| format!("{byte:02x}")).collect();
    line(&format!("{label} ({} bytes): {encoded}", bytes.len()));
}
