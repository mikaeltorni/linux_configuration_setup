//! Patch GNOME extension `metadata.json` shell-version and version pin.

use std::fs;
use std::path::Path;

use serde_json::{json, Value};

use crate::logging;

/// Add `shell_version` to the `shell-version` list when missing.
///
/// # Parameters
/// - `data`: Parsed metadata object (mutated in place).
/// - `shell_version`: Version string to ensure (e.g. `"46"`).
///
/// # Returns
/// `true` when the object changed.
pub fn patch_shell_version(data: &mut Value, shell_version: &str) -> bool {
    match data.get_mut("shell-version") {
        Some(Value::Array(sv)) => {
            if sv.iter().any(|v| v.as_str() == Some(shell_version)) {
                false
            } else {
                sv.push(Value::String(shell_version.to_string()));
                true
            }
        }
        _ => {
            data["shell-version"] = json!([shell_version]);
            true
        }
    }
}

/// Raise the integer `version` field to at least `min_version`.
///
/// # Parameters
/// - `data`: Parsed metadata object (mutated in place).
/// - `min_version`: Minimum version to pin (e.g. `9999`).
///
/// # Returns
/// `true` when the object changed.
pub fn pin_version(data: &mut Value, min_version: i64) -> bool {
    let current = match data.get("version") {
        Some(Value::Number(n)) => n.as_i64().unwrap_or(0),
        Some(Value::String(s)) => s.parse::<i64>().unwrap_or(0),
        _ => 0,
    };
    if current >= min_version {
        return false;
    }
    data["version"] = json!(min_version);
    true
}

fn write_json(path: &Path, data: &Value) -> Result<(), String> {
    let text = serde_json::to_string(data).map_err(|e| e.to_string())?;
    fs::write(path, text).map_err(|e| e.to_string())
}

/// Parsed CLI operands for the `patch-metadata` command.
struct PatchMetadataArgs<'a> {
    path: &'a Path,
    shell_version: &'a str,
    pin: Option<i64>,
}

/// Validate the argv shape and convert the operands (selector, path, versions).
///
/// # Arguments
/// - `args`: Full CLI argv including the `patch-metadata` selector.
///
/// # Returns
/// The parsed operands, or `Err(1)` after printing usage on a bad shape.
fn parse_args(args: &[String]) -> Result<PatchMetadataArgs<'_>, i32> {
    if args.len() < 3 || args.len() > 4 || args[0] != "patch-metadata" {
        logging::error(
            "Usage: lcs-tools patch-metadata <metadata.json> <shell-version> [pin-version]",
        );
        eprintln!("Usage: lcs-tools patch-metadata <metadata.json> <shell-version> [pin-version]");
        return Err(1);
    }
    let pin = args.get(3).and_then(|s| s.parse::<i64>().ok());
    Ok(PatchMetadataArgs {
        path: Path::new(&args[1]),
        shell_version: &args[2],
        pin,
    })
}

/// Read and parse the metadata file, rejecting missing files and non-object roots.
///
/// # Arguments
/// - `path`: Path to the extension `metadata.json`.
///
/// # Returns
/// The parsed JSON object, or `Err(1)` after logging the specific failure.
fn load_metadata(path: &Path) -> Result<Value, i32> {
    if !path.is_file() {
        logging::error(format!("Metadata file not found: {}", path.display()));
        eprintln!("Error: Metadata file not found: {}", path.display());
        return Err(1);
    }
    let raw = match fs::read_to_string(path) {
        Ok(s) => s,
        Err(err) => {
            logging::error(format!("Could not read {}: {err}", path.display()));
            eprintln!("Error: {err}");
            return Err(1);
        }
    };
    let data: Value = match serde_json::from_str(&raw) {
        Ok(v) => v,
        Err(err) => {
            logging::error(format!("Invalid JSON in {}: {err}", path.display()));
            eprintln!("Error: Invalid JSON in {}: {err}", path.display());
            return Err(1);
        }
    };
    if !data.is_object() {
        logging::error(format!(
            "Metadata root is not an object: {}",
            path.display()
        ));
        eprintln!(
            "Error: Invalid JSON in {}: root is not an object",
            path.display()
        );
        return Err(1);
    }
    Ok(data)
}

