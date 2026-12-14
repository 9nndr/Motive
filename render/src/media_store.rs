//! Project media kept once on disk. A template, its projects and their duplicates name the same
//! picture and video files, so each file lives once in a pool folder and the projects' `media/`
//! folders hold symbolic links to it. Android does not let apps make hard links (SELinux denies
//! `link` on app data), but it does let them make symbolic ones.
//!
//! Motive never writes into a media file after it is added, so a pooled file never changes
//! under another project. Deleting a project deletes its links only; [`dedupe`] drops pool
//! files no project links to any more.
use std::collections::HashSet;
use std::fs::{self, File};
use std::io::{self, Read};
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

/// Gives `to` the media file `from`: both become links to one pooled copy. Falls back to a plain
/// copy where links cannot be made.
pub fn link_or_copy(from: &Path, to: &Path, pool: &Path) -> io::Result<()> {
    if let Some(dir) = to.parent() {
        fs::create_dir_all(dir)?;
    }
    match share(from, pool) {
        Ok(target) => {
            let _ = fs::remove_file(to);
            symlink(&target, to).or_else(|_| fs::copy(&target, to).map(|_| ()))
        }
        Err(_) => fs::copy(from, to).map(|_| ()),
    }
}

/// Moves every media file of the projects under `root` (`root/<project>/media/…`) to `pool`, one
/// copy per content, leaving links behind; then deletes pool files no project links to. Answers
/// the bytes freed. A file that cannot be moved stays as it is.
pub fn dedupe(root: &Path, pool: &Path) -> io::Result<u64> {
    let mut files = Vec::new();
    for project in fs::read_dir(root)? {
        let media = project?.path().join("media");
        if media.is_dir() {
            walk(&media, &mut files)?;
        }
    }
    let mut freed = 0;
    let mut used = HashSet::new();
    for f in files {
        match fs::symlink_metadata(&f) {
            Ok(m) if m.file_type().is_symlink() => {
                if let Ok(t) = fs::read_link(&f) {
                    used.insert(t);
                }
            }
            Ok(m) if m.is_file() => {
                // A second file with content already pooled frees its bytes.
                if let Ok(t) = share(&f, pool)
                    && !used.insert(t)
                {
                    freed += m.len();
                }
            }
            _ => {}
        }
    }
    // Only files pooled a while ago: one pooled just now may be about to get its link.
    let old = SystemTime::now() - Duration::from_secs(3600);
    if let Ok(entries) = fs::read_dir(pool) {
        for e in entries.flatten() {
            let p = e.path();
            let stale = e.metadata().and_then(|m| m.modified()).is_ok_and(|t| t < old);
            if stale && !used.contains(&p) {
                freed += e.metadata().map_or(0, |m| m.len());
                let _ = fs::remove_file(p);
            }
        }
    }
    Ok(freed)
}

fn walk(dir: &Path, out: &mut Vec<PathBuf>) -> io::Result<()> {
    for e in fs::read_dir(dir)? {
        let e = e?;
        if e.file_type()?.is_dir() {
            walk(&e.path(), out)?;
        } else {
            out.push(e.path());
        }
    }
    Ok(())
}

/// Makes `file` a link to its content in `pool` and answers the pooled path. The content is
/// copied in first and the link then replaces the file in one rename, so at every moment the
/// file reads whole; a crash leaves at worst an unlinked pool file for [`dedupe`] to drop.
fn share(file: &Path, pool: &Path) -> io::Result<PathBuf> {
    let meta = fs::symlink_metadata(file)?;
    if meta.file_type().is_symlink() {
        let t = fs::read_link(file)?;
        return Ok(if t.is_absolute() { t } else { file.parent().unwrap_or(Path::new("")).join(t) });
    }
    fs::create_dir_all(pool)?;
    let ext = file.extension().map(|e| format!(".{}", e.to_string_lossy())).unwrap_or_default();
    let key = format!("{:016x}-{}", fnv(file)?, meta.len());
    let mut i = 0;
    let target = loop {
        let t = pool.join(if i == 0 { format!("{key}{ext}") } else { format!("{key}-{i}{ext}") });
        if !t.exists() {
            let tmp = t.with_extension("part");
            fs::copy(file, &tmp)?;
            fs::rename(&tmp, &t)?;
            break t;
        }
        // Another content under the same hash gets a numbered name.
        if same(&t, file)? {
            break t;
        }
        i += 1;
    };
    let tmp = file.with_extension("motive-link");
    let _ = fs::remove_file(&tmp);
    symlink(&target, &tmp)?;
    fs::rename(&tmp, file).inspect_err(|_| {
        let _ = fs::remove_file(&tmp);
    })?;
    Ok(target)
}

