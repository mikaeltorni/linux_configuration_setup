//! Local wall-clock text for file names and log lines.

use std::ffi::CString;
use std::time::{SystemTime, UNIX_EPOCH};

/// Seconds and milliseconds since the Unix epoch.
/// Parameters: none. Returns: whole seconds and the millisecond remainder.
pub fn now() -> (i64, u32) {
    let elapsed = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default();
    (elapsed.as_secs() as i64, elapsed.subsec_millis())
}

/// Format an epoch second in the local time zone.
/// Parameters: seconds - Unix time; format - strftime pattern without NUL bytes.
/// Returns: formatted text, or an empty string when the time cannot be represented.
pub fn local(seconds: i64, format: &str) -> String {
    let Ok(pattern) = CString::new(format) else {
        return String::new();
    };
    let time = seconds as libc::time_t;
    let mut buffer = [0u8; 128];
    // SAFETY: every pointer refers to a live local value, tm is plain data that
    // localtime_r fills in, and strftime writes at most buffer.len() bytes.
    let written = unsafe {
        let mut fields: libc::tm = std::mem::zeroed();
        if libc::localtime_r(&time, &mut fields).is_null() {
            return String::new();
        }
        libc::strftime(
            buffer.as_mut_ptr().cast(),
            buffer.len(),
            pattern.as_ptr(),
            &fields,
        )
    };
    String::from_utf8_lossy(&buffer[..written]).into_owned()
}
