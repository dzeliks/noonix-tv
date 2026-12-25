// a video's own subtitles without playing it: an mkv keeps an index with every subtitle line's time,
// and where the line itself is. a few small reads bring the times of a whole film; pictures (pgs) have
// times too. anything else (mp4, an mkv without such an index) answers none
use crate::cues::{self, Cue};
use anyhow::{bail, Context, Result};
use std::collections::HashMap;
use std::time::Duration;

/// where the bytes come from: the player's own address (http, with its headers) or a file
#[derive(Debug, Clone, Default)]
pub struct Place {
    pub url: String,
    pub headers: HashMap<String, String>,
}

impl Place {
    pub async fn read(&self, from: u64, len: usize) -> Result<Vec<u8>> {
        if !self.url.starts_with("http") {
            use tokio::io::{AsyncReadExt, AsyncSeekExt};
            let path = self.url.strip_prefix("file://").unwrap_or(&self.url);
            let mut f = tokio::fs::File::open(path).await?;
            f.seek(std::io::SeekFrom::Start(from)).await?;
            let mut out = Vec::new();
            f.take(len as u64).read_to_end(&mut out).await?;
            return Ok(out);
        }
        let mut rb = crate::http::CLIENT.get(&self.url).timeout(Duration::from_secs(12));
        for (k, v) in &self.headers {
            rb = rb.header(k.as_str(), v.as_str());
        }
        let r = rb.header(reqwest::header::RANGE, format!("bytes={from}-{}", from + len as u64 - 1)).send().await?;
        // the whole file instead of the part: never read on
        if r.status().as_u16() != 206 && !(from == 0 && r.status().is_success()) {
            bail!("no ranges ({})", r.status().as_u16());
        }
        use futures::StreamExt;
        let mut out = Vec::new();
        let mut body = r.bytes_stream();
        while let Some(b) = body.next().await {
            out.extend_from_slice(&b?);
            if out.len() >= len {
                break;
            }
        }
        out.truncate(len);
        Ok(out)
    }
}

#[derive(Debug, Clone, Default, PartialEq)]
pub struct Track {
    pub number: u64,
    /// 639-2 as the file says it, or a bcp 47 tag
    pub lang: String,
    pub name: String,
    pub codec: String,
    pub forced: bool,
    /// zlib, or bytes every line starts with
    zlib: bool,
    strip: Vec<u8>,
    /// a line: when (s), its cluster, where in it
    lines: Vec<(f64, u64, Option<u64>)>,
}

impl Track {
    pub fn text(&self) -> bool {
        self.codec.starts_with("S_TEXT")
    }
    pub fn starts(&self) -> Vec<f64> {
        self.lines.iter().map(|l| l.0).collect()
    }
    #[cfg(test)]
    pub fn with(starts: &[f64], forced: bool) -> Self {
        Track { forced, lines: starts.iter().map(|s| (*s, 0, None)).collect(), ..Default::default() }
    }
}

/// one element: (id, where its data starts, its size; none = unknown)
fn element(b: &[u8], at: usize) -> Option<(u32, usize, Option<usize>)> {
    let first = *b.get(at)?;
    let n = first.leading_zeros() as usize + 1;
    if n > 4 || at + n > b.len() {
        return None;
    }
    let id = b[at..at + n].iter().fold(0u32, |a, x| a << 8 | *x as u32);
    let (size, m) = vint(b, at + n)?;
    Some((id, at + n + m, size.map(|s| s as usize)))
}

/// a size: (value, none = unknown, its own length)
fn vint(b: &[u8], at: usize) -> Option<(Option<u64>, usize)> {
    let first = *b.get(at)?;
    let n = first.leading_zeros() as usize + 1;
    if n > 8 || at + n > b.len() {
        return None;
    }
    let mut v = (first as u64) & ((1u64 << (8 - n)) - 1);
    for x in &b[at + 1..at + n] {
        v = v << 8 | *x as u64;
    }
    Some(((v != (1u64 << (7 * n)) - 1).then_some(v), n))
}

/// the elements inside `b`; one that runs past the end is left out
fn inside(b: &[u8]) -> impl Iterator<Item = (u32, &[u8])> {
    let mut at = 0;
    std::iter::from_fn(move || {
        let (id, data, size) = element(b, at)?;
        let end = data.checked_add(size?)?;
        let part = b.get(data..end)?;
        at = end;
        Some((id, part))
    })
}

fn uint(b: &[u8]) -> u64 {
    b.iter().take(8).fold(0, |a, x| a << 8 | *x as u64)
}

fn text(b: &[u8]) -> String {
    String::from_utf8_lossy(b).trim_end_matches('\0').to_owned()
}