#[cfg(unix)]
fn symlink(target: &Path, link: &Path) -> io::Result<()> {
    std::os::unix::fs::symlink(target, link)
}

// shortcut: no links on Windows (they need Developer Mode), so media there is copied per project.
#[cfg(not(unix))]
fn symlink(_: &Path, _: &Path) -> io::Result<()> {
    Err(io::Error::new(io::ErrorKind::Unsupported, "no symbolic links"))
}

/// FNV-1a over the file: a fixed hash, so pool names stay the same across builds.
pub(crate) fn fnv(path: &Path) -> io::Result<u64> {
    let mut f = File::open(path)?;
    let mut buf = vec![0; 1 << 16];
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 {
            return Ok(h);
        }
        for b in &buf[..n] {
            h = (h ^ u64::from(*b)).wrapping_mul(0x0100_0000_01b3);
        }
    }
}

fn same(a: &Path, b: &Path) -> io::Result<bool> {
    let (mut a, mut b) = (File::open(a)?, File::open(b)?);
    let (mut x, mut y) = (vec![0; 1 << 16], vec![0; 1 << 16]);
    loop {
        let n = read_full(&mut a, &mut x)?;
        if n != read_full(&mut b, &mut y)? || x[..n] != y[..n] {
            return Ok(false);
        }
        if n == 0 {
            return Ok(true);
        }
    }
}

fn read_full(f: &mut File, buf: &mut [u8]) -> io::Result<usize> {
    let mut n = 0;
    while n < buf.len() {
        match f.read(&mut buf[n..])? {
            0 => break,
            k => n += k,
        }
    }
    Ok(n)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn equal_media_share_one_pooled_file() {
        let root = std::env::temp_dir().join(format!("motive-dedupe-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        let (projects, pool) = (root.join("projects"), root.join("pool"));
        for (p, name, data) in [("a", "x.jpg", "same"), ("b", "x.jpg", "same"), ("b", "y.jpg", "diff"), ("c", "sub/z.jpg", "same")] {
            let f = projects.join(p).join("media").join(name);
            fs::create_dir_all(f.parent().unwrap()).unwrap();
            fs::write(f, data).unwrap();
        }
        assert_eq!(dedupe(&projects, &pool).unwrap(), 8, "two copies of 4 bytes");
        assert_eq!(fs::read_dir(&pool).unwrap().count(), 2, "one file per content");
        let read = |p: &str| fs::read_to_string(projects.join(p)).unwrap();
        let link = |p: &str| fs::read_link(projects.join(p)).unwrap();
        assert_eq!(link("a/media/x.jpg"), link("c/media/sub/z.jpg"));
        assert_eq!((read("a/media/x.jpg"), read("b/media/y.jpg")), ("same".into(), "diff".into()));
        assert_eq!(dedupe(&projects, &pool).unwrap(), 0, "already pooled");

        link_or_copy(&projects.join("b/media/y.jpg"), &projects.join("d/media/y.jpg"), &pool).unwrap();
        assert_eq!(link("d/media/y.jpg"), link("b/media/y.jpg"));
        fs::remove_dir_all(projects.join("b")).unwrap();
        assert_eq!(read("d/media/y.jpg"), "diff", "a link outlives its sibling");

        // A file no project links to goes once it is old enough.
        fs::remove_dir_all(projects.join("d")).unwrap();
        let y = fs::read_link(projects.join("a/media/x.jpg")).unwrap();
        let orphan = fs::read_dir(&pool).unwrap().flatten().map(|e| e.path()).find(|p| *p != y).unwrap();
        File::options().write(true).open(&orphan).unwrap().set_modified(SystemTime::now() - Duration::from_secs(7200)).unwrap();
        assert_eq!(dedupe(&projects, &pool).unwrap(), 4);
        assert!(!orphan.exists());
        assert_eq!(read("a/media/x.jpg"), "same");
        fs::remove_dir_all(&root).unwrap();
    }
}
