use super::{api, target};
use crate::{invalid, Result};
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::ffi::{OsStr, OsString};
use std::fs::{self, File};
use std::io;
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;

#[derive(Deserialize, Serialize)]
#[serde(rename_all(deserialize = "PascalCase"))]
pub struct InboxFile {
    name: String,
    size: u64,
}

pub fn inbox() -> Result<Vec<InboxFile>> {
    Ok(api::json::<Option<_>>("GET", "files/", 4)?.unwrap_or_default())
}

pub fn watch(wait: &str) -> Result<()> {
    let path = format!("files/?waitsec={wait}");
    api::request(
        "GET",
        &path,
        wait.parse::<u64>()? + 5,
        None,
        io::stdout().lock(),
    )?;
    Ok(())
}

fn open(path: &Path) -> (File, &OsStr) {
    if let Some(name) = path.file_name().filter(|_| path.is_file()) {
        if let Ok(file) = File::open(path) {
            return (file, name);
        }
    }
    invalid("Choose a readable regular file")
}

pub fn file_info(paths: &[OsString]) -> Result<()> {
    let mut files = Vec::new();
    for path in paths.iter().map(Path::new) {
        let (file, name) = open(path);
        files.push(json!({
            "path": path.to_string_lossy(), "name": name.to_string_lossy(),
            "size": file.metadata()?.len()
        }));
    }
    println!("{}", serde_json::Value::Array(files));
    Ok(())
}

pub fn send(id: &str, paths: &[OsString], report: bool) -> Result<()> {
    for path in paths.iter().map(Path::new) {
        let (file, name) = open(path);
        if target(id)?.taildrop_target != 1 {
            return Err("Device cannot receive files".into());
        }
        let url = format!(
            "file-put/{}/{}",
            api::escape(id.as_bytes()),
            api::escape(name.as_encoded_bytes())
        );
        api::request("PUT", &url, 3600, Some(file), io::sink())?;
        if report {
            println!("{}", json!({"sent":true,"path":path.to_string_lossy()}));
        }
    }
    Ok(())
}

// The chooser owns overwrite confirmation. Never use an inbox name as a local path.
pub fn receive(name: &str, destination: &Path) -> Result<()> {
    if !destination.is_absolute() || destination.file_name().is_none() {
        invalid("Destination must be an absolute file path");
    }
    let entry = inbox()?
        .into_iter()
        .find(|f| f.name == name)
        .ok_or("file is no longer in the inbox")?;
    let url = format!("files/{}", api::escape(name.as_bytes()));
    let temp = destination.with_file_name(format!(".taildrop.{}", std::process::id()));
    let file = File::options()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&temp)?;
    let saved = api::request("GET", &url, 3600, None, file).and_then(|size| {
        if size != entry.size {
            return Err("Incomplete download; file remains in inbox".into());
        }
        Ok(fs::rename(&temp, destination)?)
    });
    if let Err(err) = saved {
        let _ = fs::remove_file(temp);
        return Err(err);
    }
    let removed = api::request("DELETE", &url, 4, None, io::sink()).is_ok();
    println!(
        "{}",
        json!({"saved":true,"path":destination.to_string_lossy(),"inboxRemoved":removed})
    );
    Ok(())
}
