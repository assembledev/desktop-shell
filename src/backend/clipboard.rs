use serde::Serialize;
use std::io::{self, BufWriter, Write};
use std::process::Command;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Entry<'a> {
    entry_id: &'a str,
    label: &'a str,
    kind: &'a str,
    dimensions: &'a str,
    size: &'a str,
    image: bool,
}

fn digits(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())
}

// cliphist represents images as "[[ binary data 12 KiB png 640x480 ]]".
fn image_fields(label: &str) -> Option<(&str, &str, &str)> {
    let fields = label.strip_prefix("[[ binary data ")?.strip_suffix(" ]]")?;
    let (info, dimensions) = fields.rsplit_once(' ')?;
    let (size, kind) = info.rsplit_once(' ')?;
    let (width, height) = dimensions.split_once('x')?;
    if size.is_empty() || !digits(width) || !digits(height) {
        return None;
    }
    match kind {
        "png" | "jpg" | "jpeg" | "webp" | "bmp" | "gif" => Some((kind, dimensions, size)),
        _ => None,
    }
}

fn entry(line: &str) -> Option<Entry<'_>> {
    let (entry_id, label) = line.split_once('\t')?;
    if !digits(entry_id) {
        return None;
    }
    let (kind, dimensions, size) = image_fields(label).unwrap_or(("text", "", ""));
    Some(Entry {
        entry_id,
        label,
        kind,
        dimensions,
        size,
        image: kind != "text",
    })
}

pub fn list() -> io::Result<()> {
    // These labels double as the picker's search index. Keep long URLs
    // searchable without decoding unbounded clipboard contents.
    let output = Command::new("cliphist")
        .args(["-preview-width", "1024", "list"])
        .output()?;
    if !output.status.success() {
        if output.stderr.trim_ascii() == b"opening db: please store something first" {
            return io::stdout().write_all(b"[]\n");
        }
        return Err(io::Error::other("could not read clipboard history"));
    }

    let text = String::from_utf8_lossy(&output.stdout);
    let entries: Vec<_> = text.split('\n').filter_map(entry).collect();
    let mut out = BufWriter::new(io::stdout().lock());
    serde_json::to_writer(&mut out, &entries)?;
    writeln!(out)?;
    out.flush()
}

#[test]
fn cliphist_preserves_text_and_recognizes_image_metadata() {
    let text = entry("101\tText with <markup> and a tab\tinside").unwrap();
    assert_eq!(text.label, "Text with <markup> and a tab\tinside");
    assert!(!text.image);
    let image = entry("102\t[[ binary data 12 KiB png 640x480 ]]").unwrap();
    assert!(image.image);
    assert_eq!(image.kind, "png");
    assert_eq!(image.dimensions, "640x480");
    assert_eq!(image.size, "12 KiB");
    assert!(entry("not-an-id\ttext").is_none());
}
