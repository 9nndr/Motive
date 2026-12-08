//! Apply import-tested edits to a copy of an Alight Motion XML export.
//! Usage: am-edit SOURCE OUT EDIT...
//! Edits: --title TEXT | --rotation ID XML_DEGREES | --location ID X Y | --opacity ID 0..1
//!        --fill ID RRGGBB | --scale ID X Y | --skew ID X_RAD Y_RAD
//! OUT must not exist yet; the source is never written.

use am_core::edit::{Edit, apply};
use std::io::Write;
use std::process::ExitCode;

const USAGE: &str = "usage: am-edit SOURCE OUT EDIT...
edits: --title TEXT | --rotation ID XML_DEGREES | --location ID X Y | --opacity ID 0..1
       --fill ID RRGGBB | --scale ID X Y | --skew ID X_RAD Y_RAD";

fn parse_edits(args: &[String]) -> Result<Vec<Edit>, String> {
    let mut edits = Vec::new();
    let mut it = args.iter();
    let mut next = |what: &str| it.next().cloned().ok_or(format!("missing {what}"));
    let number = |s: String| s.parse::<f64>().map_err(|_| format!("not a number: {s}"));
    while let Ok(flag) = next("option") {
        let edit = match flag.as_str() {
            "--title" => Edit::SetSceneTitle(next("TEXT")?),
            "--rotation" => Edit::SetShapeRotation {
                layer_id: next("ID")?,
                xml_degrees: number(next("XML_DEGREES")?)?,
            },
            "--location" => Edit::SetShapeLocation {
                layer_id: next("ID")?,
                x: number(next("X")?)?,
                y: number(next("Y")?)?,
            },
            "--opacity" => Edit::SetShapeOpacity {
                layer_id: next("ID")?,
                opacity: number(next("OPACITY")?)?,
            },
            "--fill" => {
                let layer_id = next("ID")?;
                let hex = next("RRGGBB")?;
                let digits = hex.trim_start_matches('#');
                if digits.len() != 6 {
                    return Err(format!("not RRGGBB: {hex}"));
                }
                let rgb =
                    u32::from_str_radix(digits, 16).map_err(|_| format!("not RRGGBB: {hex}"))?;
                Edit::SetShapeFillColor { layer_id, rgb }
            }
            "--scale" => Edit::SetShapeScale {
                layer_id: next("ID")?,
                x: number(next("X")?)?,
                y: number(next("Y")?)?,
            },
            "--skew" => Edit::SetShapeSkew {
                layer_id: next("ID")?,
                x: number(next("X_RAD")?)?,
                y: number(next("Y_RAD")?)?,
            },
            other => return Err(format!("unknown option {other}\n{USAGE}")),
        };
        edits.push(edit);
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
