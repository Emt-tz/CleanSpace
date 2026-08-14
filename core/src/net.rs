use serde::Serialize;
use std::collections::HashMap;
use std::process::Command;

#[derive(Serialize)]
pub struct NetProc {
    pub name: String,
    pub bytes_in: u64,
    pub bytes_out: u64,
    pub total: u64,
}

/// Per-process network usage over a short interval, using `nettop`.
///
/// We take two samples and diff the cumulative byte counters, so the result is
/// the number of bytes each process moved during the interval (~1s) — i.e. a
/// live rate. Processes are aggregated by name (helpers with different PIDs are
/// summed) and returned largest-first.
pub fn network_usage() -> Vec<NetProc> {
    let output = Command::new("nettop")
        .args([
            "-P", // per-process
            "-x", // raw bytes, no unit suffixes
            "-n", // no DNS name resolution
            "-J", "bytes_in,bytes_out",
            "-l", "2", // two samples
        ])
        .output();

    let out = match output {
        Ok(o) => o,
        Err(_) => return Vec::new(),
    };
    let text = String::from_utf8_lossy(&out.stdout);

    // Split the log stream into samples; each begins with a "time … " header.
    let mut samples: Vec<HashMap<String, (u64, u64)>> = Vec::new();
    let mut current: Option<HashMap<String, (u64, u64)>> = None;

    for line in text.lines() {
        if line.trim_start().starts_with("time") {
            if let Some(m) = current.take() {
                samples.push(m);
            }
            current = Some(HashMap::new());
            continue;
        }
        let map = match current.as_mut() {
            Some(m) => m,
            None => continue,
        };
        let toks: Vec<&str> = line.split_whitespace().collect();
        if toks.len() < 4 {
            continue;
        }
        // Layout: time  <proc.pid (may contain spaces)>  bytes_in  bytes_out
        let bytes_out = toks[toks.len() - 1].parse::<u64>().unwrap_or(0);
        let bytes_in = toks[toks.len() - 2].parse::<u64>().unwrap_or(0);
        let proc_pid = toks[1..toks.len() - 2].join(" ");
        // Strip the trailing ".<pid>" to get a clean, aggregatable app name.
        let name = match proc_pid.rsplit_once('.') {
            Some((n, pid)) if pid.chars().all(|c| c.is_ascii_digit()) && !n.is_empty() => n.to_string(),
            _ => proc_pid,
        };
        let e = map.entry(name).or_insert((0, 0));
        e.0 += bytes_in;
        e.1 += bytes_out;
    }
    if let Some(m) = current.take() {
        samples.push(m);
    }

    // Delta between the last two samples = bytes moved in the interval.
    let mut result: Vec<NetProc> = Vec::new();
    if samples.len() >= 2 {
        let prev = &samples[samples.len() - 2];
        let last = &samples[samples.len() - 1];
        for (name, (lin, lout)) in last {
            let (pin, pout) = prev.get(name).copied().unwrap_or((0, 0));
            let din = lin.saturating_sub(pin);
            let dout = lout.saturating_sub(pout);
            let total = din + dout;
            if total > 0 {
                result.push(NetProc {
                    name: name.clone(),
                    bytes_in: din,
                    bytes_out: dout,
                    total,
                });
            }
        }
    } else if let Some(only) = samples.last() {
        for (name, (i, o)) in only {
            if i + o > 0 {
                result.push(NetProc {
                    name: name.clone(),
                    bytes_in: *i,
                    bytes_out: *o,
                    total: i + o,
                });
            }
        }
    }

    result.sort_by(|a, b| b.total.cmp(&a.total));
    result.truncate(30);
    result
}
