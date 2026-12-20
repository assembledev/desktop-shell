use crate::Result;
use serde::de::DeserializeOwned;
use std::env;
use std::fs::File;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::time::Duration;

pub fn escape(bytes: &[u8]) -> String {
    use std::fmt::Write;
    let mut path = String::new();
    for &b in bytes {
        if b.is_ascii_alphanumeric() || b"-_.~".contains(&b) {
            path.push(b as char);
        } else {
            write!(path, "%{b:02X}").unwrap();
        }
    }
    path
}

pub fn json<T: DeserializeOwned>(method: &str, path: &str, seconds: u64) -> Result<T> {
    let mut bytes = Vec::new();
    request(method, path, seconds, None, &mut bytes)?;
    Ok(serde_json::from_slice(&bytes)?)
}

// One request per local socket. HTTP/1.0 asks tailscaled for a fixed-length
// or close-delimited response, so file bodies stream without chunk decoding.
pub fn request(
    method: &str,
    path: &str,
    seconds: u64,
    upload: Option<File>,
    mut output: impl Write,
) -> Result<u64> {
    let socket = env::var_os("DESKTOP_SHELL_TAILSCALE_SOCKET")
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "/var/run/tailscale/tailscaled.sock".into());
    let mut stream = UnixStream::connect(socket)?;
    let timeout = Some(Duration::from_secs(seconds));
    stream.set_read_timeout(timeout)?;
    stream.set_write_timeout(timeout)?;
    let size = match &upload {
        Some(file) => file.metadata()?.len(),
        None => 0,
    };
    write!(stream, "{method} /localapi/v0/{path} HTTP/1.0\r\nHost: local-tailscaled.sock\r\nContent-Length: {size}\r\nConnection: close\r\n\r\n")?;
    if let Some(file) = upload {
        if io::copy(&mut file.take(size), &mut stream)? != size {
            return Err("file size changed during upload".into());
        }
    }

    let mut response = BufReader::new(stream);
    let mut line = String::new();
    response.read_line(&mut line)?;
    let code: u16 = line
        .split_whitespace()
        .nth(1)
        .ok_or("missing LocalAPI status")?
        .parse()?;
    if !(200..300).contains(&code) {
        return Err(format!("Tailscale LocalAPI returned HTTP {code}").into());
    }
    let mut length = None;
    loop {
        line.clear();
        response.read_line(&mut line)?;
        if line == "\r\n" {
            break;
        }
        let (key, value) = line.split_once(':').ok_or("invalid LocalAPI headers")?;
        if key.eq_ignore_ascii_case("Content-Length") {
            length = Some(value.trim().parse::<u64>()?);
        } else if key.eq_ignore_ascii_case("Transfer-Encoding") {
            return Err("unexpected LocalAPI transfer encoding".into());
        }
    }
    let received = io::copy(&mut response.take(length.unwrap_or(u64::MAX)), &mut output)?;
    if length.is_some_and(|n| n != received) {
        return Err("incomplete LocalAPI response".into());
    }
    Ok(received)
}
