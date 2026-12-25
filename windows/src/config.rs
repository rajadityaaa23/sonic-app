use std::fs;
use std::path::PathBuf;

/// Schema version for `config.json`. Bumped to 2 when `ambient_mode_fullscreen` became default `true`.
pub const CURRENT_CONFIG_VERSION: u32 = 2;

/// Lightweight runtime settings for Sonic on Windows.
#[derive(Debug, Clone, PartialEq)]
pub struct AppConfig {
    pub config_version: u32,
    pub album_backdrop: bool,
    pub backdrop_opacity: f32,
    pub backdrop_blur_radius: usize,
    pub ambient_mode_fullscreen: bool,
    pub idle_fade_seconds: f64,
    pub reduce_motion: bool,
    pub offset_x: i32,
    pub offset_y: i32,
}

impl Default for AppConfig {
    fn default() -> Self {
        Self {
            config_version: CURRENT_CONFIG_VERSION,
            album_backdrop: true,
            backdrop_opacity: 0.42,
            backdrop_blur_radius: 6,
            ambient_mode_fullscreen: true,
            idle_fade_seconds: 5.0,
            reduce_motion: false,
            offset_x: 0,
            offset_y: 0,
        }
    }
}

impl AppConfig {
    /// Returns `%LOCALAPPDATA%\Sonic\config.json` on Windows (or `None` if unavailable).
    pub fn config_path() -> Option<PathBuf> {
        let base = std::env::var_os("LOCALAPPDATA")?;
        Some(PathBuf::from(base).join("Sonic").join("config.json"))
    }

    /// Loads persisted settings if present and valid; falls back to defaults otherwise.
    pub fn load() -> Self {
        let Some(path) = Self::config_path() else {
            return Self::default();
        };
        let Ok(contents) = fs::read_to_string(path) else {
            return Self::default();
        };
        Self::from_json(&contents)
    }

    /// Saves current settings best-effort to `%LOCALAPPDATA%\Sonic\config.json`.
    pub fn save(&self) {
        let Some(path) = Self::config_path() else {
            return;
        };
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let _ = fs::write(path, self.to_json());
    }

    /// Serializes settings to a compact, human-readable JSON document without extra crates.
    pub fn to_json(&self) -> String {
        format!(
            "{{\n  \"config_version\": {},\n  \"album_backdrop\": {},\n  \"backdrop_opacity\": {:.3},\n  \"backdrop_blur_radius\": {},\n  \"ambient_mode_fullscreen\": {},\n  \"idle_fade_seconds\": {:.2},\n  \"reduce_motion\": {},\n  \"offset_x\": {},\n  \"offset_y\": {}\n}}\n",
            self.config_version,
            self.album_backdrop,
            self.backdrop_opacity.clamp(0.0, 1.0),
            self.backdrop_blur_radius.clamp(0, 24),
            self.ambient_mode_fullscreen,
            self.idle_fade_seconds.clamp(0.5, 60.0),
            self.reduce_motion,
            self.offset_x.clamp(-8000, 8000),
            self.offset_y.clamp(-8000, 8000),
        )
    }

    /// Parses JSON settings conservatively; unknown or missing fields keep default values.
    /// Legacy v1 configs (missing `config_version`) are migrated to `ambient_mode_fullscreen: true`
    /// once so existing Windows installs upgrade out of the small rectangle default, while explicit
    /// v2+ user toggles to `false` continue to persist across restarts.
    pub fn from_json(json: &str) -> Self {
        let mut cfg = Self::default();
        let parsed_version = extract_number(json, "config_version")
            .map(|v| (v.round() as i64).max(0) as u32)
            .unwrap_or(1);
        if let Some(v) = extract_bool(json, "album_backdrop") {
            cfg.album_backdrop = v;
        }
        if let Some(v) = extract_number(json, "backdrop_opacity") {
            cfg.backdrop_opacity = (v as f32).clamp(0.0, 1.0);
        }
        if let Some(v) = extract_number(json, "backdrop_blur_radius") {
            cfg.backdrop_blur_radius = (v.round() as isize).clamp(0, 24) as usize;
        }
        if let Some(v) = extract_bool(json, "ambient_mode_fullscreen") {
            cfg.ambient_mode_fullscreen = v;
        }
        if let Some(v) = extract_number(json, "idle_fade_seconds") {
            cfg.idle_fade_seconds = v.clamp(0.5, 60.0);
        }
        if let Some(v) = extract_bool(json, "reduce_motion") {
            cfg.reduce_motion = v;
        }
        if let Some(v) = extract_number(json, "offset_x") {
            cfg.offset_x = (v.round() as i32).clamp(-8000, 8000);
        }
        if let Some(v) = extract_number(json, "offset_y") {
            cfg.offset_y = (v.round() as i32).clamp(-8000, 8000);
        }
        if parsed_version < CURRENT_CONFIG_VERSION {
            cfg.ambient_mode_fullscreen = true;
            cfg.config_version = CURRENT_CONFIG_VERSION;
        } else {
            cfg.config_version = parsed_version;
        }
        cfg
    }
}

