use crate::{config, exec, invalid, Result};
use serde_json::json;
use std::fs;

pub fn run(request: Option<&str>) -> Result<()> {
    let config = config::load()?;
    let root = config::env_path("DESKTOP_SHELL_SYS_ROOT").unwrap_or_else(|| "/sys".into());
    let dir = root.join("firmware/acpi");
    let choices = fs::read_to_string(dir.join("platform_profile_choices"));
    if let Some(profile) = request {
        if profile.is_empty()
            || !profile
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"_-".contains(&c))
        {
            invalid("invalid platform profile");
        }
        if !choices?
            .split_ascii_whitespace()
            .any(|choice| choice == profile)
        {
            invalid(&format!("unsupported platform profile: {profile}"));
        }
        return exec(config.privileged("platform-profile")?.arg(profile));
    }

    let result = match (fs::read_to_string(dir.join("platform_profile")), choices) {
        (Ok(current), Ok(list)) => json!({
            "supported": true, "writable": !config.helper().is_empty(), "profile": current.trim_end(),
            "choices": list.split_ascii_whitespace().collect::<Vec<_>>(),
        }),
        _ => json!({"supported": false, "writable": false, "profile": "", "choices": []}),
    };
    println!("{result}");
    Ok(())
}
