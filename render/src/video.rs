//! Video fill frames, decoded with the `ffmpeg` and `ffprobe` command-line tools.
// shortcut: needs ffmpeg and ffprobe on PATH, so desktop only; the Android app would decode with
// MediaCodec. Swap in a decoder library when video has to work without them.

use am_core::model::SceneElement;
use am_core::model::eval::frame_middle_ms;
use std::path::Path;
use std::process::Command;

/// `SceneElementKt.sceneFrameToMediaTimeMillis(el, frame, fphs, 0)`: the media time of scene
/// frame `frame`, from the frame's middle, held at the trim's end or wrapped when looping. AM's
/// `audioVideoSpeedFactor` is always 1.
pub fn media_ms(e: &SceneElement, frame: i32, fphs: i32) -> i64 {
    let t = frame_middle_ms(frame, fphs) as i64;
    let (start, end) = (e.start_time as i64, e.end_time as i64);
    let base = start.max(0);
    let into = t.min(end - start + base) - base;
    let length = (e.out_time as i64 - e.in_time as i64).max(1);
    (if e.looped { into % length } else { into.min(length) }) + e.in_time as i64
}

/// The presentation time of every video packet in `file`, in µs, sorted.
pub fn frame_times(file: &Path) -> Option<Vec<i64>> {
    let out = Command::new("ffprobe")
        .args(["-v", "error", "-select_streams", "v:0", "-show_entries", "packet=pts_time", "-of", "csv=p=0"])
        .arg(file)
        .output()
        .ok()?;
    let mut times: Vec<i64> = String::from_utf8_lossy(&out.stdout)
        .lines()
        .filter_map(|l| l.trim().trim_end_matches(',').parse::<f64>().ok())
        .map(|s| (s * 1e6).round() as i64)
        .collect();
    times.sort_unstable();
    (!times.is_empty()).then_some(times)
}

/// `RenderEnvironmentImpl.textureForVideoTrack`: the last frame at or before `ms`, or the first.
pub fn pick(times: &[i64], ms: i64) -> i64 {
    let i = times.partition_point(|&t| t <= ms * 1000);
    times[i.saturating_sub(1)]
}

/// The frame presented at `pts` µs, decoded and rotated as the file says. Chroma is interpolated
/// bilinearly, as Android's external texture samples it; ffmpeg's default repeats each chroma
/// sample, which left 3 px wider steps at color edges (exp-019).
pub fn frame(file: &Path, pts: i64) -> Option<image::RgbaImage> {
    // Half a millisecond early: ffmpeg drops frames before the seek point, and `pts_time` is rounded.
    let seek = format!("{:.6}", (pts - 500).max(0) as f64 / 1e6);
    let out = Command::new("ffmpeg")
        .args(["-v", "error", "-ss", &seek, "-i"])
        .arg(file)
        .args(["-vf", "scale=flags=bilinear+full_chroma_int+accurate_rnd,format=rgba"])
        .args(["-frames:v", "1", "-f", "image2pipe", "-c:v", "png", "-"])
        .output()
        .ok()?;
    Some(image::load_from_memory(&out.stdout).ok()?.into_rgba8())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn picks_the_frame_at_or_before() {
        let times = [0, 33_333, 66_667, 100_000];
        assert_eq!(pick(&times, 0), 0);
        assert_eq!(pick(&times, 66), 33_333);
        assert_eq!(pick(&times, 67), 66_667);
        assert_eq!(pick(&times, 5000), 100_000);
    }
}
