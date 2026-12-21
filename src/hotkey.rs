// Carbon Event Manager ABI from CarbonEvents.h and CarbonEventsCore.h.
// Registration and callback delivery are confined to the main application thread.
use std::{
    cell::{Cell, RefCell},
    ffi::c_void,
    ptr::null_mut,
};
type Ptr = *mut c_void;
type Callback = extern "C" fn(i32);
#[repr(C)]
#[derive(Clone, Copy, Default)]
struct Key {
    signature: u32,
    id: u32,
}
#[repr(C)]
struct EventType {
    class: u32,
    kind: u32,
}
const SIG: u32 = u32::from_be_bytes(*b"ISLD");
const CLASS: u32 = u32::from_be_bytes(*b"keyb");
const DIRECT: u32 = u32::from_be_bytes(*b"----");
const TYPE: u32 = u32::from_be_bytes(*b"hkid");
const PRESS: u32 = 5;
const COUNT: usize = 13;
#[link(name = "Carbon", kind = "framework")]
extern "C" {
    fn GetApplicationEventTarget() -> Ptr;
    fn InstallEventHandler(
        target: Ptr,
        callback: unsafe extern "C" fn(Ptr, Ptr, Ptr) -> i32,
        count: u32,
        types: *const EventType,
        data: Ptr,
        out: *mut Ptr,
    ) -> i32;
    fn RemoveEventHandler(handler: Ptr) -> i32;
    fn RegisterEventHotKey(
        code: u32,
        mods: u32,
        key: Key,
        target: Ptr,
        flags: u32,
        out: *mut Ptr,
    ) -> i32;
    fn UnregisterEventHotKey(binding: Ptr) -> i32;
    fn GetEventParameter(
        event: Ptr,
        name: u32,
        kind: u32,
        actual: *mut u32,
        size: u32,
        outsize: *mut u32,
        out: Ptr,
    ) -> i32;
    fn SetEventParameter(event: Ptr, name: u32, kind: u32, size: u32, data: *const Key) -> i32;
    fn CreateEvent(
        allocator: Ptr,
        class: u32,
        kind: u32,
        time: f64,
        flags: u32,
        event: *mut Ptr,
    ) -> i32;
    fn GetCurrentEventTime() -> f64;
    fn SendEventToEventTarget(event: Ptr, target: Ptr) -> i32;
    fn ReleaseEvent(event: Ptr);
}
#[derive(Default)]
struct Hooks {
    handler: Ptr,
    keys: [Ptr; COUNT],
    chords: [u32; COUNT],
    actions: [i32; COUNT],
}
thread_local! {
 static HOOKS:RefCell<Hooks>=RefCell::new(Hooks::default());
 static ACTION:Cell<Option<Callback>>=const{Cell::new(None)};
}
unsafe extern "C" fn receive(_: Ptr, event: Ptr, _: Ptr) -> i32 {
    let mut key = Key::default();
    let err = GetEventParameter(
        event,
        DIRECT,
        TYPE,
        null_mut(),
        8,
        null_mut(),
        (&raw mut key).cast(),
    );
    if err != 0 || key.signature != SIG || key.id as usize >= COUNT {
        return -9874;
    }
    let action = HOOKS.with(|h| {
        let h = h.borrow();
        let slot = key.id as usize;
        (!h.keys[slot].is_null()).then_some(h.actions[slot])
    });
    if let (Some(f), Some(action)) = (ACTION.get(), action) {
        f(action)
    }
    0
}
#[no_mangle]
pub unsafe extern "C" fn removeShortcut() {
    ACTION.set(None);
    let old = HOOKS.take();
    for k in old.keys {
        if !k.is_null() {
            UnregisterEventHotKey(k);
        }
    }
    if !old.handler.is_null() {
        RemoveEventHandler(old.handler);
    }
}
#[no_mangle]
pub unsafe extern "C" fn installShortcut(callback: Callback) -> i32 {
    removeShortcut();
    let mut hooks = Hooks::default();
    let target = GetApplicationEventTarget();
    let spec = EventType {
        class: CLASS,
        kind: PRESS,
    };
    if InstallEventHandler(target, receive, 1, &spec, null_mut(), &mut hooks.handler) != 0 {
        return 15;
    }
    HOOKS.replace(hooks);
    ACTION.set(Some(callback));
    0
}

// Physical slots keep stable Carbon IDs when shortcuts exchange actions.
// Reserve every new combination before releasing any working binding.
#[no_mangle]
pub unsafe extern "C" fn configureShortcuts(input: *const u32, count: usize, partial: bool) -> i32 {
    if count != COUNT || input.is_null() {
        return -1;
    }
    let requested = std::slice::from_raw_parts(input, count);
    HOOKS.with(|cell| {
        let mut old = cell.borrow_mut();
        if old.handler.is_null() {
            return -1;
        }
        let mut next = Hooks {
            handler: old.handler,
            ..Default::default()
        };
        let mut added = Vec::new();
        let mut failed = 0;
        for (i, &chord) in requested.iter().enumerate() {
            if chord == 0 {
                continue;
            }
            if requested[..i].contains(&chord) {
                return -1;
            }
            if let Some(slot) = old.chords.iter().position(|&c| c == chord) {
                next.keys[slot] = old.keys[slot];
                next.chords[slot] = chord;
                next.actions[slot] = i as i32;
            }
        }
        for (i, &chord) in requested.iter().enumerate() {
            if chord == 0 || next.chords.contains(&chord) {
                continue;
            }
            let slot = next.chords.iter().position(|&c| c == 0).unwrap();
            let key = Key {
                signature: SIG,
                id: slot as u32,
            };
            let mut handle = null_mut();
            if RegisterEventHotKey(
                chord & 255,
                chord >> 8,
                key,
                GetApplicationEventTarget(),
                1, // kEventHotKeyExclusive
                &mut handle,
            ) != 0
            {
                failed |= 1 << i;
                if !partial {
                    for h in added {
                        UnregisterEventHotKey(h);
                    }
                    return failed;
                }
            } else {
                added.push(handle);
                next.keys[slot] = handle;
                next.chords[slot] = chord;
                next.actions[slot] = i as i32;
            }
        }
        for (slot, &h) in old.keys.iter().enumerate() {
            if !h.is_null() && h != next.keys[slot] {
                UnregisterEventHotKey(h);
            }
        }
        *old = next;
        failed
    })
}
#[no_mangle]
pub unsafe extern "C" fn checkShortcut(i: i32) -> i32 {
    let slot = HOOKS.with(|h| {
        let h = h.borrow();
        (0..COUNT).find(|&s| !h.keys[s].is_null() && h.actions[s] == i)
    });
    let Some(slot) = slot else { return -1 };
    let mut event = null_mut();
    let key = Key {
        signature: SIG,
        id: slot as u32,
    };
    let err = CreateEvent(
        null_mut(),
        CLASS,
        PRESS,
        GetCurrentEventTime(),
        0,
        &mut event,
    );
    if err != 0 {
        return err;
    }
    let mut result = SetEventParameter(event, DIRECT, TYPE, 8, &key);
    if result == 0 {
        result = SendEventToEventTarget(event, GetApplicationEventTarget())
    }
    ReleaseEvent(event);
    result
}
