//! AM project packages (`.amproj`): a zip with the project XML, the media files under their own
//! names, and `manifest.txt` (`uZ/Mo.java` writes it). The XML names its media `amproj:<entry>`,
//! which the renderer finds in the folder the media are unpacked to.

use flate2::read::DeflateDecoder;
use std::fs::File;
use std::io::{self, Read, Seek, SeekFrom};
use std::path::Path;

pub(crate) struct Entry {
    pub(crate) name: String,
    method: u16,
    size: u64,
    offset: u64,
}

fn u16_at(b: &[u8], i: usize) -> u16 {
    u16::from_le_bytes([b[i], b[i + 1]])
}

fn u32_at(b: &[u8], i: usize) -> u32 {
    u32::from_le_bytes([b[i], b[i + 1], b[i + 2], b[i + 3]])
}

/// The central directory: Java's ZipOutputStream writes sizes only there, after each entry.
pub(crate) fn entries(f: &mut File) -> Result<Vec<Entry>, String> {
    let bad = |what: &str| format!("not a project package: {what}");
    let len = f.metadata().map_err(|e| e.to_string())?.len();
    // The end record is 22 bytes plus a comment of at most 65535.
    let tail_len = len.min(22 + 65535);
    let mut tail = vec![0; tail_len as usize];
    f.seek(SeekFrom::Start(len - tail_len)).and_then(|_| f.read_exact(&mut tail)).map_err(|e| e.to_string())?;
    let end = (0..tail.len().saturating_sub(21)).rev().find(|&i| u32_at(&tail, i) == 0x0605_4b50).ok_or_else(|| bad("no zip end record"))?;
    let (count, dir_len, dir_at) = (u16_at(&tail, end + 10), u32_at(&tail, end + 12), u32_at(&tail, end + 16));
    if dir_at == u32::MAX || u64::from(dir_at) + u64::from(dir_len) > len {
        return Err(bad("zip64 or a broken directory"));
    }
    let mut dir = vec![0; dir_len as usize];
    f.seek(SeekFrom::Start(dir_at.into())).and_then(|_| f.read_exact(&mut dir)).map_err(|e| e.to_string())?;
    let mut out = Vec::new();
    let mut i = 0;
    for _ in 0..count {
        if i + 46 > dir.len() || u32_at(&dir, i) != 0x0201_4b50 {
            return Err(bad("broken directory"));
        }
        let name_len = u16_at(&dir, i + 28) as usize;
        let next = i + 46 + name_len + u16_at(&dir, i + 30) as usize + u16_at(&dir, i + 32) as usize;
        let name = dir.get(i + 46..i + 46 + name_len).ok_or_else(|| bad("broken directory"))?;
        out.push(Entry {
            name: String::from_utf8_lossy(name).into_owned(),
            method: u16_at(&dir, i + 10),
            size: u32_at(&dir, i + 24).into(),
            offset: u32_at(&dir, i + 42).into(),
        });
        i = next;
    }
    Ok(out)
}

/// The entry's bytes, at most its stated size.
pub(crate) fn open<'a>(f: &'a mut File, e: &Entry) -> Result<Box<dyn Read + 'a>, String> {
    let mut head = [0; 30];
    f.seek(SeekFrom::Start(e.offset)).and_then(|_| f.read_exact(&mut head)).map_err(|err| err.to_string())?;
    if u32_at(&head, 0) != 0x0403_4b50 {
        return Err(format!("{}: broken entry", e.name));
    }
    f.seek(SeekFrom::Current(i64::from(u16_at(&head, 26)) + i64::from(u16_at(&head, 28)))).map_err(|err| err.to_string())?;
    let r: Box<dyn Read> = match e.method {
        0 => Box::new(f),
        8 => Box::new(DeflateDecoder::new(f)),
        m => return Err(format!("{}: compression method {m} is not supported", e.name)),
    };
    Ok(Box::new(r.take(e.size)))
}

/// A media entry's name, if it is a plain file name that cannot leave the media folder.
fn safe_name(name: &str) -> Option<&str> {
    let ok = !name.is_empty() && name != "." && name != ".." && !name.contains(['/', '\\', '\0', ':']);
    ok.then_some(name)
}

