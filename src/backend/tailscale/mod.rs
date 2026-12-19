mod api;
mod files;

use crate::{providers, Result};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashMap;
use std::io;

#[derive(Deserialize)]
pub struct Status {
    #[serde(rename = "BackendState")]
    pub state: String,
    #[serde(rename = "Self")]
    local: Option<Peer>,
    #[serde(rename = "Peer")]
    peers: Option<HashMap<String, Peer>>,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default, rename_all = "PascalCase")]
struct Peer {
    #[serde(rename = "ID")]
    id: Option<String>,
    host_name: Option<String>,
    #[serde(rename = "DNSName")]
    dns_name: String,
    #[serde(rename = "OS")]
    os: String,
    #[serde(rename = "TailscaleIPs")]
    addresses: Option<Vec<String>>,
    tags: Option<Vec<String>>,
    online: bool,
    active: bool,
    expired: bool,
    last_seen: String,
    sharee_node: bool,
    taildrop_target: u32,
    peer_relay: String,
    cur_addr: String,
    relay: String,
}

fn route(peer: &str, endpoint: &str, relay: bool) -> &'static str {
    if !peer.is_empty() {
        "peer-relay"
    } else if !endpoint.is_empty() {
        "direct"
    } else if relay {
        "relay"
    } else {
        "unknown"
    }
}

impl Peer {
    fn name(&self) -> Option<&str> {
        if self.dns_name.is_empty() {
            self.host_name.as_deref()
        } else {
            self.dns_name.split('.').next()
        }
    }

    fn summary(&self) -> Value {
        let connection = if !self.online {
            "offline"
        } else if !self.active {
            "idle"
        } else {
            route(&self.peer_relay, &self.cur_addr, !self.relay.is_empty())
        };
        json!({
            "id": self.id, "name": self.name(), "hostname": self.host_name.as_deref().unwrap_or_default(),
            "dnsName": self.dns_name.trim_end_matches('.'), "os": self.os,
            "addresses": self.addresses.as_deref().unwrap_or_default(),
            "tags": self.tags.as_deref().unwrap_or_default(), "online": self.online,
            "lastSeen": self.last_seen, "expired": self.expired, "canSend": self.taildrop_target == 1,
            "connection": connection, "relay": self.relay
        })
    }
}

pub fn status() -> Result<Status> {
    api::json("GET", "status", 4)
}

impl Status {
    fn visible(&self) -> impl Iterator<Item = &Peer> {
        self.peers
            .iter()
            .flat_map(|peers| peers.values())
            .filter(|peer| self.state == "Running" && !peer.sharee_node)
    }

    fn snapshot(&self, inbox: bool) -> Value {
        let mut peers: Vec<_> = self.visible().collect();
        peers.sort_by_cached_key(|p| {
            (
                !p.online,
                p.name().unwrap_or_default().to_ascii_lowercase(),
                &p.id,
            )
        });
        let files = if inbox { files::inbox().ok() } else { None };
        json!({
            "available":true, "connected": self.state == "Running", "state": self.state,
            "self": self.local.as_ref().unwrap_or(&Peer::default()).summary(),
            "peers": peers.into_iter().map(Peer::summary).collect::<Vec<_>>(),
            "inboxAvailable": files.is_some(), "files": files.unwrap_or_default()
        })
    }
}

fn target(id: &str) -> Result<Peer> {
    status()?
        .visible()
        .find(|peer| peer.id.as_deref() == Some(id))
        .cloned()
        .ok_or_else(|| "Tailscale peer is not available".into())
}

pub fn daemon_state(state: &str) -> Result<&'static str> {
    match state {
        "inactive" => Ok("Stopped"),
        "activating" => Ok("Starting"),
        "deactivating" => Ok("Stopping"),
        "failed" => Err("tailscaled.service is failed".into()),
        _ => Err("Tailscale LocalAPI status is unavailable".into()),
    }
}

pub fn control(state: &str) -> Result<Value> {
    let message = match state {
        "Running" => "is running",
        "NeedsLogin" | "NeedsMachineAuth" => "needs authentication",
        "NoState" | "Stopped" => "is stopped",
        "Starting" => "is starting",
        "Stopping" => "is stopping",
        "InUseOtherUser" => return Err("Tailscale is owned by another local user".into()),
        _ => return Err(format!("unsupported Tailscale backend state: {state}").into()),
    };
    Ok(json!({
        "text": if matches!(state,"Starting"|"Stopping") { "Tail…" } else { "Tail" },
        "active": state == "Running", "login": matches!(state,"NeedsLogin"|"NeedsMachineAuth"),
        "tooltip": format!("Tailscale {message}")
    }))
}

pub fn snapshot(action: &str) -> Result<()> {
    let status = status();
    let peers = match &status {
        Ok(s) => s.snapshot(action == "status-json"),
        Err(_) => json!({"available":false,"connected":false,"state":"Unavailable","peers":[],
                          "files":[],"inboxAvailable":false}),
    };
    if action != "control-status-json" {
        println!("{peers}");
        return Ok(());
    }
    let badge = match status {
        Ok(s) => Ok(
            control(&s.state).unwrap_or_else(|e| json!({"error":format!("desktop-shell: {e}")}))
        ),
        Err(_) => providers::service_state("tailscaled.service")
            .and_then(|state| daemon_state(&state))
            .and_then(control),
    };
    println!(
        "{}",
        json!({"control": badge.as_ref().ok(), "peers": peers})
    );
    badge.map(|_| ())
}

fn probe(peer: &Peer) -> Value {
    let failure = |state: &str, connection: &str| json!({"state":state,"milliseconds":null,"connection":connection});
    let Some(ip) = peer
        .addresses
        .as_ref()
        .and_then(|a| a.first())
        .filter(|_| peer.online)
    else {
        return failure("offline", "offline");
    };
    let path = format!("ping?ip={}&type=disco", api::escape(ip.as_bytes()));
    let response: Value = match api::json("POST", &path, 3) {
        Ok(v @ Value::Object(_)) => v,
        Err(e) if timed_out(e.as_ref()) => return failure("timeout", "unknown"),
        _ => return failure("unavailable", "unknown"),
    };
    let text = |key: &str| response[key].as_str().unwrap_or_default();
    let Some(seconds) = response["LatencySeconds"]
        .as_f64()
        .filter(|_| text("Err").is_empty())
    else {
        return failure("timeout", "unknown");
    };
    let relay = response["DERPRegionID"].as_u64().unwrap_or(0) != 0;
    json!({"state":"reachable","milliseconds":seconds * 1000.,
        "connection":route(text("PeerRelay"),text("Endpoint"),relay),"relay":text("DERPRegionCode")})
}

fn timed_out(error: &(dyn std::error::Error + 'static)) -> bool {
    error.downcast_ref::<io::Error>().is_some_and(|e| {
        matches!(
            e.kind(),
            io::ErrorKind::TimedOut | io::ErrorKind::WouldBlock
        )
    })
}

pub fn ping(id: &str) -> Result<()> {
    println!("{}", probe(&target(id)?));
    Ok(())
}

pub use files::{file_info, receive, send, watch};
