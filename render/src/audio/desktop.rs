//! Desktop decoding with the `ffmpeg` and `ffprobe` command-line tools.
// shortcut: needs ffmpeg and ffprobe on PATH, as video does; swap in a decoder library to drop them.

use super::Pcm;
use std::path::Path;
use std::sync::Arc;
use std::process::Command;

/// The first audio track at its own rate and channel count, handed to `publish` whole; never
/// without one.
pub fn pcm(file: &Path, publish: &mut dyn FnMut(Arc<Pcm>)) {
    if let Some(p) = decode(file) {
        publish(Arc::new(p));
    }
}

fn decode(file: &Path) -> Option<Pcm> {
    let probe = Command::new("ffprobe")
        .args(["-v", "error", "-select_streams", "a:0", "-show_entries", "stream=sample_rate,channels", "-of", "default=nw=1"])
        .arg(file)
        .output()
        .ok()?;
    let text = String::from_utf8_lossy(&probe.stdout);
    let get = |k: &str| text.lines().find_map(|l| l.strip_prefix(k)?.strip_prefix('=')?.parse::<u32>().ok());
    let (rate, channels) = (get("sample_rate")?, get("channels")? as usize);
    let out = Command::new("ffmpeg")
        .args(["-v", "error", "-i"])
        .arg(file)
        .args(["-map", "0:a:0", "-f", "s16le", "-acodec", "pcm_s16le", "-"])
        .output()
        .ok()?;
    let samples = out.stdout.chunks_exact(2).map(|b| i16::from_le_bytes([b[0], b[1]])).collect();
    Some(Pcm::whole(rate, channels, samples))
}

/// No sound output on desktop yet.
// shortcut: desktop preview stays silent; add an output (cpal or similar) when desktop playback matters.
pub fn output(_mixer: &super::Mixer, _from: i64, _shared: &super::Shared) -> bool {
    false
}

pub fn now_ns() -> i64 {
    0
}
