use std::ffi::{c_char, CString};
// Browser scripts only return media titles. Match the selected tab again before acting.
fn browser_script(safari: bool, window: i32, tab: i32, action: i32, expected: u32) -> String {
    let app = if safari { "Safari" } else { "Google Chrome" };
    let select = if safari {
        "set current tab of w to t"
    } else {
        "set active tab index of w to j"
    };
    let js = include_str!("../scripts/player.js")
        .replace("ACTION", &action.to_string())
        .replace("EXPECTED", &expected.to_string())
        .replace('\n', " ");
    let run = if safari {
        format!("do JavaScript \"{js}\" in t")
    } else {
        format!("execute t javascript \"{js}\"")
    };
    let title = if safari { "name" } else { "title" };
    let body = match action {
        5 => format!(
            r#"set playback to "unknown"
try
set playback to ({run})
end try
set outputText to outputText & i & (character id 9) & j & (character id 9) & playback & (character id 9) & ({title} of t) & linefeed"#
        ),
        -1 => {
            format!("set outputText to outputText & i & (character id 9) & j & (character id 9) & ({title} of t) & linefeed")
        }
        0 => format!("{select}\ntry\nset index of w to 1\nend try\nactivate\nreturn \"ok\""),
        _ => format!("return ({run})"),
    };
    let (first_w, last_w, first_t, last_t) = if window > 0 && tab > 0 {
        (
            window.to_string(),
            window.to_string(),
            tab.to_string(),
            tab.to_string(),
        )
    } else {
        (
            "1".into(),
            "(count windows)".into(),
            "1".into(),
            "(count tabs of w)".into(),
        )
    };
    format!(
        r#"tell application "{app}"
set outputText to ""
repeat with i from {first_w} to {last_w}
if {window} = 0 or i = {window} then
set w to window i
repeat with j from {first_t} to {last_t}
if {tab} = 0 or j = {tab} then
set t to tab j of w
set u to ""
try
set u to URL of t
end try
if u starts with "https://youtube.com/" or u starts with "https://m.youtube.com/" or u starts with "https://www.youtube.com/" or u starts with "https://music.youtube.com/" or u starts with "https://open.spotify.com/" or u starts with "https://play.kkbox.com/" then
{body}
end if
end if
end repeat
end if
end repeat
return outputText
end tell"#
    )
}
#[no_mangle]
pub extern "C" fn music_script(
    app: i32,
    win: i32,
    tab: i32,
    action: i32,
    expected: u32,
) -> *mut c_char {
    let source = if app == 3 {
        let cmd = match action {
            5 => r#"if player state is stopped then return ""
set statusText to "paused"
if player state is playing then set statusText to "playing"
try
set trackTitle to (name of current track as text)
set performer to artist of current track
if performer is not missing value and performer is not "" then set trackTitle to trackTitle & " · " & performer
return "0" & (character id 9) & "0" & (character id 9) & statusText & (character id 9) & trackTitle
on error
return ""
end try"#,
            -1 => "return name of current track",
            0 => "activate",
            2 => "next track",
            3 => "previous track",
            6 => "play",
            7 => "pause",
            _ => "return player state as text",
        };
        format!("if application id \"com.apple.Music\" is not running then return \"\"\ntell application id \"com.apple.Music\"\n{cmd}\nend tell")
    } else if app == 2 {
        let cmd = match action {
            5 => {
                r#"return "0" & (character id 9) & "0" & (character id 9) & (player state as text) & (character id 9) & name of current track & " · " & artist of current track"#
            }
            -1 => "return name of current track & \" · \" & artist of current track",
            0 => "activate",
            6 => "play",
            7 => "pause",
            2 => "next track",
            3 => "previous track",
            _ => "return false",
        };
        format!("tell application \"Spotify\" to {cmd}")
    } else {
        browser_script(app == 1, win, tab, action, expected)
    };
    CString::new(source).unwrap().into_raw()
}
#[no_mangle]
pub unsafe extern "C" fn release_script(s: *mut c_char) {
    drop(CString::from_raw(s));
}

// Called on a worker queue. Reading state (5) never sends transport commands.
#[no_mangle]
pub unsafe extern "C" fn player_command(
    app: i32,
    win: i32,
    tab: i32,
    action: i32,
    identity: u32,
) -> *mut c_char {
    if !(0..=3).contains(&app) || !(2..=7).contains(&action) {
        return std::ptr::null_mut();
    }
    let source = CString::from_raw(music_script(app, win, tab, action, identity));
    let body = format!(
        "with timeout of 2 seconds\n{}\nend timeout",
        source.to_string_lossy()
    );
    std::process::Command::new("/usr/bin/osascript")
        .args(["-e", &body])
        .output()
        .ok()
        .filter(|r| r.status.success())
        .and_then(|r| CString::new(r.stdout).ok())
        .map_or(std::ptr::null_mut(), CString::into_raw)
}
#[test]
fn dispatch() {
    let read = browser_script(false, 0, 0, 5, 0);
    assert!(read.contains("})(5, 0)"));
    assert!(browser_script(true, 2, 4, 7, 123).contains("})(7, 123)"));
}

#[test]
fn apple_music_commands() {
    for (action, expected) in [(5, "player state"), (6, "play"), (7, "pause"), (2, "next track"), (3, "previous track")] {
        let text = unsafe { CString::from_raw(music_script(3, 0, 0, action, 0)) };
        let script = text.to_str().unwrap();
        assert!(script.contains("com.apple.Music") && script.contains(expected));
        assert!(!script.contains("activate") && !script.contains("playpause"));
    }
    assert!(browser_script(false, 0, 0, 5, 0).contains("https://play.kkbox.com/"));
}
