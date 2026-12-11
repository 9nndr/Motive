//! A project as an MP4 file, with AM's export settings: H.264 at the bitrate AM picks for its
//! default quality, a key frame every 2 s, BT.709 limited range, and the mix as 48 kHz stereo AAC.

use crate::Renderer;
use crate::audio::{Mixer, RATE};
use crate::shapes::Assets;
use am_core::model::Scene;
use am_core::model::eval::{frame_number, frame_time_ms};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};

#[cfg(target_os = "android")]
#[path = "export/android.rs"]
mod platform;
#[cfg(not(target_os = "android"))]
mod platform {
    // shortcut: video export only runs on Android; add an ffmpeg pipe here for desktop exports.
    pub struct Encoder;
    impl Encoder {
        pub fn new(_: &std::path::Path, _: &super::Settings) -> Result<Encoder, String> {
            Err("video export needs Android for now".into())
        }
        pub fn interleaved(&self) -> bool {
            true
        }
        pub fn video(&mut self, _: &[u8], _: i64) -> Result<(), String> {
            Ok(())
        }
        pub fn audio(&mut self, _: &[i16], _: i64) -> Result<(), String> {
            Ok(())
        }
        pub fn finish(self) -> Result<(), String> {
            Ok(())
        }
    }
}

/// How far an export got, for another thread to show, and a way to stop it.
#[derive(Default)]
pub struct Progress {
    pub done: AtomicU32,
    pub total: AtomicU32,
    pub cancel: AtomicBool,
    /// The last frame written, small (see [`preview`]), refreshed every [`PREVIEW_EVERY`].
    pub frame: std::sync::Mutex<Option<Preview>>,
}

/// A straight RGBA picture, `width` x `height`.
pub struct Preview {
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}

/// The longer side of [`Progress::frame`].
pub const PREVIEW_MAX: u32 = 256;
const PREVIEW_EVERY: std::time::Duration = std::time::Duration::from_millis(200);

/// A BT.709 limited-range YUV 4:2:0 frame (the export's, see [`yuv420`]) shrunk by sampling to
/// at most [`PREVIEW_MAX`] on its longer side, as straight RGBA.
pub fn preview(yuv: &[u8], w: u32, h: u32, interleaved: bool) -> Preview {
    let step = w.max(h).div_ceil(PREVIEW_MAX).max(1);
    let (pw, ph) = (w / step, h / step);
    let (w, h, cw) = (w as usize, h as usize, w.div_ceil(2) as usize);
    let chroma = &yuv[w * h..];
    let plane = cw * h.div_ceil(2);
    let mut rgba = Vec::with_capacity((pw * ph * 4) as usize);
    for py in 0..ph as usize {
        for px in 0..pw as usize {
            let (x, y) = (px * step as usize, py * step as usize);
            let c = (y / 2) * cw + x / 2;
            let (u, v) = if interleaved { (chroma[2 * c], chroma[2 * c + 1]) } else { (chroma[c], chroma[plane + c]) };
            let l = (yuv[y * w + x] as f32 - 16.0) * 255.0 / 219.0;
            let (cb, cr) = ((u as f32 - 128.0) * 255.0 / 224.0, (v as f32 - 128.0) * 255.0 / 224.0);
            let px = [l + 1.5748 * cr, l - 0.1873 * cb - 0.4681 * cr, l + 1.8556 * cb];
            rgba.extend(px.map(|c| c.round().clamp(0.0, 255.0) as u8));
            rgba.push(255);
        }
    }
    Preview { width: pw, height: ph, rgba }
}

pub struct Settings {
    pub width: u32,
    pub height: u32,
    pub fphs: i32,
    pub video_bitrate: i32,
    pub audio_bitrate: i32,
}

/// `QR.Tuh.wgr` at AM's default export quality (50): the Mbps of the first row whose 16:9 frame,
/// less 5%, `pixels` reaches, scaled by frame rate, in units of 2^20 bit/s.
pub fn video_bitrate(pixels: i64, fps: i32) -> i32 {
    const ROWS: [(i64, f64); 10] =
        [(2160, 40.0), (1440, 16.0), (1080, 8.0), (720, 5.0), (540, 3.5), (480, 2.5), (360, 1.0), (270, 0.75), (180, 0.5), (0, 0.5)];
    let mbps = ROWS.iter().find(|&&(r, _)| pixels >= r * (r * 16 / 9) * 95 / 100).map_or(0.5, |r| r.1);
    let per_fps = if fps >= 40 {
        1.5
    } else if fps < 10 {
        0.5
    } else if fps <= 15 {
        0.75
    } else {
        1.0
    };
    (mbps * per_fps * 1_048_576.0).round() as i32
}

/// `exportParamsVideo$default`: AM's AAC bitrate for the frame size.
pub fn audio_bitrate(pixels: i64) -> i32 {
    match pixels {
        p if p >= 840_000 => 196_608,
        p if p >= 144_000 => 131_072,
        _ => 24_576,
    }
}

