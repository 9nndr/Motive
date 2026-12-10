//! The scene's sound, mixed as AM's Fellini engine mixes it for preview and export (exp-032):
//! 48 kHz stereo 16-bit. Each clip is decoded at its own rate, scaled by its gain in 50 ms
//! steps, resampled linearly, spread to two channels, and added with 16-bit clipping.

use am_core::model::eval::Env;
use am_core::model::{ElementKind, Scene, SceneElement};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

#[cfg(target_os = "android")]
#[path = "audio/android.rs"]
mod decode;
#[cfg(not(target_os = "android"))]
#[path = "audio/desktop.rs"]
mod decode;

/// AM's output rate (`RG/Tuh.java:22`); two channels.
pub const RATE: u32 = 48_000;

/// Decoded sound: interleaved 16-bit samples at the file's own rate and channel count.
pub struct Pcm {
    pub rate: u32,
    pub channels: usize,
    pub samples: Vec<i16>,
}

impl Pcm {
    fn frames(&self) -> usize {
        self.samples.len() / self.channels.max(1)
    }
}

/// The file's first audio track, decoded once per path.
fn pcm(file: &Path) -> Option<Arc<Pcm>> {
    static CACHE: Mutex<Option<HashMap<PathBuf, Option<Arc<Pcm>>>>> = Mutex::new(None);
    if let Some(p) = CACHE.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_default().get(file) {
        return p.clone();
    }
    let p = decode::pcm(file).filter(|p| p.channels > 0 && p.rate > 0).map(Arc::new);
    CACHE.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_default().insert(file.to_owned(), p.clone());
    p
}

/// One element's sound on the timeline, as `kDk.h.j` places it.
struct Clip {
    pcm: Arc<Pcm>,
    element: SceneElement,
    /// Timeline ms where the sound starts and stops, and the source ms it starts from.
    start_ms: i64,
    end_ms: i64,
    in_ms: i64,
    /// Gain at each 50 ms step from `start_ms`, filled as the clip plays.
    gains: Mutex<HashMap<i64, f32>>,
}

/// AM steps the gain every 50 ms (`L9/Db.java:15`) and ramps it linearly between steps.
const GAIN_STEP_MS: i64 = 50;

impl Clip {
    /// `kDk/V4u`: the element's own gain at a whole timeline ms.
    fn gain_at(&self, step: i64) -> f32 {
        let mut gains = self.gains.lock().unwrap_or_else(|e| e.into_inner());
        *gains.entry(step).or_insert_with(|| {
            let ms = self.start_ms + step * GAIN_STEP_MS;
            self.element.gain.at(&Env::for_element(&self.element, ms, 3000))
        })
    }

    /// Source sample `j` frames after the in point, channel `c`, with the gain applied as
    /// `Kl2/Db.java` does: a linear ramp across the step, truncated to 16 bits.
    fn gained(&self, j: usize, c: usize) -> i16 {
        let p = &self.pcm;
        let first = (self.in_ms as f64 / 1000.0 * p.rate as f64).round() as usize;
        let Some(&s) = p.samples.get((first + j) * p.channels + c) else { return 0 };
        let step_frames = (GAIN_STEP_MS as f64 / 1000.0 * p.rate as f64).round() as usize;
        let (step, i) = (j / step_frames, j % step_frames);
        let (g0, g1) = (self.gain_at(step as i64), self.gain_at(step as i64 + 1));
        if g0 == 1.0 && g1 == 1.0 {
            return s;
        }
        let t = i as f32 / step_frames as f32;
        let g = (1.0 - t) * g0 + t * g1;
        (s as f32 * g).clamp(-32768.0, 32767.0) as i16
    }

    /// Output frame `k` after the clip's start, channel `c` of the source, resampled linearly
    /// (`sf/S.java`, libsamplerate's SRC_LINEAR) as s/32767 floats and truncated back. SRC_LINEAR
    /// starts from a copy of the first sample, so everything lags one source sample; a source
    /// already at 48 kHz is not resampled (exp-032 measured both).
    fn resampled(&self, k: usize, c: usize) -> i16 {
        if self.pcm.rate == RATE {
            return self.gained(k, c);
        }
        let pos = (k as f64 * self.pcm.rate as f64 / RATE as f64 - 1.0).max(0.0);
        let (j, frac) = (pos as usize, (pos.fract()) as f32);
        let a = self.gained(j, c) as f32 / 32767.0;
        let b = if frac > 0.0 { self.gained(j + 1, c) as f32 / 32767.0 } else { a };
        ((a + frac * (b - a)) * 32767.0).clamp(-32768.0, 32767.0) as i16
    }

    /// Frame `k` as stereo: `mCs/Db.java` copies mono to both sides and averages more than two.
    fn stereo(&self, k: usize) -> [i16; 2] {
        match self.pcm.channels {
            1 => [self.resampled(k, 0); 2],
            2 => [self.resampled(k, 0), self.resampled(k, 1)],
            n => {
                let sum: i32 = (0..n).map(|c| self.resampled(k, c) as i32).sum();
                [(sum / n as i32) as i16; 2]
            }
        }
    }
}

/// The sound of a scene, ready to render any stretch of it. It owns what it needs, so a
/// playback thread can keep it while the scene is edited; rebuild it after an edit.
pub struct Mixer {
    clips: Vec<Clip>,
}

