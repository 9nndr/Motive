//! Android decoding with MediaCodec: not written yet.
// shortcut: no audio on Android until MediaCodec decoding lands (next step).

use super::Pcm;
use std::path::Path;

pub fn pcm(_file: &Path) -> Option<Pcm> {
    None
}
