//! am-render <project.xml | package.amproj> --assets <apk assets dir> [--media <dir>]
//!     [--media-file URI=PATH]... [--ms N | --frame N] --out <frame.png> [--wav <sound.wav>]
//!
//! `--media` is the folder holding the project's `am:` and `amproj:` media files. A package's
//! media are unpacked there, or into a temporary folder when `--media` is not given.
//! `--media-file` gives the file for any other URI, such as a phone's `content://` ones.
//! `--wav` also writes the whole project's sound, mixed as AM mixes it.

use am_core::Document;
use am_core::model::{eval::frame_time_ms, read_project};
use am_render::{Renderer, shapes::Assets};
use std::path::PathBuf;

fn main() {
    if let Err(e) = run() {
        eprintln!("am-render: {e}");
        std::process::exit(1);
    }
}

fn run() -> Result<(), String> {
    let mut args = std::env::args().skip(1);
    let (mut input, mut assets, mut media, mut out, mut ms, mut frame) = (None, None, None, None, None, None);
    let (mut wav, mut media_files) = (None, std::collections::HashMap::new());
    while let Some(a) = args.next() {
        let mut val = || args.next().ok_or(format!("{a} needs a value"));
        match a.as_str() {
            "--assets" => assets = Some(PathBuf::from(val()?)),
            "--media" => media = Some(PathBuf::from(val()?)),
            "--out" => out = Some(PathBuf::from(val()?)),
            "--ms" => ms = Some(val()?.parse::<i64>().map_err(|e| e.to_string())?),
            "--frame" => frame = Some(val()?.parse::<i64>().map_err(|e| e.to_string())?),
            "--wav" => wav = Some(PathBuf::from(val()?)),
            "--media-file" => {
                let v = val()?;
                let (uri, path) = v.split_once('=').ok_or("--media-file needs URI=PATH")?;
                media_files.insert(uri.to_owned(), PathBuf::from(path));
            }
            _ if input.is_none() && !a.starts_with("--") => input = Some(PathBuf::from(a)),
            _ => return Err(format!("unknown argument {a}")),
        }
    }
    let usage = "usage: am-render <project.xml | package.amproj> --assets <dir> [--media <dir>] [--ms N | --frame N] --out <frame.png>";
    let (input, assets, out) = (input.ok_or(usage)?, assets.ok_or(usage)?, out.ok_or(usage)?);
    let bytes = if input.extension().is_some_and(|e| e.eq_ignore_ascii_case("amproj")) {
        let dir = media.get_or_insert_with(|| std::env::temp_dir().join(format!("am-render-{}", std::process::id())));
        // The first project of the package.
        am_render::package::unpack(&input, dir)?.swap_remove(0).1
    } else {
        std::fs::read(&input).map_err(|e| format!("{}: {e}", input.display()))?
    };
    let doc = Document::parse(&bytes).map_err(|e| e.to_string())?;
    let (scene, unread) = read_project(&doc).map_err(|e| e.to_string())?;
    for u in unread {
        eprintln!("not understood: {u}");
    }
    let t = match (ms, frame) {
        (Some(ms), _) => ms,
        (None, Some(f)) => frame_time_ms(f, scene.fphs),
        (None, None) => 0,
    };
    let mut renderer = Renderer::new()?;
    renderer.media_dir = media;
    renderer.media_files = media_files;
    if let Some(wav) = wav {
        let mixer = am_render::audio::Mixer::new(&scene, |u| renderer.media_file(u));
        let ms = scene.elements.iter().map(|e| e.end_time).max().unwrap_or(0).max(0) as usize;
        let pcm = mixer.render(0, ms * am_render::audio::RATE as usize / 1000);
        std::fs::write(&wav, am_render::audio::wav(&pcm)).map_err(|e| format!("{}: {e}", wav.display()))?;
        println!("{} -> {} ({ms} ms of sound)", input.display(), wav.display());
    }
    let frame = renderer.render(&scene, &Assets::load(&assets)?, t)?;
    for s in &frame.skipped {
        eprintln!("not drawn: {s}");
    }
    frame.write_png(&out)?;
    println!("{} at {t} ms -> {} ({}x{})", input.display(), out.display(), frame.width, frame.height);
    Ok(())
}