const SEGMENT: u32 = 0x1853_8067;
const SEEK_HEAD: u32 = 0x114D_9B74;
const INFO: u32 = 0x1549_A966;
const TRACKS: u32 = 0x1654_AE6B;
const CUES: u32 = 0x1C53_BB6B;
const HEAD: usize = 128 << 10;
const MOST: usize = 12 << 20;

#[derive(Debug, Clone, Default)]
pub struct Subs {
    place: Place,
    segment: u64,
    pub tracks: Vec<Track>,
}

fn track(b: &[u8]) -> Option<Track> {
    let mut t = Track { lang: "eng".into(), ..Default::default() };
    let mut kind = 0;
    for (id, v) in inside(b) {
        match id {
            0xD7 => t.number = uint(v),
            0x83 => kind = uint(v),
            0x86 => t.codec = text(v),
            0x22B59C if !t.lang.contains('-') => t.lang = text(v),
            0x22B59D => t.lang = text(v),
            0x536E => t.name = text(v),
            0x55AA => t.forced = uint(v) == 1,
            // encodings > encoding > compression: algorithm (0 zlib, 3 a cut off start), its settings
            0x6D80 => {
                for (_, e) in inside(v) {
                    for (_, c) in inside(e).filter(|(i, _)| *i == 0x5034) {
                        let algo = inside(c).find(|(i, _)| *i == 0x4254).map_or(0, |(_, a)| uint(a));
                        t.zlib = algo == 0;
                        if algo == 3 {
                            t.strip = inside(c).find(|(i, _)| *i == 0x4255).map(|(_, a)| a.to_vec()).unwrap_or_default();
                        }
                    }
                }
            }
            _ => {}
        }
    }
    (kind == 17).then_some(t)
}

/// an element at `at` of the file, whole
async fn whole(p: &Place, at: u64, id: u32) -> Result<Vec<u8>> {
    let first = p.read(at, 256 << 10).await?;
    let (got, data, size) = element(&first, 0).context("nothing there")?;
    let size = size.filter(|s| got == id && *s <= MOST).context("not that part")?;
    if data + size <= first.len() {
        return Ok(first[data..data + size].to_vec());
    }
    let mut out = first[data..].to_vec();
    out.extend(p.read(at + first.len() as u64, size - out.len()).await?);
    if out.len() < size {
        bail!("cut short");
    }
    Ok(out)
}

/// the subtitle tracks with their lines' times
pub async fn read(place: Place) -> Result<Subs> {
    let head = place.read(0, HEAD).await?;
    let (id, data, size) = element(&head, 0).context("not an mkv")?;
    if id != 0x1A45_DFA3 {
        bail!("not an mkv");
    }
    let (id, seg, _) = element(&head, data + size.unwrap_or(0)).context("no segment")?;
    if id != SEGMENT {
        bail!("no segment");
    }
    // the first parts are mostly right here, the index at the end: the seek head says where
    let mut parts: HashMap<u32, Vec<u8>> = HashMap::new();
    let mut at: HashMap<u32, u64> = HashMap::new();
    for (id, v) in inside(&head[seg..]) {
        if id == SEEK_HEAD {
            for (_, s) in inside(v).filter(|(i, _)| *i == 0x4DBB) {
                let f = |k: u32| inside(s).find(|(i, _)| *i == k).map(|(_, x)| uint(x));
                if let (Some(id), Some(pos)) = (f(0x53AB), f(0x53AC)) {
                    at.insert(id as u32, seg as u64 + pos);
                }
            }
        } else if [INFO, TRACKS, CUES].contains(&id) {
            parts.insert(id, v.to_vec());
        }
    }
    for id in [INFO, TRACKS, CUES] {
        if let (false, Some(pos)) = (parts.contains_key(&id), at.get(&id)) {
            // nothing to index: the big part isn't asked for
            if id == CUES && !parts.get(&TRACKS).is_some_and(|t| inside(t).any(|(_, x)| track(x).is_some())) {
                bail!("no subtitles in the file");
            }
            parts.insert(id, whole(&place, *pos, id).await?);
        }
    }
    let scale = parts.get(&INFO).and_then(|i| inside(i).find(|(k, _)| *k == 0x2AD7B1).map(|(_, v)| uint(v))).unwrap_or(1_000_000) as f64 / 1e9;
    let mut tracks: Vec<Track> = parts.get(&TRACKS).map(|t| inside(t).filter(|(k, _)| *k == 0xAE).filter_map(|(_, x)| track(x)).collect()).unwrap_or_default();
    for (_, point) in inside(parts.get(&CUES).context("no index")?).filter(|(k, _)| *k == 0xBB) {
        let Some(time) = inside(point).find(|(k, _)| *k == 0xB3).map(|(_, v)| uint(v) as f64 * scale) else { continue };
        for (_, pos) in inside(point).filter(|(k, _)| *k == 0xB7) {
            let f = |k: u32| inside(pos).find(|(i, _)| *i == k).map(|(_, v)| uint(v));
            if let (Some(n), Some(cluster)) = (f(0xF7), f(0xF1)) {
                if let Some(t) = tracks.iter_mut().find(|t| t.number == n) {
                    t.lines.push((time, cluster, f(0xF0)));
                }
            }
        }
    }
    tracks.retain(|t| !t.lines.is_empty());
    if tracks.is_empty() {
        bail!("the index has no subtitles");
    }
    tracks.iter_mut().for_each(|t| t.lines.sort_by(|a, b| a.0.total_cmp(&b.0)));
    Ok(Subs { place, segment: seg as u64, tracks })
}

