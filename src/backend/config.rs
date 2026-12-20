use crate::{invalid, Result};
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::{env, fs};

pub fn env_path(key: &str) -> Option<PathBuf> {
    env::var_os(key)
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
}

pub fn state_dir() -> Result<PathBuf> {
    let dir = match env_path("XDG_STATE_HOME") {
        Some(dir) => dir,
        None => PathBuf::from(env::var("HOME")?).join(".local/state"),
    };
    Ok(dir.join("desktop-shell"))
}

pub struct Config {
    pub path: PathBuf,
    pub data: Value,
    pub show_vram: bool,
    pub browser_tabs: bool,
    compact: bool,
    workspace_icons: bool,
}

pub fn load() -> Result<Config> {
    let user = env_path("DESKTOP_SHELL_CONFIG").or_else(|| {
        env_path("XDG_CONFIG_HOME")
            .or_else(|| env_path("HOME").map(|p| p.join(".config")))
            .map(|p| p.join("desktop-shell/config.json"))
    });
    let (file, bytes) = match user.and_then(|p| fs::read(&p).ok().map(|bytes| (p, bytes))) {
        Some(source) => source,
        None => {
            let default =
                env_path("DESKTOP_SHELL_DEFAULT_CONFIG").ok_or("missing default config")?;
            let bytes = fs::read(&default)?;
            (default, bytes)
        }
    };
    Config::parse(&file, &bytes)
        .map_err(|e| format!("invalid configuration: {}: {e}", file.display()).into())
}

impl Config {
    fn parse(file: &Path, bytes: &[u8]) -> Result<Self> {
        let data: Value = serde_json::from_slice(bytes)?;
        if !data.is_object() {
            return Err("expected a JSON object".into());
        }
        let flag = |section: &str, key: &str, default| -> Result<bool> {
            match &data[section][key] {
                Value::Null => Ok(default),
                Value::Bool(v) => Ok(*v),
                _ => Err(format!("{section}.{key} must be a boolean or null").into()),
            }
        };
        // Value indexing treats a non-object like a missing property. Reject
        // malformed sections before applying defaults to individual fields.
        let has_nul = |v: &Value| v.as_str().is_some_and(|s| s.contains('\0'));
        if has_nul(&data["output"]) {
            return Err("NUL in output".into());
        }
        for key in [
            "bar",
            "battery",
            "browserTabs",
            "integrations",
            "keyboard",
            "launcher",
            "lock",
            "theme",
            "wallpaper",
            "workspaces",
        ] {
            match &data[key] {
                Value::Null => (),
                Value::Bool(false) if key == "theme" => (),
                Value::Object(fields) => {
                    if fields.values().any(has_nul) {
                        return Err(format!("NUL in {key}").into());
                    }
                }
                _ => return Err(format!("{key} must be an object or null").into()),
            }
        }
        Ok(Self {
            path: file.to_owned(),
            compact: flag("bar", "compact", false)?,
            show_vram: flag("bar", "showVram", true)?,
            workspace_icons: flag("bar", "workspaceIcons", true)?,
            browser_tabs: flag("browserTabs", "enable", false)?,
            data,
        })
    }

    fn text(&self, key: &str) -> &str {
        self.data
            .pointer(key)
            .and_then(Value::as_str)
            .unwrap_or_default()
    }

    fn profiles(&self) -> &Value {
        &self.data["launcher"]["profiles"]
    }

    pub fn check_profile(&self, id: &str) {
        if !self.profiles()[id]["applications"]
            .as_array()
            .is_some_and(|a| !a.is_empty())
        {
            invalid(&format!("unknown launch profile: {id}"));
        }
    }

    pub fn keyboard_index(&self) -> String {
        self.data["lock"]["keyboardLayoutIndex"]
            .as_i64()
            .map(|v| v.to_string())
            .unwrap_or_default()
    }

    pub fn wallpaper(&self, cmd: &mut Command) -> Result<()> {
        let dir = match self.text("/wallpaper/directory") {
            "" => PathBuf::from(env::var("HOME")?).join("Wallpapers"),
            value => PathBuf::from(value),
        };
        let default = match self.text("/wallpaper/default") {
            "" => dir.join("wallpaper.jpg"),
            value => PathBuf::from(value),
        };
        cmd.env("DESKTOP_SHELL_DEFAULT_WALLPAPER", default)
            .env(
                "DESKTOP_SHELL_WALLPAPER_FILE",
                state_dir()?.join("wallpaper/current"),
            )
            .env("DESKTOP_SHELL_WALLPAPER_DIR", dir)
            .env(
                "DESKTOP_SHELL_LOGIN_WALLPAPER_SYNC",
                self.text("/integrations/loginWallpaperSync"),
            );
        Ok(())
    }

