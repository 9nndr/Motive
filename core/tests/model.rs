use am_core::Document;
use am_core::model::*;
use std::path::{Path, PathBuf};

fn fixtures() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../fixtures")
}

fn xml_files(dir: &Path) -> Vec<PathBuf> {
    let mut out = Vec::new();
    let Ok(entries) = std::fs::read_dir(dir) else {
        return out;
    };
    for e in entries.flatten() {
        let p = e.path();
        if p.is_dir() {
            out.extend(xml_files(&p));
        } else if p.extension().is_some_and(|x| x == "xml") {
            out.push(p);
        }
    }
    out.sort();
    out
}

fn read(src: &[u8]) -> std::result::Result<(Scene, Vec<String>), ModelError> {
    read_project(&Document::parse(src).unwrap())
}

fn load(name: &str) -> Scene {
    let path = fixtures().join("anonymized/android/5.0.273.1028427").join(name);
    read(&std::fs::read(path).unwrap()).unwrap().0
}

/// Every fixture must load, and the model must read every attribute and element in it.
/// `raw/` (not committed) holds community projects and is checked when present.
#[test]
fn every_fixture_loads_with_nothing_unread() {
    let mut files = xml_files(&fixtures().join("anonymized"));
    files.extend(xml_files(&fixtures().join("generated")));
    assert!(files.len() >= 19, "expected the committed fixtures, found {}", files.len());
    files.extend(xml_files(&fixtures().join("raw")));
    eprintln!("model check: {} files", files.len());
    for f in files {
        let (_, unread) = read(&std::fs::read(&f).unwrap()).unwrap_or_else(|e| panic!("{}: {e}", f.display()));
        assert!(unread.is_empty(), "{}: unread {unread:?}", f.display());
    }
}

fn by_label<'a>(s: &'a Scene, label: &str) -> &'a SceneElement {
    s.elements.iter().find(|e| e.label == label).unwrap()
}

#[test]
fn transforms_sample_values() {
    let s = load("14-transforms.xml");
    assert_eq!((s.fphs, s.retime), (6000, Retime::Freeze));

    let kf3 = by_label(&s, "kf3");
    assert_eq!((kf3.start_time, kf3.end_time), (0, 2015));
    let loc = &kf3.transform.location;
    assert!(loc.keyed);
    assert_eq!(loc.keyframes.len(), 3);
    assert_eq!(loc.keyframes[1].t, 0.500248);
    assert_eq!(loc.keyframes[1].value, [540.0, 960.0, 0.0]);
    let fill = kf3.fill_color.keyframes[0].value;
    assert_eq!((fill.r, fill.a), (0xb2 as f32 / 255.0, 1.0));
    let ElementKind::Shape { live, properties, .. } = &kf3.kind else { panic!() };
    assert_eq!(live.as_deref(), Some("com.alightcreative.shapes.rect"));
    assert!(matches!(&properties[0].value, PropValue::Vec2(k) if k.keyframes[0].value == [100.0, 100.0]));

    assert_eq!(by_label(&s, "skewx20").transform.skew.keyframes[0].value, [0.349066, 0.0]);
    assert_eq!(by_label(&s, "opa50").transform.opacity.keyframes[0].value, 0.5);
    assert_eq!(by_label(&s, "rot45").transform.rotation.keyframes[0].value, -45.0);
}

#[test]
fn media_layers() {
    let video = &load("03-video.xml").elements[0];
    assert_eq!(video.fill_type, FillType::Media);
    assert_eq!((video.in_time, video.out_time), (0, 16875));
    assert!(video.fill_video.is_some());
    assert_eq!(video.media_fill_mode, MediaFillMode::Fill);

    let audio = &load("04-audio.xml").elements[0];
    assert_eq!(audio.kind, ElementKind::Audio);
    assert_eq!(audio.out_time, 1802);
    assert!(audio.src.is_some());
}

