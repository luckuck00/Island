use serde_json::json;
use std::{
    collections::HashMap,
    ffi::{c_char, CString},
    mem::{size_of, zeroed},
    sync::Mutex,
    time::Instant,
};
type Key = (u32, u64, u64);
type Links = HashMap<u16, [u64; 2]>;
struct Sample {
    at: Instant,
    procs: HashMap<Key, u64>,
    links: Links,
}
static LAST: Mutex<Option<Sample>> = Mutex::new(None);

fn interfaces() -> Links {
    let mut out = Links::new();
    let mut mib = [libc::CTL_NET, libc::PF_ROUTE, 0, 0, libc::NET_RT_IFLIST2, 0];
    let mut len = 0;
    unsafe {
        if libc::sysctl(
            mib.as_mut_ptr(),
            6,
            std::ptr::null_mut(),
            &mut len,
            std::ptr::null_mut(),
            0,
        ) != 0
            || len == 0
        {
            return out;
        }
        let mut data = vec![0u8; len];
        if libc::sysctl(
            mib.as_mut_ptr(),
            6,
            data.as_mut_ptr().cast(),
            &mut len,
            std::ptr::null_mut(),
            0,
        ) != 0
        {
            return out;
        }
        let mut buf = &data[..len];
        while buf.len() >= 4 {
            let n = u16::from_ne_bytes([buf[0], buf[1]]) as usize;
            if n < 4 || n > buf.len() {
                break;
            }
            if buf[3] as i32 == libc::RTM_IFINFO2 && n >= size_of::<libc::if_msghdr2>() {
                let m = buf.as_ptr().cast::<libc::if_msghdr2>().read_unaligned();
                let mut name = [0; libc::IF_NAMESIZE];
                if m.ifm_flags & libc::IFF_UP != 0
                    && !libc::if_indextoname(m.ifm_index.into(), name.as_mut_ptr()).is_null()
                    && name[0] == 101
                    && name[1] == 110
                    && (name[2] as u8).is_ascii_digit()
                {
                    out.insert(m.ifm_index, [m.ifm_data.ifi_ibytes, m.ifm_data.ifi_obytes]);
                }
            }
            buf = &buf[n..];
        }
    }
    out
}
fn rates(old: &Links, new: &Links, seconds: f64) -> Option<[f64; 2]> {
    let mut total = [0., 0.];
    let mut found = false;
    for (id, now) in new {
        if let Some(before) = old.get(id) {
            for k in 0..2 {
                total[k] += now[k].saturating_sub(before[k]) as f64 / seconds;
            }
            found = true;
        }
    }
    found.then_some(total)
}
fn task(pid: i32) -> Option<libc::proc_taskallinfo> {
    unsafe {
        let mut info: libc::proc_taskallinfo = zeroed();
        let size = size_of::<libc::proc_taskallinfo>() as i32;
        (libc::proc_pidinfo(
            pid,
            libc::PROC_PIDTASKALLINFO,
            0,
            (&raw mut info).cast(),
            size,
        ) == size)
            .then_some(info)
    }
}
fn cpu_time(t: &libc::proc_taskallinfo) -> u64 {
    t.ptinfo.pti_total_user + t.ptinfo.pti_total_system
}
#[allow(deprecated)] // libc still exposes the system Mach ABI on our macOS target.
fn ns_per_tick() -> f64 {
    let mut timebase = libc::mach_timebase_info { numer: 0, denom: 0 };
    unsafe {
        libc::mach_timebase_info(&mut timebase);
    }
    f64::from(timebase.numer) / f64::from(timebase.denom)
}
fn details(reset: bool) -> String {
    let mut state = LAST.lock().unwrap_or_else(|e| e.into_inner());
    if reset {
        *state = None;
    }
    let mut current = Sample {
        at: Instant::now(),
        procs: HashMap::new(),
        links: interfaces(),
    };
    let prev = state.as_ref().and_then(|old| {
        let dt = current.at.duration_since(old.at).as_secs_f64();
        (dt > 0.05 && dt < 6.).then_some((old, dt))
    });
    let net = prev.and_then(|(old, dt)| rates(&old.links, &current.links, dt));
    let scale = ns_per_tick();
    let mut rows = Vec::new();
    let count = unsafe { libc::proc_listallpids(std::ptr::null_mut(), 0) }.max(0) as usize;
    let mut ids = vec![0i32; count + 256];
    let n =
        unsafe { libc::proc_listallpids(ids.as_mut_ptr().cast(), (ids.len() * 4) as i32) }.max(0);
    for &pid in ids.iter().take(n as usize).filter(|&&x| x > 0) {
        let Some(t) = task(pid) else { continue };
        let b = &t.pbsd;
        let key = (b.pbi_pid, b.pbi_start_tvsec, b.pbi_start_tvusec);
        let ticks = cpu_time(&t);
        current.procs.insert(key, ticks);
        let cpu = prev.and_then(|(old, dt)| {
            Some(ticks.checked_sub(*old.procs.get(&key)?)? as f64 * scale / 1e7 / dt)
        });
        rows.push((cpu, t.ptinfo.pti_resident_size, pid, b.pbi_name, b.pbi_comm));
    }
    let mut groups = vec![];
    for memory in [false, true] {
        rows.sort_unstable_by(|a, b| {
            if memory {
                b.1.cmp(&a.1)
            } else {
                b.0.partial_cmp(&a.0).unwrap().then(a.2.cmp(&b.2))
            }
        });
        groups.push(
            rows.iter()
                .filter(|r| memory || r.0.is_some())
                .take(3)
                .map(|(cpu, rss, pid, long, short)| {
                    let name: &[c_char] = if long[0] != 0 { long } else { short };
                    let bytes: Vec<u8> = name
                        .iter()
                        .take_while(|&&c| c != 0)
                        .map(|&c| c as u8)
                        .collect();
                    json!({"name":String::from_utf8_lossy(&bytes),"cpu":cpu,"rss":rss,"pid":pid})
                })
                .collect::<Vec<_>>(),
        );
    }
    *state = Some(current);
    json!({"net":net,"groups":groups,"first":reset}).to_string()
}
#[no_mangle]
pub extern "C" fn monitor_details(reset: bool) -> *mut c_char {
    CString::new(details(reset)).unwrap().into_raw()
}
#[test]
fn link_changes() {
    let a = Links::from([(1, [100, 200]), (2, [8, 12])]);
    let b = Links::from([(1, [300, 100]), (3, [800, 1200])]);
    assert_eq!(rates(&a, &b, 2.), Some([100., 0.]));
    assert_eq!(rates(&a, &Links::new(), 2.), None);
}
#[test]
fn proc_units() {
    let pid = std::process::id() as i32;
    let before = cpu_time(&task(pid).unwrap());
    let start = Instant::now();
    while start.elapsed().as_millis() < 150 {
        std::hint::spin_loop();
    }
    let delta = cpu_time(&task(pid).unwrap()) - before;
    let seconds = delta as f64 * ns_per_tick() / 1e9;
    assert!(seconds > 0.005 && seconds < 1.0);
}
