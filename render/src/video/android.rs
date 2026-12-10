//! Android decoding with the NDK's MediaExtractor and MediaCodec, into byte buffers.
// shortcut: each frame decodes again from the previous keyframe, and only planar (I420) and
// semi-planar (NV12) output is read; keep one decoder per file playing forward when playback
// stutters, and read vendor layouts if a device reports one.

use super::{Yuv, to_rgba};
use ndk_sys as n;
use std::ffi::{CStr, c_char};
use std::os::fd::AsRawFd;
use std::path::Path;
use std::ptr::{null, null_mut};

// Key names as text: the AMEDIAFORMAT_KEY_* symbols only exist from API 28 on.
pub(crate) fn int(f: *mut n::AMediaFormat, key: &CStr) -> Option<i32> {
    let mut v = 0;
    unsafe { n::AMediaFormat_getInt32(f, key.as_ptr(), &mut v) }.then_some(v)
}

pub(crate) struct Format(pub(crate) *mut n::AMediaFormat);
impl Drop for Format {
    fn drop(&mut self) {
        unsafe { n::AMediaFormat_delete(self.0) };
    }
}

/// The file's extractor with its first track of one kind selected, and that track's format.
pub(crate) struct Track {
    pub(crate) ex: *mut n::AMediaExtractor,
    pub(crate) format: Format,
    _file: std::fs::File,
}
impl Drop for Track {
    fn drop(&mut self) {
        unsafe { n::AMediaExtractor_delete(self.ex) };
    }
}

/// `kind` is the MIME prefix: `video/` or `audio/`.
pub(crate) fn open(file: &Path, kind: &[u8]) -> Option<Track> {
    let f = std::fs::File::open(file).ok()?;
    let len = f.metadata().ok()?.len() as i64;
    let ex = unsafe { n::AMediaExtractor_new() };
    if ex.is_null() {
        return None;
    }
    let mut t = Track { ex, format: Format(null_mut()), _file: f };
    if unsafe { n::AMediaExtractor_setDataSourceFd(ex, t._file.as_raw_fd(), 0, len) } != n::media_status_t::AMEDIA_OK {
        return None;
    }
    for i in 0..unsafe { n::AMediaExtractor_getTrackCount(ex) } {
        let format = Format(unsafe { n::AMediaExtractor_getTrackFormat(ex, i) });
        let mut mime: *const c_char = null();
        if unsafe { n::AMediaFormat_getString(format.0, c"mime".as_ptr(), &mut mime) }
            && unsafe { CStr::from_ptr(mime) }.to_bytes().starts_with(kind)
        {
            unsafe { n::AMediaExtractor_selectTrack(ex, i) };
            t.format = format;
            return Some(t);
        }
    }
    None
}

/// The presentation time of every video sample in `file`, in µs, sorted.
pub fn frame_times(file: &Path) -> Option<Vec<i64>> {
    let t = open(file, b"video/")?;
    let mut times = Vec::new();
    loop {
        let pts = unsafe { n::AMediaExtractor_getSampleTime(t.ex) };
        if pts < 0 {
            break;
        }
        times.push(pts);
        if !unsafe { n::AMediaExtractor_advance(t.ex) } {
            break;
        }
    }
    times.sort_unstable();
    (!times.is_empty()).then_some(times)
}

pub(crate) struct Codec(pub(crate) *mut n::AMediaCodec);
impl Drop for Codec {
    fn drop(&mut self) {
        unsafe {
            n::AMediaCodec_stop(self.0);
            n::AMediaCodec_delete(self.0);
        }
    }
}

