// The UI supplies metadata. Never accept file paths from a character manifest.
use serde_json::Value;
use std::{
    ffi::{c_char, CStr, CString},
    fs,
    path::Path,
};
fn valid_id(s: &str) -> bool {
    matches!(s, "miso" | "mochi" | "cocoa")
        || (s.len() == 36
            && s.bytes().enumerate().all(|(i, b)| {
                if matches!(i, 8 | 13 | 18 | 23) {
                    b == b'-'
                } else {
                    b.is_ascii_hexdigit()
                }
            }))
}
fn valid(v: &Value) -> bool {
    v["version"] == 1
        && v["id"].as_str().is_some_and(valid_id)
        && v["name"].as_str().is_some_and(|n| {
            !n.trim().is_empty() && n.chars().count() <= 80 && !n.chars().any(char::is_control)
        })
}
fn list(path: &Path) -> Vec<Value> {
    let mut all = vec![];
    let Ok(entries) = fs::read_dir(path) else {
        return all;
    };
    for d in entries.flatten() {
        if !d.file_type().is_ok_and(|t| t.is_dir()) {
            continue;
        }
        let p = d.path().join("pet.json");
        if !p
            .symlink_metadata()
            .is_ok_and(|m| m.is_file() && m.len() < 16384)
        {
            continue;
        }
        if let Some(item) = fs::read(p)
            .ok()
            .and_then(|s| serde_json::from_slice::<Value>(&s).ok())
        {
            if valid(&item) && item["id"].as_str() == d.file_name().to_str() {
                all.push(item)
            }
        }
    }
    all
}
#[no_mangle]
pub unsafe extern "C" fn pet_list(path: *const c_char) -> *mut c_char {
    let Ok(name) = CStr::from_ptr(path).to_str() else {
        return std::ptr::null_mut();
    };
    CString::new(Value::Array(list(Path::new(name))).to_string())
        .unwrap()
        .into_raw()
}
#[no_mangle]
pub unsafe extern "C" fn pet_valid(s: *const c_char) -> bool {
    serde_json::from_slice::<Value>(CStr::from_ptr(s).to_bytes()).is_ok_and(|v| valid(&v))
}
#[test]
fn validation() {
    assert!(valid_id("F1F10233-1234-1234-1234-000000000001"));
    assert!(!valid_id("../invalid"));
    assert!(!valid(
        &serde_json::json!({"version":1,"id":"miso","name":" "})
    ));
}
#[test]
fn catalog() {
    let root = std::env::temp_dir().join(format!("island-fixtures-{}", std::process::id()));
    fs::create_dir(&root).unwrap();
    for i in 0..100 {
        let id = format!("A0000000-5555-5555-5555-{i:012}");
        let dir = root.join(&id);
        fs::create_dir(&dir).unwrap();
        fs::write(
            dir.join("pet.json"),
            serde_json::json!({"version":1,"name":"Pet","id":id}).to_string(),
        )
        .unwrap();
    }
    assert_eq!(list(&root).len(), 100);
    fs::remove_dir_all(root).unwrap()
}
