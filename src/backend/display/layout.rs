use super::Result;
use serde::{Deserialize, Serialize};
use serde_json::{json, value::RawValue, Value};
use std::collections::BTreeMap;

#[derive(Default, Deserialize, Serialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Monitor {
    #[serde(flatten)]
    output: Output,
    id: i64,
    description: String,
    make: String,
    model: String,
    serial: String,
    internal: bool,
    focused: bool,
    width: i32,
    height: i32,
    // Custom modes use the compositor's exact refresh string, including trailing zeros.
    refresh_rate: Box<RawValue>,
    x: i32,
    y: i32,
    available_modes: Vec<String>,
    #[serde(skip_serializing)]
    disabled: bool,
    #[serde(skip_serializing)]
    mirror_of: Value,
}

#[derive(Clone, Default, Deserialize, Serialize)]
#[serde(default)]
pub struct Output {
    pub name: String,
    identity: String,
    pub enabled: bool,
    pub mode: String,
    #[serde(rename = "currentFormat", skip_serializing_if = "String::is_empty")]
    pub current_format: String,
    pub position: String,
    pub scale: f64,
    pub transform: u8,
    pub mirror: String,
}

#[derive(Deserialize, Serialize)]
pub struct Layout {
    pub topology: String,
    pub primary: String,
    pub outputs: Vec<Output>,
}

#[derive(Deserialize, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Preset {
    Extend,
    Duplicate,
    Internal,
    External,
    Custom,
}

#[derive(Deserialize)]
pub struct Request {
    preset: Preset,
    primary: Option<String>,
    #[serde(default)]
    changes: BTreeMap<String, Change>,
}

#[derive(Deserialize)]
struct Change {
    mode: Option<String>,
    position: Option<String>,
    scale: Option<f64>,
}

impl Monitor {
    fn mode(&self) -> String {
        if self.width <= 0 || self.height <= 0 {
            return self.preferred();
        }
        let prefix = format!("{}x{}@", self.width, self.height);
        // Hyprland advertises refresh rates rounded to 0.01 Hz.
        let refresh = self.refresh_rate.get();
        let hz = refresh.parse::<f64>().unwrap_or_default();
        self.available_modes
            .iter()
            .filter_map(|mode| {
                let advertised: f64 = mode.strip_prefix(&prefix)?.parse().ok()?;
                let delta = ((advertised - hz).abs() * 1000.).round() as u64;
                (delta <= 5).then_some((delta, mode))
            })
            .min_by_key(|(delta, _)| *delta)
            .map(|(_, m)| m.clone())
            .unwrap_or_else(|| format!("{prefix}{refresh}"))
    }

    fn preferred(&self) -> String {
        self.available_modes
            .first()
            .cloned()
            .unwrap_or_else(|| "preferred".into())
    }
}

pub struct Snapshot {
    monitors: Vec<Monitor>,
    pub topology: String,
}

impl Snapshot {
    pub fn new(mut monitors: Vec<Monitor>) -> Result<Self> {
        let mut names = BTreeMap::new();
        let mut counts = BTreeMap::new();
        for m in &mut monitors {
            let name = &m.output.name;
            if name.is_empty() {
                return Err("missing monitor name".into());
            }
            names.insert(m.id.to_string(), name.clone());
            for field in [&mut m.description, &mut m.make, &mut m.model, &mut m.serial] {
                field.truncate(field.trim_end().len());
            }
            let connector = name.split('-').next().unwrap_or_default();
            m.internal = ["eDP", "LVDS", "DSI"]
                .iter()
                .any(|c| connector.eq_ignore_ascii_case(c));
            for mode in &mut m.available_modes {
                if mode.ends_with("Hz") {
                    mode.truncate(mode.len() - 2);
                }
            }
            let identity = if !m.serial.is_empty() {
                format!("edid:{}|{}|{}", m.make, m.model, m.serial)
            } else if !m.description.is_empty() {
                format!("description:{}", m.description)
            } else {
                format!("connector:{name}")
            };
            *counts.entry(identity.clone()).or_insert(0) += 1;
            m.output.identity = identity;
            m.output.enabled = !m.disabled;
            m.output.position = format!("{}x{}", m.x, m.y);
            m.output.mode = m.mode();
            if m.output.scale <= 0. {
                m.output.scale = 1.;
            }
        }
        let mut keys = Vec::new();
        for m in &mut monitors {
            let o = &mut m.output;
            if counts[&o.identity] > 1 {
                o.identity.push_str(&format!("|connector:{}", o.name));
            }
            let id = match &m.mirror_of {
                Value::String(s) => s.clone(),
                id => id.to_string(),
            };
            o.mirror = names.get(&id).cloned().unwrap_or_default();
            keys.push(o.identity.as_str());
        }
        keys.sort_unstable();
        Ok(Self {
            topology: keys.join("\x1f"),
            monitors,
        })
    }