/// a line's block -> what it says
fn said(t: &Track, block: &[u8]) -> Option<String> {
    let (_, n) = vint(block, 0)?;
    let raw = block.get(n + 3..)?;
    let data = if t.zlib {
        use std::io::Read;
        let mut out = Vec::new();
        flate2::read::ZlibDecoder::new(raw).take(1 << 16).read_to_end(&mut out).ok()?;
        out
    } else {
        [t.strip.as_slice(), raw].concat()
    };
    let s = String::from_utf8_lossy(&data).into_owned();
    // ass in an mkv: order, layer, style, name, three margins, effect, the text
    let s = if t.codec == "S_TEXT/ASS" || t.codec == "S_TEXT/SSA" { s.splitn(9, ',').nth(8)?.to_owned() } else { s };
    Some(cues::plain(&s)).filter(|s| !s.is_empty())
}

impl Subs {
    /// line `i` of a track with its words
    pub async fn line(&self, t: &Track, i: usize) -> Result<Cue> {
        let (start, cluster, rel) = *t.lines.get(i).context("no such line")?;
        let rel = rel.context("the index doesn't say where")?;
        let at = self.segment + cluster;
        let (_, data, _) = element(&self.place.read(at, 16).await?, 0).context("no cluster")?;
        let b = self.place.read(at + data as u64 + rel, 4 << 10).await?;
        let (id, from, size) = element(&b, 0).context("no line there")?;
        let body = b.get(from..from + size.context("no size")?).context("a long line")?;
        let (block, long) = match id {
            0xA3 => (body, None),
            0xA0 => (
                inside(body).find(|(k, _)| *k == 0xA1).map(|(_, v)| v).context("no block")?,
                inside(body).find(|(k, _)| *k == 0x9B).map(|(_, v)| uint(v) as f64 / 1000.0),
            ),
            _ => bail!("no line there"),
        };
        let text = said(t, block).context("nothing said")?;
        Ok(Cue { start, end: start + long.unwrap_or(2.0), text })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn times_and_words_of_a_file() {
        let p = Place { url: concat!(env!("CARGO_MANIFEST_DIR"), "/fixtures/subs.mkv").into(), ..Default::default() };
        let s = read(p).await.unwrap();
        assert_eq!(s.tracks.iter().map(|t| (t.lang.as_str(), t.codec.as_str(), t.forced, t.lines.len())).collect::<Vec<_>>(),
                   [("eng", "S_TEXT/UTF8", false, 30), ("ger", "S_TEXT/ASS", true, 30)]);
        let t = &s.tracks[0];
        assert!((t.lines[0].0 - 2.0).abs() < 0.01);
        let c = s.line(t, 4).await.unwrap();
        assert!(c.text.starts_with("Line 5, said at ") && !c.text.contains('<'), "{c:?}");
        assert!((c.end - c.start - 1.5).abs() < 0.05);
        assert!(s.line(&s.tracks[1], 29).await.unwrap().text.starts_with("Line 30, said at "));
    }

    #[test]
    fn squeezed_lines() {
        use std::io::Write;
        let mut z = flate2::write::ZlibEncoder::new(Vec::new(), flate2::Compression::default());
        z.write_all(b"<i>Hello</i>").unwrap();
        let block = [&[0x83, 0, 0, 0][..], &z.finish().unwrap()].concat();
        let t = Track { codec: "S_TEXT/UTF8".into(), zlib: true, ..Default::default() };
        assert_eq!(said(&t, &block).as_deref(), Some("Hello"));
        let t = Track { codec: "S_TEXT/UTF8".into(), strip: b"He".to_vec(), ..Default::default() };
        assert_eq!(said(&t, b"\x83\0\0\0llo").as_deref(), Some("Hello"));
        assert_eq!(vint(&[0x01, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff], 0), Some((None, 8)));
    }
}