/// The export size for AM's resolution setting `short` (1080 for "1080p"): the shorter side at
/// `short`, the other scaled to the scene's shape, both even as encoders need.
pub fn size(scene: &Scene, short: u32) -> (u32, u32) {
    let (w, h) = (scene.width.max(1) as f64, scene.height.max(1) as f64);
    let k = short as f64 / w.min(h);
    let even = |v: f64| ((v / 2.0).round() as u32 * 2).max(2);
    (even(w * k), even(h * k))
}

/// The MP4's size in bytes at `short`: its video and audio bitrates over the scene's duration.
pub fn estimate(scene: &Scene, short: u32) -> u64 {
    let (width, height) = size(scene, short);
    let pixels = width as i64 * height as i64;
    let bits = video_bitrate(pixels, scene.fphs.max(1) / 100) as u64 + audio_bitrate(pixels) as u64;
    let ms = scene.elements.iter().map(|e| e.end_time).max().unwrap_or(0).max(0) as u64;
    bits * ms / 8000
}

/// Writes `scene` to `path` as MP4. `files` maps the scene's media URIs to files, for its sound.
pub fn export(renderer: &Renderer, scene: &Scene, assets: &Assets, files: &HashMap<String, PathBuf>, path: &Path, short: u32, progress: &Progress) -> Result<(), String> {
    let (width, height) = size(scene, short);
    let fphs = scene.fphs.max(1);
    let pixels = width as i64 * height as i64;
    let settings = Settings { width, height, fphs, video_bitrate: video_bitrate(pixels, fphs / 100), audio_bitrate: audio_bitrate(pixels) };
    // `exportParamsVideo$default`: frames 0 to frameNumberFromTime(totalTime) - 1.
    let total_ms = scene.elements.iter().map(|e| e.end_time).max().unwrap_or(0).max(0);
    let frames = frame_number(total_ms, fphs).max(1) as i64;
    progress.total.store(frames as u32, Ordering::Relaxed);
    progress.done.store(0, Ordering::Relaxed);
    *progress.frame.lock().unwrap_or_else(|e| e.into_inner()) = None;
    let mut shown: Option<std::time::Instant> = None;
    let mixer = Mixer::new(scene, |u| files.get(u).cloned());
    let mut enc = platform::Encoder::new(path, &settings)?;
    let interleaved = enc.interleaved();
    // The encoders run on a thread of their own, so the GPU draws the next frames while they
    // work. A few frames may wait between the two: 3 MB each at 1080p.
    let (jobs, queue) = std::sync::mpsc::sync_channel::<Job>(4);
    let encoder = std::thread::spawn(move || {
        for job in queue {
            match job {
                Job::Video(yuv, pts) => enc.video(&yuv, pts)?,
                Job::Audio(samples, pts) => enc.audio(&samples, pts)?,
            }
        }
        enc.finish()
    });
    // Premultiplied, so whatever is see-through shows black in the opaque export.
    let begin = |i| renderer.render_yuv_begin(scene, assets, frame_time_ms(i, fphs), width, height, interleaved);
    let rendered = (|| {
        let mut sound_at = 0i64;
        let (mut pending, mut next) = (Some(begin(0)?), None);
        for i in 0..frames {
            if progress.cancel.load(Ordering::Relaxed) {
                return Err("cancelled".to_string());
            }
            let ms = frame_time_ms(i, fphs);
            // The next frame goes to the GPU before this one comes back, so the GPU stays busy
            // while this one is copied out and handed on.
            if i + 1 < frames {
                next = Some(begin(i + 1)?);
            }
            let yuv = renderer.read_yuv(pending.take().ok_or("no frame")?)?;
            if shown.is_none_or(|t| t.elapsed() >= PREVIEW_EVERY) {
                shown = Some(std::time::Instant::now());
                *progress.frame.lock().unwrap_or_else(|e| e.into_inner()) = Some(preview(&yuv, width, height, interleaved));
            }
            pending = next.take();
            // The sound up to this frame's end, so the file interleaves the two.
            let until = frame_time_ms(i + 1, fphs) * RATE as i64 / 1000;
            let sound = mixer.render(sound_at, (until - sound_at) as usize);
            // A failed send means the encoder thread stopped: its error is reported below.
            if jobs.send(Job::Video(yuv, ms * 1000)).is_err() || jobs.send(Job::Audio(sound, sound_at * 1_000_000 / RATE as i64)).is_err() {
                return Ok(());
            }
            sound_at = until;
            progress.done.store(i as u32 + 1, Ordering::Relaxed);
        }
        Ok(())
    })();
    drop(jobs);
    let encoded = encoder.join().map_err(|_| "the encoder failed".to_string())?;
    rendered.and(encoded)
}