#[test]
fn groups_effects_text_and_ids() {
    let src = br##"<scene ffver="106" fps="29.97" bgcolor="#00000000">
        <shape id="5" startTime="0" endTime="1000"><path d="M 0.0 0.0L 10.0 0.0L 10.0 10.0Z" /></shape>
        <shape id="5" startTime="0" endTime="1000" blending="bogus" />
        <embedScene id="9" startTime="0" endTime="2000" outTime="1500">
          <effect id="com.alightcreative.effects.tile" hidden="true"><property name="offs" type="vec2"><kf t="0" v="1,1" e="elastic 0.25 1.0 0.5 1.0" /><kf t="1" v="2,2" /></property><property name="mode" type="int" value="2" /></effect>
          <scene retime="off"><text id="1" startTime="0" endTime="500" size="24.000000" align="center"><content>a &amp; b&#33;</content></text></scene>
        </embedScene>
        <bookmark t="100" /><bookmark t="100" a="2" />
      </scene>"##;
    let (s, unread) = read(src).unwrap();
    assert!(unread.is_empty(), "{unread:?}");
    assert_eq!((s.fphs, s.background.a), (2997, 0.0));
    assert_eq!(s.bookmarks, [(100, 2)]);
    assert_eq!(s.elements[1].id, 6, "repeated id is made unique");
    assert_eq!(s.elements[1].blending, "normal");
    let ElementKind::Shape { path, live: None, .. } = &s.elements[0].kind else { panic!() };
    assert_eq!((path[0].knots.len(), path[0].closed), (3, true));

    let g = &s.elements[2];
    assert_eq!((g.fill_type, g.out_time), (FillType::Intrinsic, 1500));
    let fx = &g.effects[0];
    assert!(fx.hidden);
    let PropValue::Vec2(offs) = &fx.properties[0].value else { panic!() };
    assert_eq!(offs.keyframes[0].easing, Easing::Elastic { step: 0.25, attack: 1.0, decay: 0.5, magnitude: 1.0 });
    assert_eq!(fx.properties[1].value, PropValue::Int(2));
    let ElementKind::Nested { scene, .. } = &g.kind else { panic!() };
    assert_eq!(scene.retime, Retime::Off);
    let ElementKind::Text(t) = &scene.elements[0].kind else { panic!() };
    assert_eq!((t.size, t.align, t.wrap_width, t.content.as_str()), (24.0, Align::Center, 512, "a & b!"));
}

#[test]
fn unknown_parts_are_reported_not_guessed() {
    let src = br##"<scene><shape id="1" startTime="0" endTime="9" future="x"><futureThing /></shape><mystery /></scene>"##;
    let (_, unread) = read(src).unwrap();
    assert_eq!(unread, ["scene/shape@future", "scene/shape/futureThing", "scene/mystery"]);
}

#[test]
fn imports_that_am_rejects_fail() {
    let cases: &[(&[u8], &str)] = &[
        (br##"<scene><shape id="1" endTime="9" /></scene>"##, "startTime missing"),
        (br##"<scene ffver="109" />"##, "upgrade failed"),
        (br##"<scene bgcolor="#zz" />"##, "bad color"),
        (br##"<scene><shape startTime="0" endTime="9"><transform><rotation value="1"><kf v="2" /></rotation></transform></shape></scene>"##, "both"),
        (br##"<scene><shape startTime="0" endTime="9"><transform><rotation><kf t="0" v="x" /></rotation></transform></shape></scene>"##, "bad keyframe value"),
        (br##"<scene><shape startTime="0" endTime="9"><glow /></shape></scene>"##, "glow"),
        (br##"<scene><shape startTime="0" endTime="9"><shadow direction="inside" /></shape></scene>"##, "cannot load"),
        (br##"<scene><shape startTime="0" endTime="9"><effect id="x"><property name="a" type="weird" /></effect></shape></scene>"##, "invalid type"),
        (br##"<scene><nullobj startTime="0" endTime="9"><transform><scale><animator type="v2d.sine" /></scale></transform></nullobj></scene>"##, "missing required"),
    ];
    for (src, want) in cases {
        let err = read(src).unwrap_err().to_string();
        assert!(err.contains(want), "{}: got `{err}`", String::from_utf8_lossy(src));
    }
    let err = read(cases[3].0).unwrap_err();
    assert_eq!(err.path, "scene/shape/transform/rotation");
}
