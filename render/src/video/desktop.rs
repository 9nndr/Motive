//! Desktop decoding with the `ffmpeg` and `ffprobe` command-line tools.
// shortcut: needs ffmpeg and ffprobe beside the app or on PATH; swap in the OS decoders (Media Foundation, AVFoundation) to drop them.

use super::{Planes, Yuv};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::io::Read;
use std::process::{Child, ChildStdout, Stdio};
use std::sync::Mutex;

/// The presentation time of every video packet in `file`, in µs, sorted.
pub fn frame_times(file: &Path) -> Option<Vec<i64>> {
    let out = crate::ff_command("ffprobe")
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

#[derive(Clone, Copy)]
struct Info {
    width: usize,
    height: usize,
    bt709: bool,
    full_range: bool,
    /// Clockwise degrees to turn the picture for display.
    rotation: i32,
}

fn info(file: &Path) -> Option<Info> {
    static CACHE: Mutex<Option<HashMap<PathBuf, Info>>> = Mutex::new(None);
    let mut cache = CACHE.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(i) = cache.get_or_insert_default().get(file) {
        return Some(*i);
    }
    let out = crate::ff_command("ffprobe")
        .args(["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height,color_space,color_range:stream_side_data=rotation"])
        .args(["-of", "default=nw=1"])
        .arg(file)
        .output()
        .ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    let get = |k: &str| text.lines().find_map(|l| l.strip_prefix(k)?.strip_prefix('='));
    let i = Info {
        width: get("width")?.parse().ok()?,
        height: get("height")?.parse().ok()?,
        // shortcut: untagged video is taken as BT.601; Android may guess BT.709 for HD.
        bt709: get("color_space") == Some("bt709"),
        full_range: get("color_range") == Some("pc"),
        // The display matrix's rotation is counter-clockwise.
        rotation: get("rotation").and_then(|r| r.parse::<i32>().ok()).map_or(0, |r| -r),
    };
    cache.get_or_insert_default().insert(file.to_owned(), i);
    Some(i)
}

/// A media file's display size (turned as it shows; 0×0 for a sound) and length in ms, for the
/// add menu where no player reads them (Windows has no video_player).
pub fn probe(file: &Path) -> Option<(usize, usize, Option<i64>)> {
    let out = crate::ff_command("ffprobe")
        .args(["-v", "error", "-show_entries", "format=duration", "-of", "default=nw=1"])
        .arg(file)
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout);
    let ms = text
        .lines()
        .find_map(|l| l.strip_prefix("duration="))
        .and_then(|s| s.parse::<f64>().ok())
        .map(|s| (s * 1000.0).round() as i64);
    let (w, h) = info(file).map_or((0, 0), |i| {
        if i.rotation.rem_euclid(180) == 90 { (i.height, i.width) } else { (i.width, i.height) }
    });
    Some((w, h, ms))
}

/// One ffmpeg per file that keeps decoding frames in order from its last seek, so playback
/// and export read the next frame from a pipe instead of starting ffmpeg for each one (35 to
/// 50 ms a frame on an M1, which held a video to about 20 fps). A jump back, or one further
/// ahead than [`SKIP_MAX`] frames, starts it again at the frame wanted.
pub struct Decoder {
    file: PathBuf,
    /// Every frame's presentation time in µs, sorted: the order ffmpeg hands frames out in.
    times: Vec<i64>,
    stream: Option<Stream>,
}

/// Frames read and dropped to reach a later one; decoding them beats a new ffmpeg up to
/// about this many.
const SKIP_MAX: usize = 90;

struct Stream {
    child: Child,
    out: ChildStdout,
    /// The index in `times` of the next frame the pipe gives.
    next: usize,
}

impl Stream {
    fn start(file: &Path, times: &[i64], index: usize) -> Option<Stream> {
        // Half a millisecond early: ffmpeg drops frames before the seek point, and `pts_time` is rounded.
        let seek = format!("{:.6}", (times[index] - 500).max(0) as f64 / 1e6);
        let mut child = crate::ff_command("ffmpeg")
            .args(["-v", "error", "-noautorotate", "-ss", &seek, "-i"])
            .arg(file)
            // Every frame once, none repeated or dropped, so the n-th out is times[index + n].
            .args(["-map", "0:v:0", "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-"])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .ok()?;
        let out = child.stdout.take()?;
        Some(Stream { child, out, next: index })
    }
}

impl Drop for Stream {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

impl Decoder {
    pub fn open(file: &Path) -> Option<Decoder> {
        Some(Decoder { file: file.to_owned(), times: frame_times(file)?, stream: None })
    }

