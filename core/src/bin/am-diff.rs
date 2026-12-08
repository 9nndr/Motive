//! Print the structural diff of two Alight Motion XML exports.
//! Usage: am-diff BEFORE.xml AFTER.xml

use am_core::Document;
use am_core::diff::diff;
use std::process::ExitCode;

fn load(path: &str) -> Result<Document, String> {
    let bytes = std::fs::read(path).map_err(|e| format!("{path}: {e}"))?;
    Document::parse(&bytes).map_err(|e| format!("{path}: {e}"))
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [a, b] = args.as_slice() else {
        eprintln!("usage: am-diff BEFORE.xml AFTER.xml");
        return ExitCode::from(2);
    };
    let (a, b) = match (load(a), load(b)) {
        (Ok(a), Ok(b)) => (a, b),
        (Err(e), _) | (_, Err(e)) => {
            eprintln!("{e}");
            return ExitCode::from(2);
        }
    };
    let changes = diff(&a, &b);
    for c in &changes {
        let tag = c
            .volatile
            .map(|v| format!("  (volatile: {v})"))
            .unwrap_or_default();
        println!(
            "{}  {:?}{tag}",
            if c.path.is_empty() {
                "(header)"
            } else {
                &c.path
            },
            c.kind
        );
    }
    let real = changes.iter().filter(|c| c.volatile.is_none()).count();
    eprintln!("{} changes, {real} not volatile", changes.len());
    ExitCode::SUCCESS
}