    pub fn ui(&self, cmd: &mut Command, runtime: &Path) -> Result<()> {
        let defaults = match env_path("DESKTOP_SHELL_DEFAULT_CONFIG") {
            Some(p) if p != self.path => serde_json::from_slice(&fs::read(p)?)?,
            _ => json!({}),
        };
        let mut theme = defaults["theme"].as_object().cloned().unwrap_or_default();
        if let Some(overrides) = self.data["theme"].as_object() {
            theme.extend(overrides.clone());
        }
        let items = self.data["workspaces"]["items"]
            .as_array()
            .filter(|a| !a.is_empty())
            .or_else(|| defaults["workspaces"]["items"].as_array())
            .map(Vec::as_slice)
            .unwrap_or_default();
        let labels = &self.data["keyboard"]["layoutLabels"];
        let labels = if labels.is_null() {
            r#"["EN"]"#.into()
        } else {
            labels.to_string()
        };
        let recording = self.text("/integrations/recordingStateFile");
        let recording = if recording.is_empty() {
            PathBuf::new()
        } else {
            runtime.join(recording)
        };
        let battery = |key: &str, fallback| {
            self.data["battery"][key]
                .as_i64()
                .unwrap_or(fallback)
                .to_string()
        };

        cmd.env("DESKTOP_SHELL_CONFIG", &self.path);
        cmd.env(
            "DESKTOP_SHELL_WORKSPACES_JSON",
            serde_json::to_string(items)?,
        );
        cmd.env("DESKTOP_SHELL_OUTPUT", self.text("/output"));
        cmd.env("DESKTOP_SHELL_THEME_JSON", Value::Object(theme).to_string());
        cmd.env("DESKTOP_SHELL_BAR_COMPACT", bit(self.compact));
        cmd.env("DESKTOP_SHELL_BAR_SHOW_VRAM", bit(self.show_vram));
        cmd.env(
            "DESKTOP_SHELL_BAR_WORKSPACE_ICONS",
            bit(self.workspace_icons),
        );
        cmd.env("DESKTOP_SHELL_BATTERY_LOW", battery("lowPercentage", 30));
        cmd.env(
            "DESKTOP_SHELL_BATTERY_CRITICAL",
            battery("criticalPercentage", 15),
        );
        cmd.env("DESKTOP_SHELL_KEYBOARD_LABELS_JSON", labels);
        cmd.env("DESKTOP_SHELL_BROWSER_TABS", bit(self.browser_tabs));
        cmd.env(
            "DESKTOP_SHELL_BROWSER_ENTRY_ID",
            self.text("/browserTabs/desktopEntryId"),
        );
        cmd.env(
            "DESKTOP_SHELL_BROWSER_NAME",
            self.text("/browserTabs/displayName"),
        );
        cmd.env("DESKTOP_SHELL_BROWSER_ICON", self.text("/browserTabs/icon"));
        cmd.env("DESKTOP_SHELL_LAUNCH_PROFILES_JSON", self.profile_json());
        cmd.env("DESKTOP_SHELL_RECORDING_STATE", recording);
        self.wallpaper(cmd)
    }

    pub fn profile_json(&self) -> String {
        if self.profiles().is_null() {
            "{}".into()
        } else {
            self.profiles().to_string()
        }
    }
}

pub fn bit(value: bool) -> &'static str {
    if value {
        "1"
    } else {
        "0"
    }
}

#[test]
fn malformed_config_is_not_treated_as_defaults() {
    for (input, field) in [
        ("[]", "JSON object"),
        (r#"{"bar":{"compact":"false"}}"#, "bar.compact"),
        (r#"{"bar":{"showVram":1}}"#, "bar.showVram"),
        (r#"{"bar":{"workspaceIcons":[]}}"#, "bar.workspaceIcons"),
        (r#"{"browserTabs":{"enable":{}}}"#, "browserTabs.enable"),
        (r#"{"wallpaper":false}"#, "wallpaper"),
        (r#"{"output":"a\u0000b"}"#, "output"),
    ] {
        let error = Config::parse(Path::new("config.json"), input.as_bytes())
            .err()
            .expect("malformed config was accepted");
        assert!(error.to_string().contains(field), "{input}: {error}");
    }
}
