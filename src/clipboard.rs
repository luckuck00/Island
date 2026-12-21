use std::{
    cell::RefCell,
    ffi::{c_char, CString},
};
thread_local! {static ITEMS:RefCell<Vec<String>>=const{RefCell::new(Vec::new())};}
fn remember(items: &mut Vec<String>, value: &str) {
    if value.is_empty() {
        return;
    }
    items.retain(|s| s != value);
    items.insert(0, value.to_owned());
    items.truncate(5);
}
// UTF-8 with explicit length preserves embedded NULs. Only the UI thread calls this.
#[no_mangle]
pub unsafe extern "C" fn remember_text(bytes: *const u8, n: usize) -> *mut c_char {
    if bytes.is_null() {
        return std::ptr::null_mut();
    }
    let Ok(text) = std::str::from_utf8(std::slice::from_raw_parts(bytes, n)) else {
        return std::ptr::null_mut();
    };
    ITEMS.with_borrow_mut(|items| {
        remember(items, text);
        CString::new(serde_json::to_string(items).unwrap())
            .unwrap()
            .into_raw()
    })
}
#[no_mangle]
pub extern "C" fn clear_history() {
    ITEMS.with_borrow_mut(Vec::clear)
}
#[test]
fn recent() {
    let mut h = vec![];
    for t in ["1", "2", "3", "4", "5", "6", "3", ""] {
        remember(&mut h, t)
    }
    assert_eq!(h, ["3", "6", "5", "4", "2"]);
}
