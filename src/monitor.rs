use std::sync::Mutex;
extern "C" {
    fn mach_host_self() -> u32;
    static mach_task_self_: u32;
    fn mach_port_deallocate(task: u32, name: u32) -> i32;
}
// The host port is acquired and released on every sample. Zero initialization
// keeps the unused tail of newer SDK structures safe on older macOS kernels.
fn sample() -> Option<([u32; 4], [u64; 5])> {
    unsafe {
        let host = mach_host_self();
        let mut cpu: libc::host_cpu_load_info = std::mem::zeroed();
        let mut vm: libc::vm_statistics64 = std::mem::zeroed();
        let mut n = libc::HOST_CPU_LOAD_INFO_COUNT;
        let a = libc::host_statistics(
            host,
            libc::HOST_CPU_LOAD_INFO,
            (&raw mut cpu).cast(),
            &mut n,
        );
        n = libc::HOST_VM_INFO64_COUNT;
        let b = libc::host_statistics64(host, libc::HOST_VM_INFO64, (&raw mut vm).cast(), &mut n);
        mach_port_deallocate(mach_task_self_, host);
        let page = libc::sysconf(libc::_SC_PAGESIZE);
        if a != 0 || b != 0 || page <= 0 {
            return None;
        }
        let t = cpu.cpu_ticks;
        Some((
            [t[0], t[1], t[3], t[2]],
            [
                vm.internal_page_count.into(),
                vm.purgeable_count.into(),
                vm.wire_count.into(),
                vm.compressor_page_count.into(),
                page as u64,
            ],
        ))
    }
}
static LAST: Mutex<Option<[u32; 4]>> = Mutex::new(None);
fn utilization(old: [u32; 4], now: [u32; 4]) -> f64 {
    let delta: [u64; 4] = std::array::from_fn(|i| now[i].wrapping_sub(old[i]) as u64);
    let total = delta.iter().sum::<u64>();
    (total - delta[3]) as f64 / total.max(1) as f64
}
fn used(m: [u64; 5]) -> u64 {
    (m[0].saturating_sub(m[1]) + m[2] + m[3]) * m[4]
}
#[no_mangle]
pub unsafe extern "C" fn measure(bytes: *mut u64) -> f64 {
    let Some((ticks, mem)) = sample() else {
        return -1.;
    };
    *bytes = used(mem);
    LAST.lock()
        .unwrap()
        .replace(ticks)
        .map_or(-1., |old| utilization(old, ticks))
}
#[test]
fn counters() {
    assert_eq!(utilization([0; 4], [10, 9, 1, 80]), 0.2);
    assert_eq!(utilization([u32::MAX, 0, 0, 0], [0, 0, 0, 1]), 0.5);
    assert_eq!(used([100, 20, 20, 4, 16384]), 104 * 16384);
}
#[test]
fn host_stats() {
    let (_, m) = sample().unwrap();
    assert!(used(m) > 0);
}