/// Unpacks `package`: writes its media into `media` and returns each project XML with its entry
/// name, in the package's order. AM imports every project of a package (`uZ.M`), as a package
/// shared from several projects holds one XML each.
pub fn unpack(package: &Path, media: &Path) -> Result<Vec<(String, Vec<u8>)>, String> {
    let mut f = File::open(package).map_err(|e| format!("{}: {e}", package.display()))?;
    let entries = entries(&mut f)?;
    let mut projects = Vec::new();
    for xml in entries.iter().filter(|e| e.name.ends_with(".xml")) {
        if xml.size > am_core::MAX_BYTES as u64 {
            return Err(format!("{}: the project XML is {} bytes, limit is {}", xml.name, xml.size, am_core::MAX_BYTES));
        }
        let mut bytes = Vec::new();
        open(&mut f, xml)?.read_to_end(&mut bytes).map_err(|e| e.to_string())?;
        projects.push((xml.name.clone(), bytes));
    }
    if projects.is_empty() {
        return Err("the package holds no project XML".into());
    }
    std::fs::create_dir_all(media).map_err(|e| e.to_string())?;
    for e in &entries {
        if e.name.ends_with(".xml") || e.name == "manifest.txt" {
            continue;
        }
        let Some(name) = safe_name(&e.name) else { continue };
        let mut out = File::create(media.join(name)).map_err(|err| err.to_string())?;
        io::copy(&mut open(&mut f, e)?, &mut out).map_err(|err| format!("{}: {err}", e.name))?;
    }
    Ok(projects)
}

#[cfg(test)]
mod tests {
    use super::*;
    use flate2::write::DeflateEncoder;
    use std::io::Write;

    /// A zip as Java writes it: local headers without sizes, which only the directory carries.
    fn zip(files: &[(&str, &[u8], bool)]) -> Vec<u8> {
        let (mut out, mut dir) = (Vec::new(), Vec::new());
        for &(name, data, deflate) in files {
            let body = if deflate {
                let mut e = DeflateEncoder::new(Vec::new(), flate2::Compression::default());
                e.write_all(data).unwrap();
                e.finish().unwrap()
            } else {
                data.to_vec()
            };
            let method: u16 = if deflate { 8 } else { 0 };
            let at = out.len() as u32;
            out.extend(0x0403_4b50u32.to_le_bytes());
            out.extend([20, 0, 8, 0]);
            out.extend(method.to_le_bytes());
            out.extend([0; 16]);
            out.extend((name.len() as u16).to_le_bytes());
            out.extend([0, 0]);
            out.extend(name.as_bytes());
            out.extend(&body);
            dir.extend(0x0201_4b50u32.to_le_bytes());
            dir.extend([20, 0, 20, 0, 8, 0]);
            dir.extend(method.to_le_bytes());
            dir.extend([0; 8]);
            dir.extend((body.len() as u32).to_le_bytes());
            dir.extend((data.len() as u32).to_le_bytes());
            dir.extend((name.len() as u16).to_le_bytes());
            dir.extend([0; 12]);
            dir.extend(at.to_le_bytes());
            dir.extend(name.as_bytes());
        }
        let dir_at = out.len() as u32;
        let n = files.len() as u16;
        out.extend(&dir);
        out.extend(0x0605_4b50u32.to_le_bytes());
        out.extend([0; 4]);
        out.extend(n.to_le_bytes());
        out.extend(n.to_le_bytes());
        out.extend((dir.len() as u32).to_le_bytes());
        out.extend(dir_at.to_le_bytes());
        out.extend([0, 0]);
        out
    }

    #[test]
    fn unpacks_media_and_returns_the_xml() {
        let dir = std::env::temp_dir().join(format!("am-package-test-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let pkg = dir.join("p.amproj");
        let clip = vec![7u8; 5000];
        std::fs::write(&pkg, zip(&[
            ("clip.mp4", &clip, true),
            ("../escape.png", b"x", false),
            ("b.xml", b"<scene/>", true),
            ("manifest.txt", b"ABC:clip.mp4", false),
            ("a.xml", b"<scene title=\"2\"/>", false),
        ]))
        .unwrap();
        let media = dir.join("media");
        // Every project, in the package's order.
        assert_eq!(unpack(&pkg, &media).unwrap(), [("b.xml".to_string(), b"<scene/>".to_vec()), ("a.xml".to_string(), b"<scene title=\"2\"/>".to_vec())]);
        assert_eq!(std::fs::read(media.join("clip.mp4")).unwrap(), clip);
        assert!(!dir.join("escape.png").exists() && !media.join("manifest.txt").exists());
        std::fs::write(&pkg, b"<scene/>").unwrap();
        assert!(unpack(&pkg, &media).unwrap_err().contains("not a project package"));
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