    pub fn status(&self, available: bool, pending: Value) -> Value {
        let internal = self.monitors.iter().filter(|m| m.internal).count();
        json!({
            "supported": true, "topology": self.topology, "outputs": self.monitors,
            "activeCount": self.monitors.iter().filter(|m|m.output.enabled).count(),
            "internalCount": internal, "externalCount": self.monitors.len() - internal,
            "profileAvailable": available, "pending": pending
        })
    }

    pub fn layout(&self) -> Layout {
        let primary = self
            .monitors
            .iter()
            .find(|m| m.focused)
            .or_else(|| self.monitors.iter().find(|m| m.output.enabled))
            .or(self.monitors.first());
        Layout {
            topology: self.topology.clone(),
            primary: primary.map(|m| m.output.name.clone()).unwrap_or_default(),
            outputs: self.monitors.iter().map(|m| m.output.clone()).collect(),
        }
    }

    pub fn requested(&self, mut request: Request) -> Result<Layout> {
        use Preset::*;
        let preset = request.preset;
        let mut layout = self.layout();
        let enabled = |m: &Monitor| match preset {
            Internal => m.internal,
            External => !m.internal,
            Custom => m.output.enabled,
            _ => true,
        };
        if self.monitors.is_empty() {
            return Err("no connected displays".into());
        }
        if preset == Duplicate && self.monitors.len() < 2 {
            return Err("duplicate mode needs two displays".into());
        }
        let primary = request.primary.unwrap_or(layout.primary);
        let selected = self
            .monitors
            .iter()
            .find(|m| m.output.name == primary)
            .ok_or("selected main display is not connected")?;
        let primary = if enabled(selected) {
            selected
        } else {
            self.monitors
                .iter()
                .find(|m| enabled(m))
                .ok_or("no display matches this preset")?
        };
        layout.primary = primary.output.name.clone();

        for (m, o) in self.monitors.iter().zip(&mut layout.outputs) {
            if preset == Custom {
                let Some(change) = request.changes.remove(&o.name) else {
                    continue;
                };
                if let Some(mode) = change.mode {
                    if mode != o.mode && mode != "preferred" && !m.available_modes.contains(&mode) {
                        return Err("invalid display mode".into());
                    }
                    o.mode = mode;
                }
                if let Some(position) = change.position {
                    o.position = position;
                }
                o.scale = change.scale.unwrap_or(o.scale);
                continue;
            }

            if !o.enabled {
                o.mode = m.preferred();
            }
            o.enabled = enabled(m);
            o.mirror.clear();
            if !o.enabled {
                continue;
            }
            let main = o.name == layout.primary;
            let position = if main || preset == Duplicate {
                "0x0"
            } else {
                "auto-right"
            };
            o.position = position.into();
            if !main && preset == Duplicate {
                o.mirror.clone_from(&layout.primary);
            }
        }
        if !request.changes.is_empty() && preset == Custom {
            return Err("connected displays changed; refresh the layout".into());
        }
        self.validate(&layout)?;
        Ok(layout)
    }

    fn validate(&self, layout: &Layout) -> Result<()> {
        if !layout.outputs.iter().any(|o| o.enabled) {
            return Err("layout would disable all displays".into());
        }
        let mut rectangles = Vec::new();
        for (o, m) in layout.outputs.iter().zip(&self.monitors) {
            if !(0.5..=4.).contains(&o.scale) {
                return Err("display scale must be between 0.5 and 4".into());
            }
            if !o.enabled
                || matches!(
                    o.position.as_str(),
                    "auto" | "auto-left" | "auto-right" | "auto-up" | "auto-down"
                )
            {
                continue;
            }
            let (x, y) = pair(&o.position).ok_or("invalid display position")?;
            if !o.mirror.is_empty() {
                continue;
            }
            let size = o
                .mode
                .split_once('@')
                .map_or(o.mode.as_str(), |(size, _)| size);
            let (mut w, mut h) = pair(size).unwrap_or((m.width, m.height));
            if o.transform % 2 == 1 {
                std::mem::swap(&mut w, &mut h);
            }
            let (left, top) = (x as f64, y as f64);
            let (right, bottom) = (left + w as f64 / o.scale, top + h as f64 / o.scale);
            for &(name, l, t, r, b) in &rectangles {
                if left < r && l < right && top < b && t < bottom {
                    return Err(format!("{name} overlaps {}", o.name).into());
                }
            }
            rectangles.push((&o.name, left, top, right, bottom));
        }
        Ok(())
    }
}