fn find_key_value<'a>(json: &'a str, key: &str) -> Option<&'a str> {
    let needle = format!("\"{key}\"");
    let pos = json.find(&needle)?;
    let rest = &json[pos + needle.len()..];
    let colon = rest.find(':')?;
    Some(rest[colon + 1..].trim_start())
}

fn extract_bool(json: &str, key: &str) -> Option<bool> {
    let val = find_key_value(json, key)?;
    if val.starts_with("true") {
        Some(true)
    } else if val.starts_with("false") {
        Some(false)
    } else {
        None
    }
}

fn extract_number(json: &str, key: &str) -> Option<f64> {
    let val = find_key_value(json, key)?;
    let end = val
        .find(|c: char| !(c.is_ascii_digit() || c == '.' || c == '-'))
        .unwrap_or(val.len());
    val[..end].parse::<f64>().ok().filter(|n| n.is_finite())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn defaults_to_fullscreen_mode() {
        let cfg = AppConfig::default();
        assert_eq!(cfg.config_version, CURRENT_CONFIG_VERSION);
        assert!(cfg.ambient_mode_fullscreen);
        assert!(AppConfig::from_json("{}").ambient_mode_fullscreen);
    }

    #[test]
    fn migrates_legacy_config_without_version_to_fullscreen() {
        let legacy = r#"{"album_backdrop": false, "ambient_mode_fullscreen": false, "offset_x": 40}"#;
        let migrated = AppConfig::from_json(legacy);
        assert_eq!(migrated.config_version, CURRENT_CONFIG_VERSION);
        assert!(migrated.ambient_mode_fullscreen);
        assert!(!migrated.album_backdrop);
        assert_eq!(migrated.offset_x, 40);

        let v2_override = r#"{"config_version": 2, "ambient_mode_fullscreen": false}"#;
        let parsed = AppConfig::from_json(v2_override);
        assert_eq!(parsed.config_version, 2);
        assert!(!parsed.ambient_mode_fullscreen);
    }

    #[test]
    fn roundtrips_config_json_and_clamps() {
        let cfg = AppConfig {
            config_version: CURRENT_CONFIG_VERSION,
            album_backdrop: false,
            backdrop_opacity: 0.75,
            backdrop_blur_radius: 10,
            ambient_mode_fullscreen: false,
            idle_fade_seconds: 8.5,
            reduce_motion: true,
            offset_x: 120,
            offset_y: -45,
        };
        let parsed = AppConfig::from_json(&cfg.to_json());
        assert_eq!(parsed, cfg);

        let clamped = AppConfig::from_json(
            r#"{"backdrop_opacity": 9.0, "backdrop_blur_radius": 99, "idle_fade_seconds": 0.0, "offset_x": 99999, "offset_y": -99999}"#,
        );
        assert!((clamped.backdrop_opacity - 1.0).abs() < 1e-6);
        assert_eq!(clamped.backdrop_blur_radius, 24);
        assert!((clamped.idle_fade_seconds - 0.5).abs() < 1e-6);
        assert_eq!(clamped.offset_x, 8000);
        assert_eq!(clamped.offset_y, -8000);
        assert!(clamped.album_backdrop);
    }
}