impl Mixer {
    /// `file` finds the file of a media URI, as the renderer does.
    pub fn new(scene: &Scene, file: impl Fn(&str) -> Option<PathBuf>) -> Mixer {
        // shortcut: only top-level elements sound; nested scenes need their timing mapped
        // through the parent (`withAbsoluteTimingAndSpeedInScene`), add that with a fixture.
        let clips = scene.elements.iter().filter_map(|e| clip(e, &file)).collect();
        Mixer { clips }
    }

    /// `frames` stereo frames from frame `from` of the timeline (at 48 kHz), interleaved.
    pub fn render(&self, from: i64, frames: usize) -> Vec<i16> {
        let mut out = vec![0i16; frames * 2];
        for clip in &self.clips {
            let s0 = (clip.start_ms as f64 / 1000.0 * RATE as f64).round() as i64;
            let e0 = (clip.end_ms as f64 / 1000.0 * RATE as f64).round() as i64;
            let (lo, hi) = (from.max(s0), (from + frames as i64).min(e0));
            for f in lo..hi {
                let [l, r] = clip.stereo((f - s0) as usize);
                let o = (f - from) as usize * 2;
                // `be5/h.java`: each track is added with 16-bit clipping, in element order.
                out[o] = (out[o] as i32 + l as i32).clamp(-32768, 32767) as i16;
                out[o + 1] = (out[o + 1] as i32 + r as i32).clamp(-32768, 32767) as i16;
            }
        }
        out
    }
}

/// `kDk.h.j`: an audio element's `src`, or a video fill's own sound, hidden or not.
fn clip(e: &SceneElement, file: &impl Fn(&str) -> Option<PathBuf>) -> Option<Clip> {
    let uri = if matches!(e.kind, ElementKind::Audio) { e.src.as_deref() } else { e.fill_video.as_deref() }?;
    // `k2h`: any speed other than 1 drops the element's sound.
    if e.speed_map.keyframes.iter().any(|k| (k.value - 1.0).abs() > 1e-4) {
        return None;
    }
    let pcm = pcm(&file(uri)?)?;
    let duration = (pcm.frames() as f64 * 1000.0 / pcm.rate as f64) as i64;
    let in_ms = (e.in_time as i64).clamp(0, duration);
    let out_ms = (e.out_time as i64).clamp(in_ms, duration);
    let start_ms = e.start_time as i64 - (e.in_time as i64).min(0);
    let end_ms = (e.end_time as i64).min(start_ms + out_ms - in_ms);
    (start_ms < e.end_time as i64).then(|| Clip { pcm, element: e.clone(), start_ms, end_ms, in_ms, gains: Mutex::default() })
}

/// `samples` (48 kHz stereo) as a 16-bit WAV file.
pub fn wav(samples: &[i16]) -> Vec<u8> {
    let data = samples.len() as u32 * 2;
    let mut w = Vec::with_capacity(44 + data as usize);
    w.extend(b"RIFF");
    w.extend((36 + data).to_le_bytes());
    w.extend(b"WAVEfmt ");
    w.extend(16u32.to_le_bytes());
    w.extend(1u16.to_le_bytes());
    w.extend(2u16.to_le_bytes());
    w.extend(RATE.to_le_bytes());
    w.extend((RATE * 4).to_le_bytes());
    w.extend(4u16.to_le_bytes());
    w.extend(16u16.to_le_bytes());
    w.extend(b"data");
    w.extend(data.to_le_bytes());
    for s in samples {
        w.extend(s.to_le_bytes());
    }
    w
}

#[cfg(test)]
mod tests {
    use super::*;

    fn clip(rate: u32, channels: usize, samples: Vec<i16>, start_ms: i64, in_ms: i64, gain: f32) -> Clip {
        let xml = format!(
            r#"<scene width="8" height="8" fps="30" totalTime="10000"><audio id="1" startTime="{start_ms}" endTime="10000" src="am:x.wav" outTime="10000"><gain value="{gain}" /></audio></scene>"#
        );
        let doc = am_core::Document::parse(xml.as_bytes()).unwrap();
        let element = am_core::model::read_project(&doc).unwrap().0.elements.remove(0);
        let pcm = Arc::new(Pcm { rate, channels, samples });
        Clip { pcm, element, start_ms, end_ms: 10_000, in_ms, gains: Mutex::default() }
    }

    #[test]
    fn places_scales_spreads_and_clips() {
        // Mono at 48 kHz from 1 ms in, half gain, starting 10 ms (480 frames) into the timeline.
        let ramp: Vec<i16> = (0..2000).map(|i| i as i16 * 10).collect();
        let quiet = clip(48_000, 1, ramp, 10, 1, 0.5);
        // Stereo at full scale that clips once added.
        let loud = clip(48_000, 2, vec![30_000; 4000], 0, 0, 1.0);
        let out = Mixer { clips: vec![quiet] }.render(470, 20);
        assert_eq!(&out[..4], &[0, 0, 0, 0]);
        // Frame 480 is source frame 48 (1 ms in) at half gain, on both sides.
        assert_eq!(&out[20..22], &[240, 240]);
        let both = Mixer { clips: vec![loud, clip(48_000, 1, vec![30_000; 4000], 0, 0, 1.0)] }.render(0, 2);
        assert_eq!(both, vec![32_767; 4]);
    }

    #[test]
    fn resamples_with_libsamplerates_one_sample_lag() {
        // 24 kHz to 48 kHz: frame k reads source position k/2 - 1, from a copy of the first sample.
        let c = clip(24_000, 1, vec![0, 1000, 2000, 3000], 0, 0, 1.0);
        let got: Vec<i16> = (0..6).map(|k| c.stereo(k)[0]).collect();
        assert_eq!(got, vec![0, 0, 0, 500, 1000, 1500]);
    }
}
