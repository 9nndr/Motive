//! Read an Alight Motion XML export into the model and write it back with Motive's writer.
//! Usage: am-rewrite SOURCE OUT
//! OUT must not exist yet; the source is never written.

use am_core::Document;
use am_core::model::{read_project, write_project};
use std::io::Write;
use std::process::ExitCode;

fn run(args: &[String]) -> Result<(), String> {
    let [source, out] = args else {
        return Err("usage: am-rewrite SOURCE OUT".into());
    };
    let bytes = std::fs::read(source).map_err(|e| format!("{source}: {e}"))?;
    let doc = Document::parse(&bytes).map_err(|e| format!("{source}: {e}"))?;
    let (scene, unread) = read_project(&doc).map_err(|e| format!("{source}: {e}"))?;
    if !unread.is_empty() {
        return Err(format!("{source}: the model would drop {unread:?}"));
    }
    let xml = write_project(&scene);
    // create_new refuses an existing file, so neither the source nor an earlier output is overwritten.
    let mut file =
        std::fs::OpenOptions::new().write(true).create_new(true).open(out).map_err(|e| format!("{out}: {e}"))?;
    if let Err(e) = file.write_all(xml.as_bytes()).and_then(|_| file.sync_all()) {
        let _ = std::fs::remove_file(out);
        return Err(format!("{out}: {e}"));
    }
    eprintln!("wrote {out} ({} bytes)", xml.len());
    Ok(())
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{e}");
            ExitCode::from(2)
        }
    }
}