/// Work for the encoder thread, in file order: a YUV frame or a stretch of sound, with its
/// time in µs.
enum Job {
    Video(Vec<u8>, i64),
    Audio(Vec<i16>, i64),
}

/// The reference for `Renderer::render_yuv`'s conversion: straight RGBA (black where see-through,
/// as premultiplied) to BT.709 limited-range YUV 4:2:0,
/// the colour AM's exports are tagged with: the Y plane, then U and V interleaved (NV12) or as two
/// planes (I420). Each chroma sample averages a 2x2 block.
#[cfg(test)]
pub fn yuv420(rgba: &[u8], w: usize, h: usize, interleaved: bool, out: &mut Vec<u8>) {
    out.clear();
    out.reserve(w * h * 3 / 2);
    let px = |x: usize, y: usize| {
        let i = (y * w + x) * 4;
        [rgba[i] as f32, rgba[i + 1] as f32, rgba[i + 2] as f32]
    };
    for y in 0..h {
        for x in 0..w {
            let [r, g, b] = px(x, y);
            out.push((16.0 + (0.2126 * r + 0.7152 * g + 0.0722 * b) * 219.0 / 255.0 + 0.5) as u8);
        }
    }
    let (cw, ch) = (w / 2, h / 2);
    let mut u = Vec::with_capacity(cw * ch);
    let mut v = Vec::with_capacity(cw * ch);
    for y in 0..ch {
        for x in 0..cw {
            let q = [px(2 * x, 2 * y), px(2 * x + 1, 2 * y), px(2 * x, 2 * y + 1), px(2 * x + 1, 2 * y + 1)];
            let [r, g, b] = [0, 1, 2].map(|c| q.iter().map(|p| p[c]).sum::<f32>() / 4.0);
            u.push((128.0 + (-0.1146 * r - 0.3854 * g + 0.5 * b) * 224.0 / 255.0 + 0.5) as u8);
            v.push((128.0 + (0.5 * r - 0.4542 * g - 0.0458 * b) * 224.0 / 255.0 + 0.5) as u8);
        }
    }
    if interleaved {
        out.extend(u.iter().zip(&v).flat_map(|(&a, &b)| [a, b]));
    } else {
        out.extend(u);
        out.extend(v);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn previews_turn_the_yuv_back_into_rgb() {
        // One colour fills each frame, so 4:2:0 loses nothing and the colour comes back.
        for c in [[255u8, 0, 0], [0, 255, 0], [0, 0, 255], [255, 255, 255], [30, 140, 200]] {
            let rgba: Vec<u8> = (0..600 * 300).flat_map(|_| [c[0], c[1], c[2], 255]).collect();
            for interleaved in [true, false] {
                let mut yuv = Vec::new();
                yuv420(&rgba, 600, 300, interleaved, &mut yuv);
                let p = preview(&yuv, 600, 300, interleaved);
                assert_eq!((p.width, p.height), (200, 100));
                let last = &p.rgba[p.rgba.len() - 4..];
                assert!(last[..3].iter().zip(c).all(|(a, b)| a.abs_diff(b) <= 2), "{c:?} {last:?}");
                assert_eq!(last[3], 255);
            }
        }
    }

    #[test]
    fn yuv_is_bt709_limited_range() {
        // A 2x2 frame: white, black, pure red, pure blue.
        let rgba = [255, 255, 255, 255, 0, 0, 0, 255, 255, 0, 0, 255, 0, 0, 255, 255];
        let mut out = Vec::new();
        yuv420(&rgba, 2, 2, true, &mut out);
        assert_eq!(&out[..4], &[235, 16, 63, 32]);
        // Chroma of the average colour (127.5, 63.75, 127.5).
        assert_eq!(out.len(), 6);
        assert_eq!(&out[4..], &[150, 153]);
    }

    #[test]
    fn estimate_is_bitrate_times_duration() {
        let xml = r#"<scene width="1080" height="1080" fps="30"><shape id="1" startTime="0" endTime="2000" s=".rect" /></scene>"#;
        let doc = am_core::Document::parse(xml.as_bytes()).unwrap();
        let scene = am_core::model::read_project(&doc).unwrap().0;
        assert_eq!(estimate(&scene, 1080), (5 * 1_048_576 + 196_608) * 2 / 8);
        assert!(estimate(&scene, 540) < estimate(&scene, 1080));
    }

    #[test]
    fn bitrates_follow_ams_table() {
        // 1080x1080 is under 95% of 1920x1080, so it takes the 720 row: 5 Mbps at 30 fps.
        assert_eq!(video_bitrate(1080 * 1080, 30), 5 * 1_048_576);
        assert_eq!(video_bitrate(1080 * 1920, 60), 12 * 1_048_576);
        assert_eq!(video_bitrate(360 * 640, 12), 786_432);
        assert_eq!(audio_bitrate(1080 * 1080), 196_608);
        assert_eq!(audio_bitrate(320 * 180), 24_576);
    }
}