    pub fn frame(&mut self, pts: i64) -> Option<Planes> {
        let index = self.times.partition_point(|&t| t < pts);
        if index >= self.times.len() {
            return frame(&self.file, pts);
        }
        let reuse = matches!(&self.stream, Some(s) if s.next <= index && index - s.next <= SKIP_MAX);
        if !reuse {
            self.stream = Stream::start(&self.file, &self.times, index);
        }
        let i = info(&self.file)?;
        let (cw, ch) = (i.width.div_ceil(2), i.height.div_ceil(2));
        let mut raw = vec![0u8; i.width * i.height + 2 * cw * ch];
        let s = self.stream.as_mut()?;
        while s.next <= index {
            if s.out.read_exact(&mut raw).is_err() {
                // The file ended early or ffmpeg failed: one frame the old way.
                self.stream = None;
                return frame(&self.file, pts);
            }
            s.next += 1;
        }
        Some(planes(&raw, i))
    }

    /// `pts` itself: ffmpeg is not asked for sync frames.
    pub fn key_at(&self, pts: i64) -> i64 {
        pts
    }
}

/// The frame presented at `pts` µs, turned as the file says.
fn frame(file: &Path, pts: i64) -> Option<Planes> {
    let i = info(file)?;
    // Half a millisecond early: ffmpeg drops frames before the seek point, and `pts_time` is rounded.
    let seek = format!("{:.6}", (pts - 500).max(0) as f64 / 1e6);
    let out = crate::ff_command("ffmpeg")
        .args(["-v", "error", "-noautorotate", "-ss", &seek, "-i"])
        .arg(file)
        .args(["-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-"])
        .output()
        .ok()?;
    let (cw, ch) = (i.width.div_ceil(2), i.height.div_ceil(2));
    let raw = out.stdout;
    if raw.len() < i.width * i.height + 2 * cw * ch {
        return None;
    }
    Some(planes(&raw, i))
}

/// A 4:2:0 frame of `i`'s size from ffmpeg's yuv420p bytes, turned as the file says.
fn planes(raw: &[u8], i: Info) -> Planes {
    let (w, h) = (i.width, i.height);
    let (cw, ch) = (w.div_ceil(2), h.div_ceil(2));
    let (y, rest) = raw.split_at(w * h);
    let (u, v) = rest.split_at(cw * ch);
    let v = &v[..cw * ch];
    let p = Yuv { width: w, height: h, y, y_stride: w, u, v, chroma_stride: cw, chroma_step: 1, bt709: i.bt709, full_range: i.full_range };
    p.planes(i.rotation)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn streams_frames_in_order_and_seeks_back() {
        if !crate::ff_tool("ffmpeg").is_file() {
            return;
        }
        let dir = std::env::temp_dir().join(format!("am-video-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let file = dir.join("ramp.mp4");
        // Frame n is grey n * 8; lossless H.264 with B-frames, so decode and display order differ.
        let made = crate::ff_command("ffmpeg")
            .args(["-v", "error", "-y", "-f", "lavfi", "-i", "color=c=black:s=64x32:r=30:d=1,format=yuv420p,geq=lum='N*8':cb=128:cr=128"])
            .args(["-c:v", "libx264", "-qp", "0", "-bf", "2", "-g", "12"])
            .arg(&file)
            .status()
            .unwrap();
        assert!(made.success());
        let mut d = Decoder::open(&file).unwrap();
        let times = d.times.clone();
        assert_eq!(times.len(), 30);
        let grey = |d: &mut Decoder, n: usize| d.frame(times[n]).unwrap().y[0] as i32;
        // In order, then a skip ahead on the same ffmpeg, then back, which starts a new one.
        for n in [0, 1, 2, 3, 10, 29, 5, 6] {
            assert!((grey(&mut d, n) - n as i32 * 8).abs() <= 1, "frame {n}");
        }
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn probes_size_and_length() {
        if !crate::ff_tool("ffmpeg").is_file() {
            return;
        }
        let dir = std::env::temp_dir().join(format!("am-probe-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let (video, sound) = (dir.join("v.mp4"), dir.join("s.m4a"));
        for (args, out) in [
            (&["-f", "lavfi", "-i", "color=s=64x32:d=2", "-c:v", "libx264"][..], &video),
            (&["-f", "lavfi", "-i", "sine=d=1.5", "-c:a", "aac"][..], &sound),
        ] {
            let made = crate::ff_command("ffmpeg").args(["-v", "error", "-y"]).args(args).arg(out).status().unwrap();
            assert!(made.success());
        }
        let (w, h, ms) = probe(&video).unwrap();
        assert_eq!((w, h), (64, 32));
        assert!((ms.unwrap() - 2000).abs() < 100, "{ms:?}");
        let (w, h, ms) = probe(&sound).unwrap();
        assert_eq!((w, h), (0, 0));
        assert!((ms.unwrap() - 1500).abs() < 100, "{ms:?}");
        assert!(probe(&dir.join("missing.mp4")).is_none());
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