fn pair(text: &str) -> Option<(i32, i32)> {
    let (a, b) = text.split_once('x')?;
    Some((a.parse().ok()?, b.parse().ok()?))
}

// Profiles refer to physical displays. Only live layouts use connector names.
impl Layout {
    fn identity(&self, name: &str) -> &str {
        self.outputs
            .iter()
            .find(|o| o.name == name)
            .map_or("", |o| &o.identity)
    }

    pub fn confirmed_profile(&self, desired: &Layout) -> Result<Value> {
        if self.topology != desired.topology {
            return Err("connected displays changed; test the layout again".into());
        }
        let mut outputs = Vec::new();
        for want in &desired.outputs {
            let actual = self
                .outputs
                .iter()
                .find(|o| o.identity == want.identity)
                .ok_or("missing output")?;
            if actual.enabled != want.enabled
                || (want.enabled
                    && ((want.mode != "preferred" && actual.mode != want.mode)
                        || (actual.scale - want.scale).abs() > 0.005
                        || actual.transform != want.transform
                        || self.identity(&actual.mirror) != desired.identity(&want.mirror)
                        || (want.mirror.is_empty()
                            && !want.position.starts_with("auto")
                            && actual.position != want.position)))
            {
                return Err(
                    format!("display settings did not take effect on {}", actual.name).into(),
                );
            }
            // Persist resolved automatic positions, but keep the mode of a sleeping output.
            let o = if want.enabled { actual } else { want };
            outputs.push(json!({
                "identity": o.identity, "enabled": o.enabled, "mode": o.mode, "position": o.position,
                "scale": o.scale, "transform": o.transform, "mirrorIdentity": desired.identity(&want.mirror)
            }));
        }
        Ok(json!({
            "topology": self.topology,
            "primaryIdentity": desired.identity(&desired.primary),
            "outputs": outputs
        }))
    }
}

impl Snapshot {
    pub fn restore(&self, profile: &Value) -> Result<Layout> {
        let saved = profile["outputs"]
            .as_array()
            .ok_or("invalid display profile")?;
        let mut layout = self.layout();
        if saved.len() != layout.outputs.len() {
            return Err("display profile does not match the connected outputs".into());
        }
        let name_for = |id: &Value| -> Result<String> {
            if id == "" {
                return Ok(String::new());
            }
            let m = self
                .monitors
                .iter()
                .find(|m| id == &m.output.identity)
                .ok_or("unknown display identity")?;
            Ok(m.output.name.clone())
        };
        layout.primary = name_for(&profile["primaryIdentity"])?;
        for o in &mut layout.outputs {
            let entry = saved
                .iter()
                .find(|s| s["identity"] == o.identity)
                .ok_or("display profile is missing a connected output")?;
            let mut restored: Output = serde_json::from_value(entry.clone())?;
            if !entry["enabled"].is_boolean() || restored.mode.is_empty() || restored.transform > 7
            {
                return Err("invalid saved output settings".into());
            }
            restored.name.clone_from(&o.name);
            restored.current_format.clone_from(&o.current_format);
            restored.mirror = name_for(&entry["mirrorIdentity"])?;
            if entry["transform"].is_null() {
                restored.transform = o.transform;
            }
            *o = restored;
        }
        self.validate(&layout)?;
        Ok(layout)
    }
}

#[test]
fn rotated_scaled_displays_may_touch_but_not_overlap() {
    let monitors = serde_json::from_str(
        r#"[
            {"name":"eDP-1","width":2880,"height":1800,"refreshRate":120,"scale":2},
            {"name":"DP-5","width":3440,"height":1440,"refreshRate":240,"scale":1.25,"transform":1}
        ]"#,
    )
    .unwrap();
    let snapshot = Snapshot::new(monitors).unwrap();
    let mut layout = snapshot.layout();
    // The panel is 1440 logical pixels wide; the rotated monitor is 1152.
    for (position, valid) in [("-1440x0", true), ("1152x0", true), ("1151x0", false)] {
        layout.outputs[0].position = position.into();
        assert_eq!(snapshot.validate(&layout).is_ok(), valid, "{position}");
    }
}

#[test]
fn saved_layout_does_not_pin_scanout_format() {
    let snapshot = |format| {
        let outputs = json!([{"name":"DP-1", "currentFormat":format, "width":1920, "height":1080}]);
        Snapshot::new(serde_json::from_value(outputs).unwrap()).unwrap()
    };
    let layout = snapshot("XRGB2101010").layout();
    let saved = layout.confirmed_profile(&layout).unwrap();
    assert!(saved["outputs"][0].get("currentFormat").is_none());
    let restored = snapshot("XRGB8888").restore(&saved).unwrap();
    assert_eq!(restored.outputs[0].current_format, "XRGB8888");
}
