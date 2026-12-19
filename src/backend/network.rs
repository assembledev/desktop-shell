use serde::Deserialize;
use serde_json::{json, Value};
use std::net::Ipv6Addr;
use std::process::Command;
use std::{env, fs};

fn query<T: serde::de::DeserializeOwned>(program: &str, args: &[&str]) -> Option<T> {
    let output = Command::new(program).args(args).output().ok()?;
    if !output.status.success() {
        return None;
    }
    serde_json::from_slice(&output.stdout).ok()
}

#[derive(Deserialize)]
struct Route {
    dev: Option<String>,
    #[serde(default)]
    metric: u32,
}

fn route_rank(iface: &str, routes: &[Vec<Route>; 2]) -> (usize, u32) {
    for (family, table) in routes.iter().enumerate() {
        let defaults = table.iter().filter(|r| r.dev.as_deref() == Some(iface));
        if let Some(metric) = defaults.map(|r| r.metric).min() {
            return (family, metric);
        }
    }
    (2, 0)
}

fn addresses(property: &Value) -> Vec<String> {
    property["data"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|entry| entry["address"]["data"].as_str())
        .filter(|s| !s.starts_with("fe80:"))
        .map(str::to_owned)
        .collect()
}

fn snapshot(objects: &Value, details: bool) -> Value {
    let Some(all) = objects.as_object() else {
        return json!({"available": false, "connected": false, "interface": "", "type": ""});
    };
    let devices: Vec<_> = all
        .values()
        .filter_map(|obj| {
            let device = &obj["org.freedesktop.NetworkManager.Device"];
            if device["State"]["data"] != 100 {
                return None;
            }
            let iface = device["Interface"]["data"].as_str()?;
            let kind = match device["DeviceType"]["data"].as_u64()? {
                1 => "ethernet",
                2 => "wifi",
                _ => return None,
            };
            Some((iface, kind, device, obj))
        })
        .collect();
    // Only consult the routing table if multiple physical links are active.
    // Prefer IPv4 defaults, then IPv6. Ethernet breaks metric ties.
    let routes = if devices.len() > 1 {
        ["-4", "-6"].map(|family| {
            query("ip", &["-j", family, "route", "show", "default"]).unwrap_or_default()
        })
    } else {
        Default::default()
    };
    let uplink = devices
        .into_iter()
        .min_by_key(|(iface, kind, ..)| (route_rank(iface, &routes), *kind, *iface));
    let Some((iface, kind, device, obj)) = uplink else {
        return json!({"available": true, "connected": false, "interface": "", "type": ""});
    };
    let mut result = json!({
        "available": true, "connected": true, "interface": iface, "type": kind, "detailed": details,
        "frequencyMHz": null, "linkMbps": null, "rxBytes": null, "txBytes": null
    });
    if !details {
        return result;
    }

    // busctl wraps each D-Bus property in {type, data}. Resolve object paths
    // against this same reply, including when a device has only one IP family.
    let resolve = |prop: &Value| &objects[prop["data"].as_str().unwrap_or("")];
    let ip4 = &resolve(&device["Ip4Config"])["org.freedesktop.NetworkManager.IP4Config"];
    let ip6 = &resolve(&device["Ip6Config"])["org.freedesktop.NetworkManager.IP6Config"];
    let active =
        &resolve(&device["ActiveConnection"])["org.freedesktop.NetworkManager.Connection.Active"];
    result["connection"] = json!(active["Id"]["data"].as_str().unwrap_or(""));
    result["ipv4"] = json!(addresses(&ip4["AddressData"]));
    result["ipv6"] = json!(addresses(&ip6["AddressData"]));
    result["gateway"] = json!(ip4["Gateway"]["data"].as_str().unwrap_or(""));
    result["gateway6"] = json!(ip6["Gateway"]["data"].as_str().unwrap_or(""));
    let dns6: Vec<[u8; 16]> =
        serde_json::from_value(ip6["Nameservers"]["data"].clone()).unwrap_or_default();
    let mut dns = addresses(&ip4["NameserverData"]);
    dns.extend(dns6.into_iter().map(|ip| Ipv6Addr::from(ip).to_string()));
    result["dns"] = json!(dns);

    let sys = env::var("DESKTOP_SHELL_SYS_ROOT").unwrap_or_else(|_| "/sys".into());
    let read = |field: &str| {
        fs::read_to_string(format!("{sys}/class/net/{iface}/{field}"))
            .ok()?
            .trim()
            .parse::<u64>()
            .ok()
    };
    result["rxBytes"] = json!(read("statistics/rx_bytes"));
    result["txBytes"] = json!(read("statistics/tx_bytes"));
    if kind == "wifi" {
        let wifi = &obj["org.freedesktop.NetworkManager.Device.Wireless"];
        let ap = &resolve(&wifi["ActiveAccessPoint"])["org.freedesktop.NetworkManager.AccessPoint"];
        let kbps = wifi["Bitrate"]["data"].as_f64().filter(|v| *v > 0.);
        result["frequencyMHz"] = json!(ap["Frequency"]["data"].as_u64().filter(|v| *v > 0));
        result["linkMbps"] = json!(kbps.map(|v| v / 1000.));
    } else {
        result["linkMbps"] = json!(read("speed").filter(|v| *v > 0));
    }
    result
}

fn main() {
    let details = match env::args().nth(1).as_deref() {
        None | Some("link") => false,
        Some("details") => true,
        _ => std::process::exit(2),
    };
    let reply: Value = query(
        "busctl",
        &[
            "--system",
            "--timeout=2s",
            "--auto-start=no",
            "--json=short",
            "call",
            "org.freedesktop.NetworkManager",
            "/org/freedesktop",
            "org.freedesktop.DBus.ObjectManager",
            "GetManagedObjects",
        ],
    )
    .unwrap_or_default();
    println!("{}", snapshot(&reply["data"][0], details));
}
