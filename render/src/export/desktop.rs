//! Desktop video export through the `ffmpeg` command-line tool (as desktop decoding is): NV12
//! frames piped to an encoder, VideoToolbox's on a Mac, the sound kept as raw PCM beside it and
//! muxed in as AAC at the end.
// shortcut: needs ffmpeg on PATH or in Homebrew's folders; swap in an encoder library to drop it.

use super::{RATE, Settings};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, Stdio};

pub struct Encoder {
    ffmpeg: Child,
    frames: Option<ChildStdin>,
    /// The video alone, then muxed with `pcm` into `out`.
    video: PathBuf,
    pcm: (PathBuf, std::io::BufWriter<std::fs::File>),
    out: PathBuf,
    audio_bitrate: i32,
}

/// An NVIDIA GPU encodes here: ffmpeg's NVENC encoder takes one small frame. Asked once.
fn nvenc() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| {
        crate::ff_command("ffmpeg")
            .args(["-v", "error", "-f", "lavfi", "-i", "color=s=256x256", "-frames:v", "1", "-c:v", "h264_nvenc", "-f", "null", "-"])
            .output()
            .is_ok_and(|o| o.status.success())
    })
}

impl Encoder {
    pub fn new(path: &Path, s: &Settings) -> Result<Encoder, String> {
        let video = path.with_extension("video.mp4");
        let pcm_path = path.with_extension("pcm");
        let pcm = std::fs::File::create(&pcm_path).map_err(|e| e.to_string())?;
        let codec = match (s.hevc, cfg!(target_os = "macos"), !cfg!(target_os = "macos") && nvenc()) {
            (true, true, _) => "hevc_videotoolbox",
            (false, true, _) => "h264_videotoolbox",
            (true, false, true) => "hevc_nvenc",
            (false, false, true) => "h264_nvenc",
            (true, false, false) => "libx265",
            (false, false, false) => "libx264",
        };
        let mut cmd = crate::ff_command("ffmpeg");
        cmd.args(["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "nv12"])
            .args(["-s", &format!("{}x{}", s.width, s.height)])
            .args(["-framerate", &format!("{}/100", s.fphs)])
            .args(["-i", "-", "-c:v", codec, "-b:v", &s.video_bitrate.to_string()])
            // A key frame every 2 s; BT.709 limited range, as the frames are.
            .args(["-g", &(s.fphs / 50).max(1).to_string()])
            .args(["-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-color_range", "tv"]);
        if s.hevc {
            // QuickTime and iOS only play HEVC tagged hvc1.
            cmd.args(["-tag:v", "hvc1"]);
        }
        let mut ffmpeg = cmd
            .arg(&video)
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .spawn()
            .map_err(|e| format!("video export needs ffmpeg: {e}"))?;
        Ok(Encoder {
            frames: ffmpeg.stdin.take(),
            ffmpeg,
            video,
            pcm: (pcm_path, std::io::BufWriter::new(pcm)),
            out: path.to_path_buf(),
            audio_bitrate: s.audio_bitrate,
        })
    }

    /// Frames come as NV12.
    pub fn interleaved(&self) -> bool {
        true
    }

    // shortcut: frames are taken in order at the export rate; the pts is not passed on.
    pub fn video(&mut self, yuv: &[u8], _pts_us: i64) -> Result<(), String> {
        let Some(pipe) = self.frames.as_mut() else { return Err("ffmpeg stopped".into()) };
        pipe.write_all(yuv).map_err(|e| format!("ffmpeg stopped: {e}"))
    }

    pub fn audio(&mut self, samples: &[i16], _pts_us: i64) -> Result<(), String> {
        self.pcm.1.write_all(bytemuck::cast_slice(samples)).map_err(|e| e.to_string())
    }

    pub fn finish(mut self) -> Result<(), String> {
        drop(self.frames.take());
        let done = self.ffmpeg.wait_with_output().map_err(|e| e.to_string())?;
        let (pcm_path, mut pcm) = self.pcm;
        let flushed = pcm.flush();
        drop(pcm);
        let result = (|| {
            if !done.status.success() {
                return Err(format!("ffmpeg could not encode: {}", String::from_utf8_lossy(&done.stderr).trim()));
            }
            flushed.map_err(|e| e.to_string())?;
            let has_sound = std::fs::metadata(&pcm_path).map(|m| m.len() > 0).unwrap_or(false);
            let mut cmd = crate::ff_command("ffmpeg");
            cmd.args(["-v", "error", "-y"]).arg("-i").arg(&self.video);
            if has_sound {
                cmd.args(["-f", "s16le", "-ar", &RATE.to_string(), "-ac", "2"]).arg("-i").arg(&pcm_path);
                cmd.args(["-c:a", "aac", "-b:a", &self.audio_bitrate.to_string()]);
            }
            let out = cmd.args(["-c:v", "copy", "-movflags", "+faststart"]).arg(&self.out).output().map_err(|e| e.to_string())?;
            if !out.status.success() {
                return Err(format!("ffmpeg could not mux: {}", String::from_utf8_lossy(&out.stderr).trim()));
            }
            Ok(())
        })();
        let _ = std::fs::remove_file(&self.video);
        let _ = std::fs::remove_file(&pcm_path);
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn writes_an_mp4_with_video_and_sound() {
        if !crate::ff_tool("ffmpeg").is_file() {
            return;
        }
        let dir = std::env::temp_dir().join(format!("am-export-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("t.mp4");
        let s = Settings { width: 64, height: 32, fphs: 1000, video_bitrate: 500_000, audio_bitrate: 64_000, hevc: false };
        let mut e = Encoder::new(&path, &s).unwrap();
        let frame = vec![128u8; 64 * 32 * 3 / 2];
        for i in 0..10 {
            e.video(&frame, i * 100_000).unwrap();
        }
        e.audio(&vec![0i16; RATE as usize * 2], 0).unwrap();
        e.finish().unwrap();
        let probe = crate::ff_command("ffprobe")
            .args(["-v", "error", "-show_entries", "stream=codec_type,width,height", "-of", "csv=p=0"])
            .arg(&path)
            .output()
            .unwrap();
        let text = String::from_utf8_lossy(&probe.stdout);
        assert!(text.contains("video,64,32"), "{text}");
        assert!(text.contains("audio"), "{text}");
        // Only the result is left.
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 1);
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