/// The frame presented at `pts` µs, turned as the file says.
pub fn frame(file: &Path, pts: i64) -> Option<image::RgbaImage> {
    let t = open(file, b"video/")?;
    let (width, height) = (int(t.format.0, c"width")? as usize, int(t.format.0, c"height")? as usize);
    let rotation = int(t.format.0, c"rotation-degrees").unwrap_or(0);
    let mut mime: *const c_char = null();
    unsafe { n::AMediaFormat_getString(t.format.0, c"mime".as_ptr(), &mut mime) };
    let codec = Codec(unsafe { n::AMediaCodec_createDecoderByType(mime) });
    if codec.0.is_null()
        || unsafe { n::AMediaCodec_configure(codec.0, t.format.0, null_mut(), null_mut(), 0) } != n::media_status_t::AMEDIA_OK
        || unsafe { n::AMediaCodec_start(codec.0) } != n::media_status_t::AMEDIA_OK
    {
        return None;
    }
    unsafe { n::AMediaExtractor_seekTo(t.ex, pts, n::SeekMode::AMEDIAEXTRACTOR_SEEK_PREVIOUS_SYNC) };
    let eos = n::AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM as u32;
    let mut input_done = false;
    // Bounded so a decoder that never answers cannot hang the render: 10 ms waits, 5 s in all.
    for _ in 0..500 {
        if !input_done {
            let i = unsafe { n::AMediaCodec_dequeueInputBuffer(codec.0, 0) };
            if i >= 0 {
                let mut cap = 0;
                let buf = unsafe { n::AMediaCodec_getInputBuffer(codec.0, i as usize, &mut cap) };
                let size = unsafe { n::AMediaExtractor_readSampleData(t.ex, buf, cap) };
                let time = unsafe { n::AMediaExtractor_getSampleTime(t.ex) };
                input_done = size < 0;
                unsafe { n::AMediaCodec_queueInputBuffer(codec.0, i as usize, 0, size.max(0) as usize, time.max(0) as u64, if input_done { eos } else { 0 }) };
                unsafe { n::AMediaExtractor_advance(t.ex) };
            }
        }
        let mut info = n::AMediaCodecBufferInfo { offset: 0, size: 0, presentationTimeUs: 0, flags: 0 };
        let o = unsafe { n::AMediaCodec_dequeueOutputBuffer(codec.0, &mut info, 10_000) };
        if o < 0 {
            continue;
        }
        let o = o as usize;
        let last = info.flags & eos != 0;
        if info.presentationTimeUs < pts && !last || info.size <= 0 {
            unsafe { n::AMediaCodec_releaseOutputBuffer(codec.0, o, false) };
            if last {
                return None;
            }
            continue;
        }
        let mut cap = 0;
        let buf = unsafe { n::AMediaCodec_getOutputBuffer(codec.0, o, &mut cap) };
        let out = Format(unsafe { n::AMediaCodec_getOutputFormat(codec.0) });
        let image = (!buf.is_null()).then(|| {
            let data = unsafe { std::slice::from_raw_parts(buf.add(info.offset as usize), info.size as usize) };
            picture(data, out.0, width, height).map(|p| to_rgba(&p, rotation))
        });
        unsafe { n::AMediaCodec_releaseOutputBuffer(codec.0, o, false) };
        return image.flatten();
    }
    None
}

/// `data` laid out as the decoder's output format says, if it is I420 or NV12 and big enough.
fn picture<'a>(data: &'a [u8], f: *mut n::AMediaFormat, width: usize, height: usize) -> Option<Yuv<'a>> {
    let stride = int(f, c"stride").map_or(width, |s| s as usize).max(width);
    let slice = int(f, c"slice-height").map_or(height, |s| s as usize).max(height);
    let (y, chroma) = data.split_at_checked(stride * slice)?;
    // MediaCodecInfo.CodecCapabilities: 19 COLOR_FormatYUV420Planar, 21 COLOR_FormatYUV420SemiPlanar.
    let (u, v, chroma_stride, chroma_step) = match int(f, c"color-format")? {
        19 => {
            let cs = stride.div_ceil(2);
            let (u, v) = chroma.split_at_checked(cs * slice.div_ceil(2))?;
            (u, v, cs, 1)
        }
        21 => (chroma, chroma.get(1..)?, stride, 2),
        _ => return None,
    };
    // The dataspace (HAL_DATASPACE_STANDARD_BT709 is 1 << 16, RANGE_FULL 1 << 27) is what the GPU
    // converts with; MediaTek decoders put 71 in color-standard, which is no MediaFormat value.
    // Untagged video is taken as BT.601 limited.
    let (bt709, full_range) = match int(f, c"android._dataspace") {
        Some(ds) if ds >> 16 & 0x3f != 0 => (ds >> 16 & 0x3f == 1, ds >> 27 & 7 == 1),
        _ => (int(f, c"color-standard") == Some(1), int(f, c"color-range") == Some(1)),
    };
    let (cw, ch) = (width.div_ceil(2), height.div_ceil(2));
    if v.len() < (ch - 1) * chroma_stride + (cw - 1) * chroma_step + 1 {
        return None;
    }
    Some(Yuv {
        width,
        height,
        y,
        y_stride: stride,
        u,
        v,
        chroma_stride,
        chroma_step,
        bt709,
        full_range,
    })
}