/// Ensure `shell-version` contains `shell_version` and report the outcome.
///
/// # Arguments
/// - `data`: Parsed metadata object (mutated in place).
/// - `shell_version`: Version string to ensure (e.g. `"46"`).
/// - `path`: Metadata path used in log and stdout messages.
///
/// # Returns
/// `true` when the object changed.
fn apply_shell_version(data: &mut Value, shell_version: &str, path: &Path) -> bool {
    if patch_shell_version(data, shell_version) {
        logging::info(format!(
            "Patched shell-version in {} to include {shell_version}",
            path.display()
        ));
        println!("Patched shell-version in metadata.json to include {shell_version}");
        true
    } else {
        logging::info(format!(
            "Shell version {shell_version} already present in {}",
            path.display()
        ));
        println!("Shell version '{shell_version}' already present — no changes made.");
        false
    }
}

/// Raise the `version` field to at least `min_version` and report the outcome.
///
/// # Arguments
/// - `data`: Parsed metadata object (mutated in place).
/// - `min_version`: Minimum version to pin (e.g. `9999`).
/// - `path`: Metadata path used in log and stdout messages.
///
/// # Returns
/// `true` when the object changed.
fn apply_version_pin(data: &mut Value, min_version: i64, path: &Path) -> bool {
    if pin_version(data, min_version) {
        logging::info(format!(
            "Pinned {} version to {min_version}",
            path.display()
        ));
        println!("Pinned metadata.json version to {min_version}");
        true
    } else {
        logging::info(format!(
            "Version already pinned at or above {min_version} in {}",
            path.display()
        ));
        println!("Version already pinned at or above {min_version} — no changes made.");
        false
    }
}

/// Persist the patched metadata when any patch changed it.
///
/// # Arguments
/// - `path`: Metadata path to write.
/// - `data`: Patched metadata object.
/// - `dirty`: Whether any patch mutated the object.
///
/// # Returns
/// `Ok(())` when nothing needed writing or the write succeeded; `Err(1)` on write failure.
fn save_metadata(path: &Path, data: &Value, dirty: bool) -> Result<(), i32> {
    if !dirty {
        return Ok(());
    }
    if let Err(err) = write_json(path, data) {
        logging::error(format!("Could not write {}: {err}", path.display()));
        eprintln!("Error: {err}");
        return Err(1);
    }
    Ok(())
}

/// CLI: `patch-metadata <metadata.json> <shell-version> [pin-version]`.
///
/// # Returns
/// `0` on success. `1` on usage, missing file, or invalid JSON.
pub fn run(args: &[String]) -> i32 {
    let parsed = match parse_args(args) {
        Ok(p) => p,
        Err(code) => return code,
    };
    let mut data = match load_metadata(parsed.path) {
        Ok(d) => d,
        Err(code) => return code,
    };
    let mut dirty = apply_shell_version(&mut data, parsed.shell_version, parsed.path);
    if let Some(min_version) = parsed.pin {
        if apply_version_pin(&mut data, min_version, parsed.path) {
            dirty = true;
        }
    }
    match save_metadata(parsed.path, &data, dirty) {
        Ok(()) => 0,
        Err(code) => code,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn appends_missing_shell_version() {
        let mut data = json!({"uuid": "x@ext", "shell-version": ["45"]});
        assert!(patch_shell_version(&mut data, "46"));
        assert_eq!(data["shell-version"], json!(["45", "46"]));
        assert!(!patch_shell_version(&mut data, "46"));
    }

    #[test]
    fn replaces_non_list_shell_version() {
        let mut data = json!({"uuid": "x@ext", "shell-version": "broken"});
        assert!(patch_shell_version(&mut data, "46"));
        assert_eq!(data["shell-version"], json!(["46"]));
    }

    #[test]
    fn pins_version_when_lower() {
        let mut data = json!({"uuid": "x@ext", "version": 27});
        assert!(pin_version(&mut data, 9999));
        assert_eq!(data["version"], json!(9999));
        assert!(!pin_version(&mut data, 9999));
    }
}
