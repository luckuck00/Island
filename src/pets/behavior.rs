// 0 hidden, 1 still, 2 gentle motion. No periodic background work.
#[no_mangle]
pub extern "C" fn pet_mode(enabled: bool, only_open: bool, open: bool, reduced: bool) -> i32 {
    if !enabled || (only_open && !open) {
        0
    } else if reduced {
        1
    } else {
        2
    }
}
#[test]
fn modes() {
    assert_eq!(pet_mode(true, true, false, false), 0);
    assert_eq!(pet_mode(true, false, false, true), 1);
    assert_eq!(pet_mode(true, true, true, false), 2);
}
