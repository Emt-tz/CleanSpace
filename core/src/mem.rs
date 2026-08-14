use serde::Serialize;
use std::mem;

#[derive(Serialize)]
pub struct MemoryInfo {
    pub total: u64,
    pub used: u64,
    pub free: u64,
    /// Used / total as a whole-number percentage.
    pub pressure: u32,
}

/// Read physical memory usage via `hw.memsize` + mach `host_statistics64`.
/// "Used" approximates Activity Monitor's Memory Used: active + wired +
/// compressed pages.
pub fn memory_info() -> Option<MemoryInfo> {
    unsafe {
        // Total physical memory.
        let mut total: u64 = 0;
        let mut len = mem::size_of::<u64>();
        let name = b"hw.memsize\0";
        if libc::sysctlbyname(
            name.as_ptr() as *const libc::c_char,
            &mut total as *mut _ as *mut libc::c_void,
            &mut len,
            std::ptr::null_mut(),
            0,
        ) != 0
        {
            return None;
        }

        let page = libc::sysconf(libc::_SC_PAGESIZE) as u64;

        // VM page statistics.
        let host = libc::mach_host_self();
        let mut stats: libc::vm_statistics64 = mem::zeroed();
        let mut count = (mem::size_of::<libc::vm_statistics64>()
            / mem::size_of::<libc::integer_t>()) as libc::mach_msg_type_number_t;
        const HOST_VM_INFO64: libc::host_flavor_t = 4;
        let kr = libc::host_statistics64(
            host,
            HOST_VM_INFO64,
            &mut stats as *mut _ as *mut libc::integer_t,
            &mut count,
        );
        if kr != 0 {
            return None;
        }

        let active = stats.active_count as u64;
        let wired = stats.wire_count as u64;
        let compressed = stats.compressor_page_count as u64;

        let used = ((active + wired + compressed) * page).min(total);
        let free = total.saturating_sub(used);
        let pressure = if total > 0 {
            ((used as f64 / total as f64) * 100.0).round() as u32
        } else {
            0
        };

        Some(MemoryInfo { total, used, free, pressure })
    }
}
