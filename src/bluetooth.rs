use serde_json::{json, Value};
use std::{
    ffi::{c_char, CString},
    process::Command,
};
fn parse(data: &[u8]) -> Option<Value> {
    let root: Value = serde_json::from_slice(data).ok()?;
    for adapter in root.get("SPBluetoothDataType")?.as_array()? {
        for entry in adapter["device_connected"].as_array().into_iter().flatten() {
            for (name, f) in entry.as_object()? {
                if !name.to_lowercase().contains("airpods")
                    && !(f["device_vendorID"] == "0x004C" && f["device_minorType"] == "Headphones")
                {
                    continue;
                }
                let mut levels = vec![];
                for (key, label) in [
                    ("Left", "左"),
                    ("Right", "右"),
                    ("Case", "盒"),
                    ("Main", "耳機"),
                    ("", "耳機"),
                ] {
                    if let Some(s) = f[format!("device_batteryLevel{key}")].as_str() {
                        if let Some(n) = s
                            .trim()
                            .strip_suffix('%')
                            .and_then(|v| v.trim().parse::<u8>().ok())
                            .filter(|n| *n <= 100)
                        {
                            let v = format!("{label} {n}%");
                            if !levels.contains(&v) {
                                levels.push(v)
                            }
                        }
                    }
                }
                return Some(json!({"name":name,"levels":levels}));
            }
        }
    }
    Some(Value::Null)
}
// Null pointer = failed probe, JSON null = disconnected.
#[no_mangle]
pub extern "C" fn read_pods() -> *mut c_char {
    Command::new("/usr/sbin/system_profiler")
        .args(["SPBluetoothDataType", "-json", "-timeout", "8"])
        .output()
        .ok()
        .filter(|out| out.status.success())
        .and_then(|out| parse(&out.stdout))
        .map_or(std::ptr::null_mut(), |v| {
            CString::new(v.to_string()).unwrap().into_raw()
        })
}
#[test]
fn battery() {
    let input = json!({"SPBluetoothDataType":[{"device_connected":[{"AirPods":{"device_batteryLevelLeft":"88%","device_batteryLevelRight":"300%","device_batteryLevelCase":"5%"}}]}]});
    assert_eq!(
        parse(input.to_string().as_bytes()).unwrap()["levels"],
        json!(["左 88%", "盒 5%"])
    );
    assert_eq!(parse(br#"{"SPBluetoothDataType":[{}]}"#), Some(Value::Null));
    assert!(parse(b"invalid").is_none());
}
