use serde_json::{json, Value};
use std::ffi::{c_char, CStr, CString};

fn slug(input: &str) -> Option<&str> {
    let route = input
        .trim()
        .strip_prefix("https://petdex.dev/pets/")?
        .split(['?', '#'])
        .next()?;
    let name = route.strip_suffix('/').unwrap_or(route);
    (!name.is_empty()
        && name.len() <= 160
        && name
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_'))
    .then_some(name)
}

fn find(data: &[u8], slug: &str) -> Option<Value> {
    let root: Value = serde_json::from_slice(data).ok()?;
    let entry = root["pets"]
        .as_array()?
        .iter()
        .find(|v| v["slug"].as_str() == Some(slug))?;
    let uri = entry["spritesheetUrl"].as_str()?;
    let path = uri.strip_prefix("https://assets.petdex.dev/")?;
    if !["pets/", "community/", "curated/"]
        .iter()
        .any(|p| path.starts_with(p))
    {
        return None;
    }
    if path.contains("..")
        || !path
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"-_./".contains(&c))
        || !(path.ends_with(".png") || path.ends_with(".webp"))
    {
        return None;
    }
    let version = entry["spriteVersionNumber"].as_u64()?;
    if !matches!(version, 1 | 2) {
        return None;
    }
    let title: String = entry["displayName"]
        .as_str()
        .unwrap_or(slug)
        .chars()
        .filter(|c| !c.is_control())
        .take(80)
        .collect();
    Some(
        json!({"slug":slug,"name":if title.trim().is_empty(){slug}else{title.trim()},"version":version,"asset":uri,"author":entry["submittedBy"].as_str().unwrap_or("").chars().filter(|c|!c.is_control()).take(80).collect::<String>()}),
    )
}

// Null data requests URL validation only. All returned strings use release_script.
#[no_mangle]
pub unsafe extern "C" fn petdex_entry(
    input: *const c_char,
    data: *const u8,
    len: usize,
) -> *mut c_char {
    let Some(id) = CStr::from_ptr(input).to_str().ok().and_then(slug) else {
        return std::ptr::null_mut();
    };
    let result = if data.is_null() {
        Some(id.to_owned())
    } else {
        find(std::slice::from_raw_parts(data, len), id).map(|v| v.to_string())
    };
    result
        .and_then(|s| CString::new(s).ok())
        .map_or(std::ptr::null_mut(), CString::into_raw)
}
#[test]
fn urls() {
    assert_eq!(
        slug(" https://petdex.dev/pets/kyujin/?ref=x "),
        Some("kyujin")
    );
    for url in [
        "https://petdex.dev.evil/pets/x",
        "https://petdex.dev/pets/../a",
        "file:///x",
        "https://petdex.dev/pets/",
        "https://petdex.dev/pets/%2fa",
    ] {
        assert!(slug(url).is_none())
    }
}
#[test]
fn selection() {
    let mut m = json!({"pets":[{"slug":"test","displayName":"Pet","spriteVersionNumber":2,"spritesheetUrl":"https://assets.petdex.dev/pets/a/sprite.webp"}]});
    assert_eq!(
        find(m.to_string().as_bytes(), "test").unwrap()["version"],
        2
    );
    assert!(find(m.to_string().as_bytes(), "other").is_none());
    m["pets"][0]["spritesheetUrl"] = json!("https://other.invalid/a.png");
    assert!(find(m.to_string().as_bytes(), "test").is_none());
}
