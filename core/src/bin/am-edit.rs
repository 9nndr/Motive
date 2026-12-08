//! Apply import-tested edits to a copy of an Alight Motion XML export.
//! Usage: am-edit SOURCE OUT [--title TEXT] [--rotation LAYER_ID XML_DEGREES]...
//! OUT must not exist yet; the source is never written.

use am_core::edit::{Edit, apply};
use std::io::Write;
use std::process::ExitCode;

const USAGE: &str = "usage: am-edit SOURCE OUT [--title TEXT] [--rotation LAYER_ID XML_DEGREES]...";

fn parse_edits(args: &[String]) -> Result<Vec<Edit>, String> {
    let mut edits = Vec::new();
    let mut it = args.iter();
    while let Some(flag) = it.next() {
        match flag.as_str() {
            "--title" => edits.push(Edit::SetSceneTitle(
                it.next().ok_or("--title needs TEXT")?.clone(),
            )),
            "--rotation" => {
                let id = it.next().ok_or("--rotation needs LAYER_ID")?.clone();
                let deg = it.next().ok_or("--rotation needs XML_DEGREES")?;
                let xml_degrees = deg.parse().map_err(|_| format!("not a number: {deg}"))?;
                edits.push(Edit::SetShapeRotation {
                    layer_id: id,
                    xml_degrees,
                });
            }
            other => return Err(format!("unknown option {other}")),
        }
    }
    Ok(edits)
}

fn run(args: &[String]) -> Result<(), String> {
    let [source, out, rest @ ..] = args else {
        return Err(USAGE.into());
    };
    let edits = parse_edits(rest)?;
    let bytes = std::fs::read(source).map_err(|e| format!("{source}: {e}"))?;
    let result = apply(&bytes, &edits).map_err(|e| e.to_string())?;
    // create_new refuses an existing file, so neither the source nor an earlier output is overwritten.
    let mut file = std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(out)
        .map_err(|e| format!("{out}: {e}"))?;
    if let Err(e) = file.write_all(&result).and_then(|_| file.sync_all()) {
        let _ = std::fs::remove_file(out);
        return Err(format!("{out}: {e}"));
    }
    eprintln!(
        "wrote {out} ({} edits, {} bytes)",
        edits.len(),
        result.len()
    );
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
