// extra subtitles for every subtitle preference the file has no embedded track for. every source is
// asked at once, each with its own time limit: opensubtitles.org (keyless, by imdb id and by the
// file's own hash), stremio's opensubtitles v3 addon, opensubtitles.com when the user gave a key,
// and every subtitle addon the user added (by hand or with an extension). candidates are scored
// against the playing release; the best two per preference go on as soon as the fast sources are
// in, and a clearly better one from a slower source replaces the automatic pick mid playback
use crate::config::{self, keys, PATHS};
use crate::http::{self, Req};
use crate::matches::SubLearn;
use crate::ranking;
use futures::StreamExt;
use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

const API: &str = "https://api.opensubtitles.com/api/v1";
/// stremio's own subtitle addon: opensubtitles' catalogue, no key, no per-user quota
pub const V3: &str = "https://opensubtitles-v3.strem.io";
pub const OS_USERNAME: &str = "OPENSUBTITLES_USERNAME";
pub const OS_PASSWORD: &str = "OPENSUBTITLES_PASSWORD";
/// the legacy rest api: no key, a per-ip download quota. its user agent is ours, said outright
const ORG: &str = "https://rest.opensubtitles.org";
const PER_LANGUAGE: usize = 2;
/// a source slower than this is left out of this round
const SOURCE_WAIT: std::time::Duration = std::time::Duration::from_secs(5);
/// the first pick waits this long for the other sources unless all are in
const GRACE: std::time::Duration = std::time::Duration::from_millis(1500);
/// a later find replaces the automatic pick only when it fits this much better
const UPGRADE_BY: f64 = 15.0;

fn agent() -> &'static str {
    concat!("NoonixTV v", env!("CARGO_PKG_VERSION"))
}

/// what we know about the playing file
#[derive(Debug, Clone, Default)]
pub struct Release {
    pub name: String,
    pub group: Option<String>,
    pub resolution: u32,
    pub codec: Option<String>,
    pub fps: f64,
    pub duration: f64,
    /// where it plays from (a file or an http link) and its size: the file's own hash
    pub url: Option<String>,
    pub size: u64,
    /// the movie's or show's name (the sites that search by name too)
    pub title: String,
    /// what a name for this title and episode looks like
    pub ident: std::sync::Arc<crate::ident::Ident>,
    /// the video's own subtitle times, read when first needed
    pub clock: std::sync::Arc<crate::clock::Clock>,
}

impl Release {
    pub fn of(s: &crate::stremio::Stream) -> Self {
        Release {
            name: s.filename.clone().unwrap_or_else(|| s.title.clone()),
            group: s.group.clone(),
            resolution: s.resolution,
            codec: s.codec.clone(),
            fps: 0.0,
            duration: 0.0,
            url: s.url.clone(),
            size: s.size.unwrap_or(0),
            title: String::new(),
            ident: Default::default(),
            clock: Default::default(),
        }
    }
}

/// a length (seconds) that can't be this file's: made for another cut
fn length_off(last: f64, duration: f64) -> Option<String> {
    if duration < 600.0 || last <= 0.0 {
        return None;
    }
    let (end, dur) = (last / 60.0, duration / 60.0);
    if last > duration + 90.0 {
        Some(format!("runs to {end:.0} min, the file is {dur:.0}"))
    } else if last < duration * 0.75 {
        Some(format!("ends at {end:.0} min, the file is {dur:.0}"))
    } else {
        None
    }
}

/// when a subtitle's last line is (h:mm:ss,ms in srt / vtt / ass)
fn last_cue(text: &str) -> f64 {
    static TIME: std::sync::LazyLock<regex::Regex> =
        std::sync::LazyLock::new(|| regex::Regex::new(r"(\d{1,2}):(\d{2}):(\d{2})[,.](\d{2,3})").unwrap());
    TIME.captures_iter(text)
        .filter_map(|c| {
            let n = |i: usize| c[i].parse::<f64>().ok();
            let frac = n(4)? / if c[4].len() == 2 { 100.0 } else { 1000.0 };
            Some(n(1)? * 3600.0 + n(2)? * 60.0 + n(3)? + frac)
        })
        .fold(0.0, f64::max)
}

/// made for another cut: lines well past the end of this file, or ending far too early
fn wrong_length(path: &str, rel: &Release) -> Option<String> {
    if rel.duration < 600.0 {
        return None;
    }
    let bytes = std::fs::read(path).ok()?;
    length_off(last_cue(&String::from_utf8_lossy(&bytes)), rel.duration)
}

/// a downloaded subtitle held against the playing file
struct Settled {
    /// the file to play: the same one, or a copy with its times moved
    path: String,
    /// "ok" on the video's own times, "moved" onto them, none when there was nothing to hold it against
    timed: Option<&'static str>,
    /// for another cut or episode
    wrong: Option<String>,
}

async fn settle(path: String, rel: &Release) -> Settled {
    use crate::clock::Verdict;
    let text = std::fs::read(&path).map(|b| String::from_utf8_lossy(&b).into_owned()).unwrap_or_default();
    let starts: Vec<f64> = crate::cues::parse(&text).iter().map(|c| c.start).collect();
    match rel.clock.judge(&starts).await {
        Verdict::OnTime => Settled { path, timed: Some("ok"), wrong: None },
        Verdict::Off(f) => {
            tracing::info!("subtitle moved {:+.2} s, speed {:.4} ({:.0}% of its lines fit)", f.offset, f.scale, f.share * 100.0);
            let p = std::path::Path::new(&path);
            let ext = p.extension().and_then(|e| e.to_str()).unwrap_or("srt");
            let to = p.with_extension(format!("t{:.0}_{:.0}.{ext}", f.offset * 1000.0, f.scale * 10000.0));
            match std::fs::write(&to, crate::cues::retime(&text, &f)) {
                Ok(()) => Settled { path: to.to_string_lossy().into_owned(), timed: Some("moved"), wrong: None },
                Err(e) => {
                    tracing::warn!("moved subtitle: {e}");
                    Settled { path, timed: None, wrong: None }
                }
            }
        }
        Verdict::Other => Settled { path, timed: None, wrong: Some("its lines aren't this video's".into()) },
        Verdict::Unknown => {
            let wrong = wrong_length(&path, rel);
            Settled { path, timed: None, wrong }
        }
    }
}

/// a subtitle the viewer brought or chose: on the video's times when they can be told, never refused
pub async fn on_time(f: Found, rel: &Release) -> Found {
    held(f, rel).await.0
}

/// the same, and whether it's made for another cut or episode
pub async fn held(mut f: Found, rel: &Release) -> (Found, bool) {
    let s = settle(f.path, rel).await;
    if let Some(why) = &s.wrong {
        tracing::info!("subtitle {}: {why}", f.title);
    }
    f.path = s.path;
    f.src = with_timed(f.src, s.timed);
    (f, s.wrong.is_some())
}

/// kept with the subtitle: a delay set by hand on a moved file means nothing on the file as it came
fn with_timed(mut src: Value, timed: Option<&str>) -> Value {
    if let Some(t) = timed {
        if !src.is_object() {
            src = json!({});
        }
        src["timed"] = json!(t);
    }
    src
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Found {
    pub path: String,
    pub lang: String,
    pub title: String,
    pub score: f64,
    /// ext:<file name>, provider and how to get it again: the match marks' identity
    pub key: String,
    pub provider: String,
    pub src: Value,
    /// liked with this very file before
    pub liked: bool,
}

impl Found {
    pub fn sub(&self) -> crate::matches::Sub {
        crate::matches::Sub { key: self.key.clone(), lang: self.lang.clone(), name: self.title.clone(), provider: self.provider.clone(), src: Some(self.src.clone()) }
    }
}

const CP1250: &str = "€\u{fffd}‚\u{fffd}„…†‡\u{fffd}‰Š‹ŚŤŽŹ\u{fffd}‘’“”•–—\u{fffd}™š›śťžź\u{a0}ˇ˘Ł¤Ą¦§¨©Ş«¬\u{ad}®Ż°±˛ł´µ¶·¸ąş»Ľ˝ľżŔÁÂĂÄĹĆÇČÉĘËĚÍÎĎĐŃŇÓÔŐÖ×ŘŮÚŰÜÝŢßŕáâăäĺćçčéęëěíîďđńňóôőö÷řůúűüýţ˙";
const CP1251: &str = "ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—\u{fffd}™љ›њќћџ\u{a0}ЎўЈ¤Ґ¦§Ё©Є«¬\u{ad}®Ї°±Ііґµ¶·ё№є»јЅѕїАБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмнопрстуфхцчшщъыьэюя";

/// windows-1252 from 0x80 to 0x9f, past that it's latin-1
const CP1252: &str = "€\u{81}‚ƒ„…†‡ˆ‰Š‹Œ\u{8d}Ž\u{8f}\u{90}‘’“”•–—˜™š›œ\u{9d}žŸ";
/// the languages that were saved in it
const WESTERN: &[&str] = &["en", "de", "fr", "es", "it", "pt", "nl", "sv", "da", "no", "fi"];

/// old subtitle files are in a windows code page: mostly latin 1250 here, 1251 when the letters
/// themselves are all high bytes (cyrillic), 1252 when the words are western
fn decode(bytes: &[u8]) -> Option<String> {
    let utf16 = |be: bool| {
        let units = bytes[2..].as_chunks::<2>().0.iter().map(|p| if be { u16::from_be_bytes(*p) } else { u16::from_le_bytes(*p) });
        char::decode_utf16(units).map(|c| c.unwrap_or('\u{fffd}')).collect::<String>()
    };
    let text = match bytes {
        [0xff, 0xfe, ..] => utf16(false),
        [0xfe, 0xff, ..] => utf16(true),
        _ => match std::str::from_utf8(bytes) {
            Ok(t) => t.trim_start_matches('\u{feff}').to_owned(),
            Err(_) => {
                let high = bytes.iter().filter(|b| **b >= 0xc0).count();
                let plain = bytes.iter().filter(|b| b.is_ascii_alphabetic()).count();
                let by = |table: Vec<char>| bytes.iter().map(|b| if b.is_ascii() { *b as char } else { table[*b as usize - 0x80] }).collect::<String>();
                let text = by((if high > plain { CP1251 } else { CP1250 }).chars().collect());
                if WESTERN.contains(&crate::beside::spoken(&text)) { by(CP1252.chars().chain('\u{a0}'..='\u{ff}').collect()) } else { text }
            }
        },
    };
    // a binary .sub, not text
    (!text.contains('\0')).then_some(unmangle(text))
}

/// utf-8 that was read as windows-1252 and saved again ("â™ª" for "♪", "Ä‡" for "ć"): put back.
/// anything that doesn't go back cleanly stays as it was
fn unmangle(text: String) -> String {
    let looks = text.chars().zip(text.chars().skip(1)).any(|(a, b)| ('\u{c2}'..='\u{f4}').contains(&a) && (('\u{80}'..='\u{bf}').contains(&b) || CP1252.contains(b)));
    if !looks {
        return text;
    }
    let mut bytes = Vec::with_capacity(text.len());
    for c in text.chars() {
        let b = if (c as u32) < 0x80 || ((c as u32) >= 0xa0 && (c as u32) < 0x100) {
            c as u32 as u8
        } else if let Some(i) = CP1252.chars().position(|x| x == c) {
            0x80 + i as u8
        } else {
            // a real character past latin-1: not mangled after all
            return text;
        };
        bytes.push(b);
    }
    String::from_utf8(bytes).unwrap_or(text)
}

/// italics / bold / underline tags typed with spaces (< / i >, < i>), or closing what never
/// opened in that cue: players show those as text
/// the cues a site slips in ("advertise with us", "watch online at …", an addon's own banner)
fn strip_ads(text: &str) -> String {
    static AD: std::sync::LazyLock<regex::Regex> = std::sync::LazyLock::new(|| {
        regex::Regex::new(r"(?i)opensubtitles\.(org|com)|osdb\.link|advertise your product|become vip member|opensubtitles v3\+|api\.opensubtitles").unwrap()
    });
    let nl = if text.contains("\r\n") { "\r\n" } else { "\n" };
    let gap = format!("{nl}{nl}");
    let cues: Vec<&str> = text.split(gap.as_str()).collect();
    if !cues.iter().any(|c| AD.is_match(c)) {
        return text.to_owned();
    }
    // a cue is its timing line and text; the header of a vtt (WEBVTT) has no timing and stays
    cues.into_iter().filter(|c| !(c.contains("-->") && AD.is_match(c))).collect::<Vec<_>>().join(gap.as_str())
}

/// what every fetched or imported subtitle goes through before the player gets it
fn clean(text: &str) -> String {
    strip_ads(&tidy(text))
}

fn tidy(text: &str) -> String {
    static TAG: std::sync::LazyLock<regex::Regex> =
        std::sync::LazyLock::new(|| regex::Regex::new(r"<\s*(/?)\s*([iIbBuU])\s*>").unwrap());
    let nl = if text.contains("\r\n") { "\r\n" } else { "\n" };
    let cue_gap = format!("{nl}{nl}");
    text.split(cue_gap.as_str())
        .map(|cue| {
            let mut open = [0usize; 3];
            TAG.replace_all(cue, |c: &regex::Captures| {
                let t = c[2].to_lowercase();
                let k = "ibu".find(&t).unwrap_or(0);
                if c[1].is_empty() {
                    open[k] += 1;
                } else if open[k] == 0 {
                    return String::new();
                } else {
                    open[k] -= 1;
                }
                format!("<{}{t}>", &c[1])
            })
            .into_owned()
        })
        .collect::<Vec<_>>()
        .join(cue_gap.as_str())
}

/// a subtitle file of the viewer's own, kept as a utf-8 copy (it reads right, and stays when the
/// original moves)
pub fn import(path: &str) -> Result<Found> {
    let file = std::path::Path::new(path);
    let bytes = std::fs::read(file)?;
    let name = file.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    keep(&name, &crate::beside::named(&name), &bytes, 0.0)
}

/// a subtitle file's utf-8 copy for the player. lang: "" = told from what's written in it. fps: the video's
/// (0 = not known), for the kind that counts frames
pub fn keep(name: &str, lang: &str, bytes: &[u8], fps: f64) -> Result<Found> {
    use std::hash::{Hash, Hasher};
    anyhow::ensure!(bytes.len() <= 8 << 20, "not a subtitle file");
    let mut text = decode(bytes).context("not a subtitle file")?;
    let mut ext = name.rsplit_once('.').map_or("srt".to_owned(), |(_, e)| e.to_lowercase());
    if let Some(srt) = (ext == "sub").then(|| crate::cues::from_frames(&text, fps)).flatten() {
        text = srt;
        ext = "srt".into();
    }
    let lang = if lang.is_empty() {
        let said: Vec<String> = crate::cues::parse(&text).into_iter().map(|c| c.text).collect();
        crate::beside::spoken(&if said.is_empty() { text.clone() } else { said.join("\n") }).to_owned()
    } else {
        lang.to_owned()
    };
    let mut hash = std::collections::hash_map::DefaultHasher::new();
    bytes.hash(&mut hash);
    let dir = PATHS.cache.join("subs");
    std::fs::create_dir_all(&dir)?;
    let copy = dir.join(format!("import-{:016x}.{ext}", hash.finish()));
    std::fs::write(&copy, clean(&text))?;
    Ok(Found {
        path: copy.to_string_lossy().into_owned(),
        lang,
        key: format!("ext:{name}"),
        title: name.to_owned(),
        score: 0.0,
        provider: "file".into(),
        src: Value::Null,
        liked: false,
    })
}

fn req(url: String) -> Req {
    Req::get(url)
        .header("Api-Key", &config::secret(keys::OPENSUBTITLES_API_KEY).unwrap_or_default())
        .header("User-Agent", concat!("NoonixTV v", env!("CARGO_PKG_VERSION")))
        .header("Accept", "application/json")
        .timeout(10)
}

/// opensubtitles.com is used when the user turned it on and gave a key (a key alone means on)
pub async fn opensubtitles_on() -> bool {
    if !config::has_secret(keys::OPENSUBTITLES_API_KEY) {
        return false;
    }
    let app = crate::store::with(|c| crate::store::settings(c, "app")).await.unwrap_or_default();
    app.get("opensubtitles").and_then(Value::as_bool).unwrap_or(true)
}

// a signed-in user's token (24 h) raises the quota to their account's
static OS_TOKEN: once_cell::sync::Lazy<tokio::sync::Mutex<Option<(String, i64)>>> = once_cell::sync::Lazy::new(|| tokio::sync::Mutex::new(None));

/// logs in with the stored account, if there is one
pub async fn login(force: bool) -> Result<Option<String>> {
    let (Some(user), Some(pass)) = (config::secret(OS_USERNAME), config::secret(OS_PASSWORD)) else {
        return Ok(None);
    };
    let mut slot = OS_TOKEN.lock().await;
    if let Some((t, until)) = slot.as_ref() {
        if !force && *until > crate::store::now() {
            return Ok(Some(t.clone()));
        }
    }
    let r = Req::post(format!("{API}/login"), json!({ "username": user, "password": pass }))
        .header("Api-Key", &config::secret(keys::OPENSUBTITLES_API_KEY).unwrap_or_default())
        .header("User-Agent", concat!("NoonixTV v", env!("CARGO_PKG_VERSION")))
        .header("Accept", "application/json")
        .timeout(10);
    let v = http::json(&r).await.context("OpenSubtitles sign-in failed")?;
    let token = v.get("token").and_then(Value::as_str).context("OpenSubtitles didn't sign in")?.to_owned();
    *slot = Some((token.clone(), crate::store::now() + 23 * 3600));
    Ok(Some(token))
}

/// for setup: the key works (and the account, when given); {ok, downloads, message}
pub async fn check() -> Result<Value> {
    http::ensure(config::has_secret(keys::OPENSUBTITLES_API_KEY), "no OpenSubtitles key")?;
    let v = http::json(&req(format!("{API}/infos/formats"))).await.context("the key wasn't accepted")?;
    http::ensure(v.get("data").is_some(), "the key wasn't accepted")?;
    let mut out = json!({ "ok": true });
    if let Some(token) = login(true).await? {
        let me = http::json(&req(format!("{API}/infos/user")).header("Authorization", &format!("Bearer {token}"))).await?;
        out["downloads"] = me.pointer("/data/allowed_downloads").cloned().unwrap_or(Value::Null);
        out["vip"] = me.pointer("/data/vip").cloned().unwrap_or(Value::Null);
    }
    Ok(out)
}

/// opensubtitles language codes for one preference set
fn os_codes(set: &[String]) -> Vec<String> {
    set.iter().map(|c| if c == "pt" { "pt-PT".into() } else { c.clone() }).collect()
}

/// the 2-letter code of a track language tag (eng, en, scc, en-US, es-419...)
pub fn two_letter(tag: &str) -> Option<String> {
    let t = tag.split(['-', '_']).next().unwrap_or("").to_lowercase();
    if t.len() == 2 {
        return Some(t);
    }
    crate::stremio::LANGUAGE_NAMES
        .iter()
        .map(|(c, _)| *c)
        .find(|c| crate::stremio::iso639_tags(c).contains(&t))
        .map(str::to_owned)
}

/// `word` in `text` with nothing of a word right around it ("dl" isn't in "mnkyddl")
fn has_word(text: &str, word: &str) -> bool {
    !word.is_empty()
        && text.match_indices(word).any(|(i, m)| {
            !text[..i].chars().next_back().is_some_and(char::is_alphanumeric) && !text[i + m.len()..].chars().next().is_some_and(char::is_alphanumeric)
        })
}

/// how well a subtitle fits this exact file: group, fps, resolution, codec, web timing
pub fn match_score(attr: &Value, rel: &Release) -> f64 {
    let raw = attr.get("release").and_then(Value::as_str).unwrap_or("");
    let release = raw.to_lowercase();
    let mut n = 0.0;
    // the sites count some shows' episodes in another order: the episode's own name tells
    let (ours, theirs) = (crate::ident::range(&rel.name), crate::ident::range(raw));
    match rel.ident.fit(raw) {
        crate::ident::Fit::Other => n -= 40.0,
        _ if ours != theirs && !raw.is_empty() => n -= 30.0,
        _ => {}
    }
    // found by the file's own hash: timed against these very bytes
    if attr.get("hash").and_then(Value::as_bool).unwrap_or(false) {
        n += 60.0;
    }
    // made for this very file: nothing fits better
    if !release.is_empty() && same_name(&release, &rel.name) {
        n += 40.0;
    }
    if let Some(g) = rel.group.as_deref().map(str::to_lowercase).filter(|g| crate::stremio::real_group(g)) {
        if has_word(&release, &g) {
            n += 20.0;
        }
    }
    let fps = attr.get("fps").and_then(Value::as_f64).unwrap_or(0.0);
    if rel.fps > 0.0 && fps > 0.0 {
        let off = (rel.fps - fps).abs();
        // 25 against 23.976 drifts by 4 %. the tag is often wrong, so it only breaks a tie
        n += if off < 0.01 { 8.0 } else if off > 0.5 { -6.0 } else { 0.0 };
    }
    if rel.resolution > 0 && release.contains(&format!("{}p", rel.resolution)) {
        n += 5.0;
    }
    let codec_hit = match rel.codec.as_deref() {
        Some("HEVC") => ["x265", "h265", "h.265", "hevc"].iter().any(|c| release.contains(c)),
        Some("AVC") => ["x264", "h264", "h.264", "avc"].iter().any(|c| release.contains(c)),
        _ => false,
    };
    if codec_hit {
        n += 3.0;
    }
    // web releases share the same timing across groups
    let web = |s: &str| s.contains("web-dl") || s.contains("webdl") || s.contains("web.") || s.contains("webrip");
    if web(&rel.name.to_lowercase()) && web(&release) {
        n += 4.0;
    }
    n
}

/// how good the subtitle is on its own: popularity, ratings, trusted uploader, sdh
pub fn quality(attr: &Value) -> f64 {
    let mut n = (attr.get("download_count").and_then(Value::as_f64).unwrap_or(0.0) / 100.0).min(10.0);
    if attr.get("hearing_impaired").and_then(Value::as_bool).unwrap_or(false) {
        n -= 8.0;
    }
    if attr.get("from_trusted").and_then(Value::as_bool).unwrap_or(false) {
        n += 3.0;
    }
    n + attr.get("ratings").and_then(Value::as_f64).unwrap_or(0.0) * 2.0
}

fn translated(attr: &Value) -> bool {
    attr.get("machine_translated").and_then(Value::as_bool).unwrap_or(false)
        || attr.get("ai_translated").and_then(Value::as_bool).unwrap_or(false)
}

#[derive(Debug, Clone, PartialEq)]
enum Src {
    /// opensubtitles.com (the user's key): file id
    OpenSubtitles(i64),
    /// stremio's opensubtitles v3 addon: (id, url)
    Addon(String, String),
    /// opensubtitles.org's keyless api: (subtitle file id, plain utf-8 download)
    Org(String, String),
    /// a subtitle addon the user added: (its name, id, url)
    Stremio(String, String, String),
    /// titlovi.com (the user's account): (type, media id)
    Titlovi(String, i64),
}

/// a name that's safe as a file name, and short
fn slug(s: &str) -> String {
    use std::hash::{Hash, Hasher};
    let mut h = std::collections::hash_map::DefaultHasher::new();
    s.hash(&mut h);
    format!("{:016x}", h.finish())
}

impl Src {
    fn file_name(&self) -> String {
        match self {
            Src::OpenSubtitles(file_id) => format!("{file_id}.srt"),
            Src::Addon(id, _) => format!("v3-{}.srt", id.replace(['/', '.'], "_")),
            Src::Org(id, _) => format!("org-{}.srt", id.replace(['/', '.'], "_")),
            Src::Stremio(name, id, url) => format!("sa-{}.srt", slug(&format!("{name}|{id}|{url}"))),
            Src::Titlovi(kind, id) => format!("titlovi-{}-{id}.srt", kind.replace(['/', '.'], "_")),
        }
    }
    fn key(&self) -> String {
        format!("ext:{}", self.file_name())
    }
    fn provider(&self) -> &str {
        match self {
            Src::OpenSubtitles(_) => "opensubtitles",
            Src::Addon(..) => "v3",
            Src::Org(..) => "opensubtitles.org",
            Src::Stremio(name, ..) => name,
            Src::Titlovi(..) => "titlovi",
        }
    }
    /// what the picker says it came from
    fn label(&self) -> String {
        match self {
            Src::OpenSubtitles(_) => "OpenSubtitles".into(),
            Src::Addon(..) => "OpenSubtitles v3".into(),
            Src::Org(..) => "OpenSubtitles.org".into(),
            Src::Stremio(name, ..) => name.clone(),
            Src::Titlovi(..) => "Titlovi.com".into(),
        }
    }
    /// counts against a daily download quota (keep it for what nothing else has)
    fn metered(&self) -> bool {
        matches!(self, Src::OpenSubtitles(_))
    }
    fn json(&self) -> Value {
        match self {
            Src::OpenSubtitles(file_id) => json!({ "os": file_id }),
            Src::Addon(id, url) => json!({ "v3": id, "url": url }),
            Src::Org(id, url) => json!({ "org": id, "url": url }),
            Src::Stremio(name, id, url) => json!({ "addon": name, "id": id, "url": url }),
            Src::Titlovi(kind, id) => json!({ "titlovi": id, "type": kind }),
        }
    }
    fn from_json(v: &Value) -> Option<Src> {
        if let Some(id) = v.get("os").and_then(Value::as_i64) {
            return Some(Src::OpenSubtitles(id));
        }
        if let Some(id) = v.get("titlovi").and_then(Value::as_i64) {
            return Some(Src::Titlovi(v.get("type").and_then(Value::as_str).unwrap_or("1").to_owned(), id));
        }
        let url = v.get("url")?.as_str()?.to_owned();
        if let Some(id) = v.get("org").and_then(Value::as_str) {
            return Some(Src::Org(id.to_owned(), url));
        }
        if let Some(name) = v.get("addon").and_then(Value::as_str) {
            return Some(Src::Stremio(name.to_owned(), v.get("id").and_then(Value::as_str).unwrap_or("").to_owned(), url));
        }
        Some(Src::Addon(v.get("v3")?.as_str()?.to_owned(), url))
    }
}

#[derive(Debug, Clone)]
struct Cand {
    translated: bool,
    fit: f64,
    lang_rank: usize, // position in the preference set (balkan: sr, bs, hr)
    quality: f64,
    src: Src,
    release: String,
    lang: String,
}

/// machine translations last, then the best fit to the file, then the preferred language,
/// then popularity: a serbian sub for another release never beats a croatian one for this one
/// one release name either way: case, separators and the file extension don't count
fn same_name(a: &str, b: &str) -> bool {
    let norm = |s: &str| {
        let s = s.trim().to_lowercase();
        let s = [".mkv", ".mp4", ".avi", ".srt", ".ass", ".sub"].iter().fold(s, |s, e| s.strip_suffix(e).map(str::to_owned).unwrap_or(s));
        s.chars().map(|c| if c.is_alphanumeric() { c } else { '.' }).collect::<String>().split('.').filter(|p| !p.is_empty()).collect::<Vec<_>>().join(".")
    };
    let (a, b) = (norm(a), norm(b));
    !a.is_empty() && a == b
}

fn order(c: &mut [Cand]) {
    c.sort_by(|a, b| {
        a.translated
            .cmp(&b.translated)
            .then(b.fit.total_cmp(&a.fit))
            .then(a.lang_rank.cmp(&b.lang_rank))
            .then(b.quality.total_cmp(&a.quality))
            // the same subtitle on a free source before the one that spends the daily quota
            .then(a.src.metered().cmp(&b.src.metered()))
    });
}

/// the same subtitle from two sources (opensubtitles' catalogue sits behind three of them): the
/// first in the order stays
fn dedupe(c: &mut Vec<Cand>) {
    let mut keys = std::collections::HashSet::new();
    // two uploads of one release on the same source are two subtitles; across sources, one
    let mut names: std::collections::HashMap<String, String> = Default::default();
    c.retain(|x| {
        if !keys.insert(x.src.key()) {
            return false;
        }
        if x.release.is_empty() {
            return true;
        }
        let name = format!("{}|{}", x.lang, x.release.to_lowercase());
        match names.get(&name) {
            Some(p) => p == x.src.provider(),
            None => {
                names.insert(name, x.src.provider().to_owned());
                true
            }
        }
    });
}

/// a cached copy: written as .srt, or .vtt / .ass when that's what came
fn stored(src: &Src) -> Option<std::path::PathBuf> {
    let base = PATHS.cache.join("subs").join(src.file_name());
    ["srt", "vtt", "ass"].iter().map(|e| base.with_extension(e)).find(|p| p.exists())
}

/// the file kind by its first line (mpv reads the name's extension as a hint)
fn kind_of(text: &str) -> &'static str {
    let head = text.trim_start_matches('\u{feff}').trim_start();
    if head.starts_with("WEBVTT") {
        "vtt"
    } else if head.starts_with("[Script Info]") {
        "ass"
    } else {
        "srt"
    }
}

async fn download(src: &Src) -> Result<String> {
    let dir = PATHS.cache.join("subs");
    if let Some(path) = stored(src) {
        // saved before the tidy-up: once more through it
        if let Ok(bytes) = std::fs::read(&path) {
            if let Some(t) = decode(&bytes).filter(|t| clean(t) != *t) {
                let _ = std::fs::write(&path, clean(&t));
            }
        }
        return Ok(path.to_string_lossy().into_owned());
    }
    let bytes: bytes::Bytes = if let Src::Titlovi(kind, id) = src {
        crate::titlovi::download(kind, *id).await?.into()
    } else {
        let link = match src {
            Src::OpenSubtitles(file_id) => os_link(*file_id).await?,
            Src::Addon(_, url) | Src::Org(_, url) | Src::Stremio(_, _, url) => url.clone(),
            Src::Titlovi(..) => unreachable!(),
        };
        let mut r = Req::get(link).timeout(10);
        if matches!(src, Src::Org(..)) {
            r = r.header("User-Agent", agent());
        }
        let (status, bytes) = http::send(&r).await?;
        http::ensure(status.is_success() && !bytes.is_empty(), "subtitle download failed")?;
        bytes
    };
    std::fs::create_dir_all(&dir)?;
    let path = match decode(&bytes) {
        Some(t) => {
            let t = clean(&t);
            // a page instead of a file (a spent quota answers with html)
            http::ensure(!t.trim_start().starts_with('<') || t.contains("-->"), "subtitle download failed")?;
            let path = dir.join(src.file_name()).with_extension(kind_of(&t));
            std::fs::write(&path, t)?;
            path
        }
        None => {
            let path = dir.join(src.file_name());
            std::fs::write(&path, &bytes)?;
            path
        }
    };
    Ok(path.to_string_lossy().into_owned())
}

/// a one-time link for one file; counts against the account's (or this ip's) daily quota
async fn os_link(file_id: i64) -> Result<String> {
    let key = config::secret(keys::OPENSUBTITLES_API_KEY).unwrap_or_default();
    let mut r = Req::post(format!("{API}/download"), json!({ "file_id": file_id }))
        .header("Api-Key", &key)
        .header("User-Agent", concat!("NoonixTV v", env!("CARGO_PKG_VERSION")))
        .header("Accept", "application/json")
        .timeout(10);
    if let Ok(Some(token)) = login(false).await {
        r = r.header("Authorization", &format!("Bearer {token}"));
    }
    let v = http::json(&r).await?;
    // a dead key or a spent quota answers with a message instead of a link
    let link = v.get("link").and_then(Value::as_str).with_context(|| {
        format!("no download link: {}", v.get("message").and_then(Value::as_str).unwrap_or("unknown"))
    })?;
    Ok(link.to_owned())
}

/// the api key is purged after 60 days without a download: one real download resets that
/// (the search only finds something to download; the file itself isn't fetched)
pub async fn keepalive() -> Result<String> {
    http::ensure(config::has_secret(keys::OPENSUBTITLES_API_KEY), "no OpenSubtitles key")?;
    let v = http::json(&req(format!("{API}/subtitles?languages=en&query=hello"))).await?;
    let file_id = v.pointer("/data/0/attributes/files/0/file_id").and_then(Value::as_i64).context("no subtitle to download")?;
    let r = Req::post(format!("{API}/download"), json!({ "file_id": file_id }))
        .header("Api-Key", &config::secret(keys::OPENSUBTITLES_API_KEY).unwrap_or_default())
        .header("User-Agent", concat!("NoonixTV v", env!("CARGO_PKG_VERSION")))
        .header("Accept", "application/json")
        .timeout(10);
    let d = http::json(&r).await?;
    http::ensure(d.get("link").is_some(), d.get("message").and_then(Value::as_str).unwrap_or("download refused"))?;
    Ok(format!("{} downloads left today", d.get("remaining").and_then(Value::as_i64).unwrap_or(-1)))
}

/// opensubtitles.com candidates for the missing language codes: (2-letter lang, attributes, source)
async fn os_candidates(imdb: &str, season: Option<i64>, episode: Option<i64>, codes: &[String]) -> Result<Vec<(String, Value, Src)>> {
    let num = imdb.trim_start_matches("tt").trim_start_matches('0');
    let url = match (season, episode) {
        (Some(s), Some(e)) => format!("{API}/subtitles?episode_number={e}&languages={}&parent_imdb_id={num}&season_number={s}", codes.join(",")),
        _ => format!("{API}/subtitles?imdb_id={num}&languages={}", codes.join(",")),
    };
    // a few hours: the sources sheet asks for the same list again and again
    let v = http::cached_json(&format!("ossubs:{url}"), 3 * 3600, req(url.clone())).await?;
    Ok(v.get("data")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|d| {
            let attr = d.get("attributes")?;
            let lang = attr.get("language").and_then(Value::as_str).unwrap_or("").to_lowercase();
            let lang = lang.split('-').next().unwrap_or("").to_owned();
            let file_id = attr.pointer("/files/0/file_id").and_then(Value::as_i64)?;
            Some((lang, attr.clone(), Src::OpenSubtitles(file_id)))
        })
        .collect())
}

/// the v3 addon answers every language at once, already in its own order: that order is
/// the only popularity it tells
fn v3_parse(v: &Value) -> Vec<(String, Value, Src)> {
    let list = v.get("subtitles").and_then(Value::as_array).cloned().unwrap_or_default();
    let n = list.len().max(1) as f64;
    list.iter()
        .enumerate()
        .filter_map(|(i, s)| {
            let url = s.get("url").and_then(Value::as_str)?.to_owned();
            let id = s.get("id").map(|x| x.as_str().map(str::to_owned).unwrap_or_else(|| x.to_string())).unwrap_or_else(|| i.to_string());
            let lang = two_letter(s.get("lang").and_then(Value::as_str).unwrap_or(""))?;
            let file = s.get("subtitleFileName").and_then(Value::as_str).unwrap_or("");
            let release = s.get("movieReleaseName").and_then(Value::as_str).filter(|r| !r.is_empty()).unwrap_or(file);
            // the addon's own group for it (synced to another release now and then)
            let group = s.get("releaseGroup").and_then(Value::as_str).unwrap_or("");
            let fps = s.get("fpsMilli").and_then(Value::as_f64).map(|f| f / 1000.0).unwrap_or(0.0);
            let hi = { let f = file.to_lowercase(); f.contains("-hi.") || f.contains(".hi.") || f.contains("sdh") };
            let attr = json!({ "release": format!("{release} {file} -{group}"), "title": release.trim_end_matches(".srt"), "fps": fps, "hearing_impaired": hi, "download_count": (1.0 - i as f64 / n) * 1000.0 });
            Some((lang, attr, Src::Addon(id, url)))
        })
        .collect()
}

async fn v3_candidates(imdb: &str, season: Option<i64>, episode: Option<i64>) -> Result<Vec<(String, Value, Src)>> {
    let id = match (season, episode) {
        (Some(s), Some(e)) => format!("series/{imdb}:{s}:{e}"),
        _ => format!("movie/{imdb}"),
    };
    let key = format!("v3subs:{id}");
    let v = http::cached_json(&key, 6 * 3600, Req::get(format!("{V3}/subtitles/{}.json", urlencoding::encode(&id).replace("%2F", "/"))).timeout(10).retries(1)).await?;
    Ok(v3_parse(&v))
}

/// opensubtitles.org's language ids (iso 639-2/b, serbian its own "scc")
fn org_code(two: &str) -> Option<&'static str> {
    const B: &[(&str, &str)] = &[
        ("sr", "scc"), ("hr", "hrv"), ("bs", "bos"), ("sl", "slv"), ("mk", "mac"), ("en", "eng"), ("de", "ger"), ("fr", "fre"),
        ("es", "spa"), ("it", "ita"), ("pt", "por"), ("nl", "dut"), ("cs", "cze"), ("sk", "slo"), ("pl", "pol"), ("ru", "rus"),
        ("uk", "ukr"), ("bg", "bul"), ("ro", "rum"), ("hu", "hun"), ("el", "gre"), ("tr", "tur"), ("ar", "ara"), ("he", "heb"),
        ("fa", "per"), ("hi", "hin"), ("ja", "jpn"), ("ko", "kor"), ("zh", "chi"), ("vi", "vie"), ("th", "tha"), ("id", "ind"),
        ("ms", "may"), ("sv", "swe"), ("no", "nor"), ("da", "dan"), ("fi", "fin"), ("et", "est"), ("lv", "lav"), ("lt", "lit"),
        ("sq", "alb"), ("is", "ice"), ("ga", "gle"), ("ca", "cat"), ("eu", "baq"), ("gl", "glg"), ("hy", "arm"), ("ka", "geo"),
        ("bn", "ben"), ("ta", "tam"), ("te", "tel"), ("ur", "urd"), ("ml", "mal"), ("tl", "tgl"), ("sw", "swa"), ("cy", "wel"),
        ("be", "bel"), ("kk", "kaz"), ("mn", "mon"), ("af", "afr"),
    ];
    B.iter().find(|(c, _)| *c == two).map(|(_, b)| *b)
}

/// a download link as plain utf-8 (the api hands out gzip): .../vrf-x/filead/123.gz -> .../vrf-x/subencoding-utf8/file/123
fn org_plain(link: &str) -> Option<String> {
    static LINK: std::sync::LazyLock<regex::Regex> =
        std::sync::LazyLock::new(|| regex::Regex::new(r"^(https://dl\.opensubtitles\.org/[a-z]{2}/download/src-api/vrf-[0-9a-f]+/)(?:sid-[^/]+/)?filead/(\d+)\.gz$").unwrap());
    LINK.captures(link).map(|c| format!("{}subencoding-utf8/file/{}", &c[1], &c[2]))
}

/// "02:29:53" -> seconds
fn hms(s: &str) -> f64 {
    s.split(':').filter_map(|p| p.trim().parse::<f64>().ok()).fold(0.0, |a, p| a * 60.0 + p)
}

fn org_parse(v: &Value, imdb: &str) -> Vec<(String, Value, Src)> {
    let num = imdb.trim_start_matches("tt").trim_start_matches('0');
    let s = |x: &Value, k: &str| x.get(k).and_then(Value::as_str).unwrap_or("").to_owned();
    v.as_array()
        .into_iter()
        .flatten()
        .filter_map(|x| {
            // a hash can belong to another title (a reused rip): only this one's
            let id_movie = s(x, "IDMovieImdb");
            if !id_movie.is_empty() && id_movie.trim_start_matches('0') != num {
                return None;
            }
            let lang = two_letter(&s(x, "ISO639")).or_else(|| two_letter(&s(x, "SubLanguageID")))?;
            let url = org_plain(&s(x, "SubDownloadLink"))?;
            let file = s(x, "SubFileName");
            let release = s(x, "MovieReleaseName");
            let flag = |k: &str| s(x, k) == "1";
            let num = |k: &str| s(x, k).parse::<f64>().unwrap_or(0.0);
            let attr = json!({
                "release": format!("{release} {file}"),
                "title": if release.trim().is_empty() { file.trim_end_matches(".srt").to_owned() } else { release.trim().to_owned() },
                "fps": num("MovieFPS"),
                "download_count": num("SubDownloadsCnt"),
                "hearing_impaired": flag("SubHearingImpaired"),
                "machine_translated": flag("SubAutoTranslation"),
                "from_trusted": flag("SubFromTrusted"),
                "ratings": num("SubRating"),
                "last": hms(&s(x, "SubLastTS")),
                "hash": s(x, "MatchedBy") == "moviehash",
            });
            Some((lang, attr, Src::Org(s(x, "IDSubtitleFile"), url)))
        })
        .collect()
}

/// opensubtitles.org: one ask per language (its search takes one), by imdb id, and by the file's
/// hash when it's known (those are made for these very bytes)
async fn org_candidates(imdb: &str, season: Option<i64>, episode: Option<i64>, langs: &[String], hash: Option<(u64, String)>) -> Vec<(String, Value, Src)> {
    let num: u64 = imdb.trim_start_matches("tt").parse().unwrap_or(0);
    if num == 0 {
        return Vec::new();
    }
    let mut codes: Vec<&str> = langs.iter().filter_map(|l| org_code(l)).collect();
    codes.sort();
    codes.dedup();
    let ask = |path: String, ttl: i64| async move {
        let r = Req::get(format!("{ORG}/search/{path}")).header("User-Agent", agent()).header("X-User-Agent", agent()).timeout(8);
        match http::cached_json(&format!("orgsubs:{path}"), ttl, r).await {
            Ok(v) => v,
            Err(e) => {
                tracing::warn!("opensubtitles.org: {e:#}");
                Value::Null
            }
        }
    };
    // the parts in alphabetical order, the id 7 digits at least: anything else is redirected
    let by_id = codes.iter().map(|c| {
        let path = match (season, episode) {
            (Some(s), Some(e)) => format!("episode-{e}/imdbid-{num:07}/season-{s}/sublanguageid-{c}"),
            _ => format!("imdbid-{num:07}/sublanguageid-{c}"),
        };
        ask(path, 6 * 3600)
    });
    let by_hash = hash.iter().flat_map(|(size, h)| codes.iter().map(move |c| format!("moviebytesize-{size}/moviehash-{h}/sublanguageid-{c}"))).map(|p| ask(p, 24 * 3600));
    let (a, b) = tokio::join!(futures::future::join_all(by_id), futures::future::join_all(by_hash));
    // hash hits first: they keep their flag when the id search finds the same file again
    b.iter().chain(a.iter()).flat_map(|v| org_parse(v, imdb)).collect()
}

/// the subtitle addons the user added (by hand or with an extension) that answer for this title
async fn addon_list(kind: &str, id: &str) -> Vec<crate::stremio::Addon> {
    crate::addons::list()
        .await
        .unwrap_or_default()
        .into_iter()
        .filter(|r| r.enabled)
        .filter_map(|r| r.addon)
        // stremio's own v3 is asked already
        .filter(|a| !a.manifest_url.starts_with(V3) && a.provides("subtitles", kind, id))
        .collect()
}

fn addon_parse(name: &str, v: &[Value]) -> Vec<(String, Value, Src)> {
    let wrapped = json!({ "subtitles": v });
    v3_parse(&wrapped)
        .into_iter()
        .map(|(l, a, src)| match src {
            Src::Addon(id, url) => (l, a, Src::Stremio(name.to_owned(), id, url)),
            other => (l, a, other),
        })
        .collect()
}

/// one addon, asked the way stremio asks it: with the file's name, size and hash when known
async fn addon_candidates(a: crate::stremio::Addon, imdb: String, season: Option<i64>, episode: Option<i64>, rel: Release, hash: Option<(u64, String)>) -> Vec<(String, Value, Src)> {
    let (kind, id) = match (season, episode) {
        (Some(s), Some(e)) => ("series", format!("{imdb}:{s}:{e}")),
        _ => ("movie", imdb.clone()),
    };
    let mut extra: Vec<(&str, String)> = Vec::new();
    if let Some((size, h)) = &hash {
        extra.push(("videoHash", h.clone()));
        extra.push(("videoSize", size.to_string()));
    } else if rel.size > 0 {
        extra.push(("videoSize", rel.size.to_string()));
    }
    if !rel.name.is_empty() {
        extra.push(("filename", rel.name.clone()));
    }
    match crate::stremio::subtitles(&a, kind, &id, &extra).await {
        Ok(list) => {
            // the stremio fields, not the cut-down ones stremio::subtitles keeps
            let raw: Vec<Value> = list.into_iter().map(|s| s.get("raw").cloned().unwrap_or(s)).collect();
            addon_parse(&a.name, &raw)
        }
        Err(e) => {
            tracing::warn!("subtitles from {}: {}", a.name, crate::config::redact(&format!("{e:#}")));
            Vec::new()
        }
    }
}

/// the opensubtitles hash of the playing file: its size plus the first and last 64 kb read as
/// little-endian u64 words. a local file is read; an http link answers two range asks
async fn movie_hash(rel: &Release) -> Option<(u64, String)> {
    const CHUNK: u64 = 65536;
    let url = rel.url.clone()?;
    let sum = |size: u64, head: &[u8], tail: &[u8]| -> Option<(u64, String)> {
        if head.len() as u64 != CHUNK || tail.len() as u64 != CHUNK {
            return None;
        }
        let words = |b: &[u8]| b.as_chunks::<8>().0.iter().map(|w| u64::from_le_bytes(*w)).fold(0u64, u64::wrapping_add);
        Some((size, format!("{:016x}", size.wrapping_add(words(head)).wrapping_add(words(tail)))))
    };
    if url.starts_with("http://") || url.starts_with("https://") {
        let range = |from: u64, to: u64| Req::get(url.clone()).header("Range", &format!("bytes={from}-{to}")).timeout(4);
        let size = rel.size;
        if size < 2 * CHUNK {
            return None;
        }
        let (ra, rb) = (range(0, CHUNK - 1), range(size - CHUNK, size - 1));
        let (a, b) = tokio::join!(http::send(&ra), http::send(&rb));
        let (sa, head) = a.ok()?;
        let (sb, tail) = b.ok()?;
        // a server that ignores ranges sends the whole file: no hash then
        if sa.as_u16() != 206 || sb.as_u16() != 206 {
            return None;
        }
        return sum(size, &head, &tail);
    }
    if crate::shares::is_share(&url) {
        return None;
    }
    tokio::task::spawn_blocking(move || {
        use std::io::{Read, Seek, SeekFrom};
        let mut f = std::fs::File::open(&url).ok()?;
        let size = f.metadata().ok()?.len();
        if size < 2 * CHUNK {
            return None;
        }
        let mut head = vec![0u8; CHUNK as usize];
        let mut tail = vec![0u8; CHUNK as usize];
        f.read_exact(&mut head).ok()?;
        f.seek(SeekFrom::Start(size - CHUNK)).ok()?;
        f.read_exact(&mut tail).ok()?;
        sum(size, &head, &tail)
    })
    .await
    .ok()
    .flatten()
}

/// how much the viewers' earlier picks lift a candidate: made for a group the show liked, from
/// the same source, in the same language
fn liked_bonus(attr: &Value, src: &Src, lang: &str, learn: &SubLearn) -> f64 {
    let name = attr.get("release").and_then(Value::as_str).unwrap_or("");
    // timed by hand with this video group: the viewers' pairing beats a better guess, and its timing comes along
    if learn.tuned.iter().any(|(provider, n, l)| provider == src.provider() && l == lang && crate::matches::same_kind(n, name)) {
        return 100.0;
    }
    let release = name.to_lowercase();
    let hit = learn.liked.iter().any(|(provider, group, l)| provider == src.provider() && l == lang && crate::stremio::real_group(group) && has_word(&release, group));
    if hit { 15.0 } else { 0.0 }
}

/// ranked candidates of one preference set from one source; reported ones never come back, nor
/// their copy on the other source (same release name)
fn ranked(set: &[String], pool: &[(String, Value, Src)], rel: &Release, learn: &SubLearn) -> Vec<Cand> {
    let mut c: Vec<Cand> = set
        .iter()
        .enumerate()
        .flat_map(|(rank, l)| {
            pool.iter().filter(move |(lang, _, src)| lang == l && !learn.bad.contains(&src.key())).map(move |(lang, attr, src)| Cand {
                translated: translated(attr),
                fit: match_score(attr, rel) + liked_bonus(attr, src, lang, learn),
                lang_rank: rank,
                quality: quality(attr),
                src: src.clone(),
                release: attr.get("title").or_else(|| attr.get("release")).and_then(Value::as_str).unwrap_or("").to_owned(),
                lang: lang.clone(),
            })
        })
        .filter(|c: &Cand| c.release.is_empty() || !learn.bad_names.contains(&c.release.to_lowercase()))
        .collect();
    order(&mut c);
    c
}

type Pool = Vec<(String, Value, Src)>;

/// which sources one round asks
#[derive(Clone, Copy)]
struct Ask {
    /// the file's hash and the user's addons (a playing file; not the source list's ranking)
    playing: bool,
    wait: std::time::Duration,
}

/// every source for these language sets, each its own future that gives up after `ask.wait`
async fn sources(imdb: &str, season: Option<i64>, episode: Option<i64>, sets: &[Vec<String>], rel: &Release, ask: Ask) -> Vec<futures::future::BoxFuture<'static, (String, Pool)>> {
    use futures::FutureExt;
    let mut langs: Vec<String> = sets.iter().flatten().cloned().collect();
    langs.sort();
    langs.dedup();
    let mut out: Vec<futures::future::BoxFuture<'static, (String, Pool)>> = Vec::new();
    if langs.is_empty() {
        return out;
    }
    let limit = move |name: &str, f: futures::future::BoxFuture<'static, Pool>| {
        let name = name.to_owned();
        async move {
            match tokio::time::timeout(ask.wait, f).await {
                Ok(p) => (name, p),
                Err(_) => {
                    tracing::info!("subtitles: {name} took over {:.0} s, left out", ask.wait.as_secs_f64());
                    (name, Vec::new())
                }
            }
        }
        .boxed()
    };
    let (imdb, rel) = (imdb.to_owned(), rel.clone());
    // the file's hash: two small range reads, shared by the sources that use it
    let hash = {
        let rel = rel.clone();
        async move {
            if !ask.playing {
                return None;
            }
            tokio::time::timeout(std::time::Duration::from_secs(3), movie_hash(&rel)).await.ok().flatten()
        }
        .boxed()
        .shared()
    };
    if opensubtitles_on().await {
        let (i, codes) = (imdb.clone(), os_codes(&langs));
        out.push(limit("OpenSubtitles", async move {
            os_candidates(&i, season, episode, &codes).await.unwrap_or_else(|e| {
                tracing::warn!("opensubtitles: {e:#}");
                Vec::new()
            })
        }.boxed()));
    }
    {
        let (i, l) = (imdb.clone(), langs.clone());
        out.push(limit("OpenSubtitles.org", async move { org_candidates(&i, season, episode, &l, None).await }.boxed()));
    }
    if ask.playing {
        let (i, l, h) = (imdb.clone(), langs.clone(), hash.clone());
        out.push(limit("OpenSubtitles.org (this file)", async move {
            match h.await {
                Some(h) => org_candidates(&i, season, episode, &l, Some(h)).await.into_iter().filter(|(_, a, _)| a["hash"] == true).collect(),
                None => Vec::new(),
            }
        }.boxed()));
    }
    if crate::titlovi::on() && langs.iter().any(|l| ["sr", "hr", "bs", "sl", "mk", "en"].contains(&l.as_str())) {
        let (i, l, t) = (imdb.clone(), langs.clone(), rel.title.clone());
        out.push(limit("Titlovi.com", async move {
            match crate::titlovi::search(&i, &t, season, episode, &l).await {
                Ok(list) => list.into_iter().map(|(lang, attr, kind, id)| (lang, attr, Src::Titlovi(kind, id))).collect(),
                Err(e) => {
                    tracing::warn!("titlovi.com: {}", crate::config::redact(&format!("{e:#}")));
                    Vec::new()
                }
            }
        }.boxed()));
    }
    {
        let i = imdb.clone();
        out.push(limit("OpenSubtitles v3", async move {
            v3_candidates(&i, season, episode).await.unwrap_or_else(|e| {
                tracing::warn!("opensubtitles v3: {e:#}");
                Vec::new()
            })
        }.boxed()));
    }
    if ask.playing {
        let (kind, id) = match (season, episode) {
            (Some(s), Some(e)) => ("series", format!("{imdb}:{s}:{e}")),
            _ => ("movie", imdb.clone()),
        };
        for a in addon_list(kind, &id).await {
            let (i, r, h, name) = (imdb.clone(), rel.clone(), hash.clone(), a.name.clone());
            out.push(limit(&name, async move {
                // stremio's own asks carry the hash when it's quick; an addon never waits long for it
                let h = tokio::time::timeout(std::time::Duration::from_millis(1200), h).await.ok().flatten();
                addon_candidates(a, i, season, episode, r, h).await
            }.boxed()));
        }
    }
    out
}

/// everything every source has for these sets (each within its limit)
async fn gather(imdb: &str, season: Option<i64>, episode: Option<i64>, sets: &[Vec<String>], rel: &Release, ask: Ask) -> Pool {
    let all = futures::future::join_all(sources(imdb, season, episode, sets, rel, ask).await).await;
    let mut pool = Pool::new();
    for (name, p) in all {
        tracing::debug!("subtitles: {name} {}", p.len());
        pool.extend(p);
    }
    pool
}

/// the candidates of one set, best first, each subtitle once
fn ranked_all(set: &[String], pool: &[(String, Value, Src)], rel: &Release, learn: &SubLearn) -> Vec<Cand> {
    let mut c = ranked(set, pool, rel, learn);
    dedupe(&mut c);
    c
}

/// every external subtitle of the title in the wanted languages (lang, attributes), for ranking
/// releases before one plays. only cached or cheap lookups: no download, no quota
pub async fn pool(imdb: &str, season: Option<i64>, episode: Option<i64>, prefs: &[String], original: Option<&str>) -> Vec<(String, Value)> {
    let sets = ranking::expand(prefs, original);
    let ask = Ask { playing: false, wait: std::time::Duration::from_millis(3500) };
    let p = gather(imdb, season, episode, &sets, &Release::default(), ask).await;
    let wanted = |l: &String| sets.iter().any(|s| s.contains(l));
    p.into_iter().filter(|(l, _, _)| wanted(l)).map(|(l, a, _)| (l, a)).collect()
}

/// (wanted sets with a subtitle made for this release, how many such subtitles). made for it =
/// the release group is in the subtitle's name
pub fn fits(pool: &[(String, Value)], sets: &[Vec<String>], rel: &Release) -> (u8, u8) {
    let hits: Vec<&String> = pool.iter().filter(|(_, a)| match_score(a, rel) >= 20.0).map(|(l, _)| l).collect();
    let covered = sets.iter().filter(|set| hits.iter().any(|l| set.contains(l))).count();
    (covered.min(255) as u8, hits.len().min(255) as u8)
}

fn found(c: &Cand, s: Settled, liked: bool) -> Found {
    // the release it was made for tells two of a language apart
    let title = if c.release.is_empty() { c.src.label() } else { c.release.clone() };
    let src = with_timed(c.src.json(), s.timed);
    Found { path: s.path, lang: c.lang.clone(), title, score: c.fit, key: c.src.key(), provider: c.src.provider().into(), src, liked }
}

/// what one find round hands the player
#[derive(Debug, Clone)]
pub struct Delivery {
    pub found: Vec<Found>,
    /// a better one for a set that already has one: the preference set it is for
    pub upgrade: Option<Vec<String>>,
    /// its first one is for a language the viewer put above every one the file has a track for
    pub outranks: bool,
}

/// how a find round ended
#[derive(Debug, Clone, Default)]
pub struct Outcome {
    /// not one wanted language is there: no track in the file, nothing from any source
    pub none: bool,
}

/// up to `n` of a set's candidates, downloaded, the wrong lengths skipped. the daily quota spent
/// on opensubtitles.com stops its candidates (the free sources go on)
async fn fill(cands: Vec<Cand>, n: usize, rel: &Release, tried: &std::collections::HashSet<String>) -> (Vec<(Cand, Settled)>, Vec<String>, bool) {
    let mut got = Vec::new();
    let mut seen = Vec::new();
    let mut spent = false;
    let mut wrong = 0;
    for c in cands {
        if got.len() >= n || wrong >= 4 {
            break;
        }
        let key = c.src.key();
        if tried.contains(&key) || (spent && c.src.metered()) {
            continue;
        }
        seen.push(key);
        match download(&c.src).await {
            Ok(path) => match settle(path, rel).await {
                Settled { wrong: Some(why), .. } => {
                    tracing::info!("subtitle skipped, {why}: {}", c.release);
                    wrong += 1;
                }
                s => {
                    tracing::info!("subtitle {} from {}, fit {:.0} quality {:.1}: {}", c.lang, c.src.label(), c.fit, c.quality, c.release);
                    got.push((c, s));
                }
            },
            Err(e) => {
                tracing::warn!("subtitle download ({}): {e:#}", c.src.label());
                if c.src.metered() && format!("{e:#}").contains("no download link") {
                    spent = true;
                }
            }
        }
    }
    (got, seen, spent)
}

/// embedded = language tags of the file's own non-forced subtitle tracks (the ones the viewers
/// reported left out). a subtitle liked with this file comes back first, embedded track or not.
/// every source is asked at once; the first pick goes out once all are in or GRACE has passed,
/// later ones only when they fit clearly better than what's on (`tx`)
#[allow(clippy::too_many_arguments)]
pub async fn find_live(
    imdb: &str,
    season: Option<i64>,
    episode: Option<i64>,
    prefs: &[String],
    original: Option<&str>,
    embedded: &[String],
    rel: &Release,
    learn: &SubLearn,
    tx: tokio::sync::mpsc::UnboundedSender<Delivery>,
) -> Result<Outcome> {
    let all_sets = ranking::expand(prefs, original);
    let have: Vec<String> = embedded.iter().filter_map(|t| two_letter(t)).collect();
    let liked: Vec<&crate::matches::Sub> = learn.exact.iter().filter(|s| !s.is_embedded()).collect();
    let missing: Vec<Vec<String>> = all_sets
        .iter()
        .filter(|set| !set.iter().any(|c| have.contains(c)) || liked.iter().any(|s| set.contains(&s.lang)))
        .cloned()
        .collect();
    let embedded_cover = all_sets.len() > missing.len();
    // the first preference the file covers itself: a find for one above it goes on over the file's track
    let cover_at = all_sets.iter().position(|set| set.iter().any(|c| have.contains(c))).unwrap_or(usize::MAX);
    let outranks = |set: &Vec<String>| all_sets.iter().position(|x| x == set).is_some_and(|i| i < cover_at);
    if missing.is_empty() {
        return Ok(Outcome::default());
    }
    let n = missing.len();
    // per set: how many went out, and the best fit of them
    let mut count = vec![0usize; n];
    let mut best = vec![f64::MIN; n];
    let mut tried: std::collections::HashSet<String> = Default::default();
    let mut spent = false;

    let mut first = Vec::new();
    for (i, set) in missing.iter().enumerate() {
        for s in liked.iter().filter(|s| set.contains(&s.lang)) {
            let Some(src) = s.src.as_ref().and_then(Src::from_json) else { continue };
            match download(&src).await {
                Ok(path) => {
                    let c = Cand { translated: false, fit: 100.0, lang_rank: 0, quality: 0.0, src, release: s.name.clone(), lang: s.lang.clone() };
                    tracing::info!("subtitle {} liked with this release: {}", c.lang, c.release);
                    tried.insert(c.src.key());
                    first.push(found(&c, settle(path, rel).await, true));
                    count[i] += 1;
                    best[i] = best[i].max(100.0);
                }
                Err(e) => tracing::warn!("liked subtitle: {e:#}"),
            }
        }
    }
    if !first.is_empty() {
        let _ = tx.send(Delivery { found: first, upgrade: None, outranks: false });
    }

    let start = tokio::time::Instant::now();
    let ask = Ask { playing: true, wait: SOURCE_WAIT };
    let mut pending: futures::stream::FuturesUnordered<_> = sources(imdb, season, episode, &missing, rel, ask).await.into_iter().collect();
    let mut pool = Pool::new();
    let mut fresh = false;
    loop {
        let done = pending.is_empty();
        if fresh && (done || start.elapsed() >= GRACE) {
            fresh = false;
            // every set at once: their languages don't overlap, so neither do their downloads
            let jobs = missing.iter().enumerate().filter_map(|(i, set)| {
                let mut cands: Vec<Cand> = ranked_all(set, &pool, rel, learn).into_iter().filter(|c| !tried.contains(&c.src.key()) && !(spent && c.src.metered())).collect();
                // a length that can't be this file's is known before the download (opensubtitles.org)
                cands.retain(|c| length_off(pool.iter().find(|p| p.2 == c.src).and_then(|p| p.1.get("last")).and_then(Value::as_f64).unwrap_or(0.0), rel.duration).is_none());
                if count[i] == 0 {
                    (!cands.is_empty()).then_some((i, cands, PER_LANGUAGE, false))
                } else {
                    let top = cands.into_iter().next()?;
                    (top.fit >= best[i] + UPGRADE_BY).then(|| (i, vec![top], 1, true))
                }
            });
            let jobs: Vec<_> = jobs.collect();
            let tried_now = tried.clone();
            let results = futures::future::join_all(jobs.into_iter().map(|(i, cands, k, upgrade)| {
                let tried = &tried_now;
                async move { (i, upgrade, fill(cands, k, rel, tried).await) }
            }))
            .await;
            let mut fresh_first = Vec::new();
            let mut lead = false;
            for (i, upgrade, (got, seen, sp)) in results {
                tried.extend(seen);
                spent |= sp;
                if got.is_empty() {
                    continue;
                }
                let top = got.iter().map(|(c, _)| c.fit).fold(f64::MIN, f64::max);
                let out: Vec<Found> = got.into_iter().map(|(c, s)| found(&c, s, false)).collect();
                count[i] += out.len();
                best[i] = best[i].max(top);
                if upgrade {
                    tracing::info!("subtitles: a better fit for {:?} came in ({top:.0})", missing[i]);
                    let _ = tx.send(Delivery { found: out, upgrade: Some(missing[i].clone()), outranks: false });
                } else {
                    if fresh_first.is_empty() {
                        lead = outranks(&missing[i]);
                    }
                    fresh_first.extend(out);
                }
            }
            if !fresh_first.is_empty() {
                let _ = tx.send(Delivery { found: fresh_first, upgrade: None, outranks: lead });
            }
        }
        if done {
            break;
        }
        // the next source, or the end of the grace time for the first pick
        let grace = start + GRACE;
        tokio::select! {
            r = pending.next() => {
                if let Some((name, p)) = r {
                    tracing::info!("subtitles: {name} answered {} in {} ms", p.len(), start.elapsed().as_millis());
                    fresh |= !p.is_empty();
                    pool.extend(p);
                }
            }
            _ = tokio::time::sleep_until(grace), if start.elapsed() < GRACE && !pool.is_empty() => { fresh = true; }
        }
        if pending.is_empty() {
            fresh = true;
        }
    }
    Ok(Outcome { none: !embedded_cover && count.iter().all(|c| *c == 0) })
}

/// find_live, all at once (the picker's search, tests)
#[allow(clippy::too_many_arguments)]
pub async fn find(
    imdb: &str,
    season: Option<i64>,
    episode: Option<i64>,
    prefs: &[String],
    original: Option<&str>,
    embedded: &[String],
    rel: &Release,
    learn: &SubLearn,
) -> Result<Vec<Found>> {
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
    find_live(imdb, season, episode, prefs, original, embedded, rel, learn, tx).await?;
    let mut out = Vec::new();
    while let Ok(d) = rx.try_recv() {
        out.extend(d.found);
    }
    Ok(out)
}

/// one line of the "all subtitles" list
#[derive(Debug, Clone, Serialize)]
pub struct Listed {
    pub key: String,
    pub lang: String,
    pub title: String,
    pub provider: String,
    /// the release group it was made for (from its name)
    pub made: Option<String>,
    /// made for this release (or one cut the same way)
    pub fit: bool,
    pub hi: bool,
    /// real counts only (opensubtitles); v3 just orders them
    pub downloads: Option<i64>,
    pub translated: bool,
}

// the last list shown, so a pick can fetch its line
static LISTED: std::sync::LazyLock<std::sync::Mutex<Vec<Cand>>> = std::sync::LazyLock::new(Default::default);

/// every subtitle found for the title in any language (the searches that are per language only
/// ask for the wanted ones), best first in each language. nothing downloaded
pub async fn everything(imdb: &str, season: Option<i64>, episode: Option<i64>, wanted: &[String], rel: &Release, learn: &SubLearn) -> Vec<Listed> {
    let pool = gather(imdb, season, episode, &[wanted.to_vec()], rel, Ask { playing: true, wait: SOURCE_WAIT }).await;
    let mut langs: Vec<String> = pool.iter().map(|(l, _, _)| l.clone()).filter(|l| !l.is_empty()).collect();
    langs.sort();
    langs.dedup();
    let mut all: Vec<Cand> = Vec::new();
    for l in &langs {
        let mut c = ranked_all(std::slice::from_ref(l), &pool, rel, learn);
        c.truncate(40);
        all.extend(c);
    }
    let attrs: std::collections::HashMap<String, &Value> = pool.iter().map(|(_, a, src)| (src.key(), a)).collect();
    let out = all
        .iter()
        .map(|c| {
            let a = attrs.get(&c.src.key()).copied().cloned().unwrap_or(Value::Null);
            let counted = matches!(c.src, Src::OpenSubtitles(_) | Src::Org(..));
            Listed {
                key: c.src.key(),
                lang: c.lang.clone(),
                title: c.release.clone(),
                provider: c.src.label(),
                made: crate::matches::sub_group_name(&c.release),
                fit: match_score(&a, rel) >= 20.0,
                hi: a.get("hearing_impaired").and_then(Value::as_bool).unwrap_or(false),
                downloads: if counted { a.get("download_count").and_then(Value::as_f64).map(|d| d as i64) } else { None },
                translated: c.translated,
            }
        })
        .collect();
    *LISTED.lock().unwrap() = all;
    out
}

/// a line of the last list, downloaded (put on the video's times, never refused: the viewer chose it)
pub async fn fetch_listed(key: &str, rel: &Release) -> Result<Found> {
    let c = LISTED.lock().unwrap().iter().find(|c| c.src.key() == key).cloned().context("that subtitle isn't in the list any more")?;
    let path = download(&c.src).await?;
    Ok(found(&c, settle(path, rel).await, false))
}

/// "try other subtitles": the next candidate of a language set past the ones already tried,
/// ranked like find() across every source. (the subtitle, how many are left after it)
#[allow(clippy::too_many_arguments)]
pub async fn next(
    imdb: &str,
    season: Option<i64>,
    episode: Option<i64>,
    set: &[String],
    rel: &Release,
    learn: &SubLearn,
    skip: &std::collections::HashSet<String>,
    skip_names: &std::collections::HashSet<String>,
) -> Result<(Option<Found>, usize)> {
    let pool = gather(imdb, season, episode, &[set.to_vec()], rel, Ask { playing: true, wait: SOURCE_WAIT }).await;
    let mut all = ranked_all(set, &pool, rel, learn);
    // made for a release already ruled out: mostly the same file from the other source
    all.retain(|c| !skip.contains(&c.src.key()) && (c.release.is_empty() || !skip_names.contains(&c.release.to_lowercase())));
    // a few of the wrong length at most: every download may count against a daily quota
    let mut wrong = 0;
    for (i, c) in all.iter().enumerate() {
        match download(&c.src).await {
            Ok(path) => {
                let s = settle(path, rel).await;
                match &s.wrong {
                    Some(why) if wrong < 3 => {
                        tracing::info!("subtitle skipped, {why}: {}", c.release);
                        wrong += 1;
                    }
                    _ => return Ok((Some(found(c, s, false)), all.len() - i - 1)),
                }
            }
            Err(e) => tracing::warn!("subtitle download: {e:#}"),
        }
    }
    Ok((None, 0))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn spaced_tags_are_closed_up() {
        assert_eq!(tidy("1\n00:00:01,000 --> 00:00:02,000\n< i >Engines.< / i >\n"), "1\n00:00:01,000 --> 00:00:02,000\n<i>Engines.</i>\n");
        assert_eq!(tidy("< I >Hi</i> <b>x< /B>"), "<i>Hi</i> <b>x</b>");
        assert_eq!(tidy("a < b and c > d"), "a < b and c > d");
        // a closing tag with nothing open in its cue goes; the next cue starts fresh
        assert_eq!(tidy("2\r\nI have started the main engines. </i>\r\n\r\n3\r\n<i>Four</i>"),
                   "2\r\nI have started the main engines. \r\n\r\n3\r\n<i>Four</i>");
    }

    #[test]
    fn imported_files_read_right() {
        assert_eq!(CP1250.chars().count(), 128);
        assert_eq!(CP1251.chars().count(), 128);
        // "čćžšđ" in 1250, a word of cyrillic in 1251
        assert_eq!(decode(b"1\n00:00:01,000\nrecenica \xe8\xe6\x9e\x9a\xf0").unwrap(), "1\n00:00:01,000\nrecenica čćžšđ");
        assert_eq!(decode(b"\xf1\xf0\xef\xf1\xea\xe8 \xf2\xe5\xea\xf1\xf2").unwrap(), "српски текст");
        assert_eq!(decode("već utf-8".as_bytes()).unwrap(), "već utf-8");
        assert_eq!(decode(b"\xef\xbb\xbfbom").unwrap(), "bom");
        assert_eq!(decode(b"\xff\xfea\0b\0").unwrap(), "ab");
        assert!(decode(b"\0\x01binary").is_none());
        // double encoded utf-8 goes back; real latin-1 text and real utf-8 stay
        assert_eq!(decode("â™ª Is finding a good way â™ª".as_bytes()).unwrap(), "♪ Is finding a good way ♪");
        assert_eq!(decode("reÄ‡enica Å¡ta".as_bytes()).unwrap(), "rećenica šta");
        assert_eq!(decode("Ã‰tÃ© dÃ©jÃ\u{a0}".as_bytes()).unwrap(), "Été déjà");
        assert_eq!(decode("crème brûlée".as_bytes()).unwrap(), "crème brûlée");
        assert_eq!(decode("Ã and ♪ together".as_bytes()).unwrap(), "Ã and ♪ together");
    }

    #[test]
    fn imported_language_comes_from_the_name() {
        assert_eq!(crate::beside::named("Movie.2019.1080p.sr.srt"), "sr");
        assert_eq!(crate::beside::named("Movie.2019.eng.forced.srt"), "en");
        assert_eq!(crate::beside::named("Movie-sr-Latn.ass"), "sr");
        assert_eq!(crate::beside::named("Film [Hrvatski].srt"), "hr");
        assert_eq!(crate::beside::named("Movie.2019.1080p.WEB-DL.srt"), "");
    }

    fn cand(attr: Value, rank: usize, lang: &str, rel: &Release) -> Cand {
        Cand { translated: translated(&attr), fit: match_score(&attr, rel), lang_rank: rank, quality: quality(&attr), src: Src::OpenSubtitles(0), release: String::new(), lang: lang.into() }
    }

    #[test]
    fn best_fit_first_then_language() {
        let rel = Release { name: "Show.S01E02.1080p.WEB-DL.H.264-GRP".into(), group: Some("GRP".into()), resolution: 1080, codec: Some("AVC".into()), fps: 23.976, ..Default::default() };
        let fit = json!({ "release": "Show.S01E02.1080p.WEB-DL.H.264-GRP", "fps": 23.976, "download_count": 300 });
        let mt = json!({ "release": "Show.S01E02.1080p.WEB-DL.H.264-GRP", "fps": 23.976, "machine_translated": true, "download_count": 9000 });
        let other = json!({ "release": "Show.S01E02.720p.HDTV.x264-OLD", "download_count": 9000, "ratings": 9 });
        // croatian for this release beats a popular serbian one for another release
        let mut c = vec![cand(other.clone(), 0, "sr", &rel), cand(mt, 0, "sr", &rel), cand(fit.clone(), 2, "hr", &rel)];
        order(&mut c);
        assert_eq!(c.iter().map(|x| x.lang.as_str()).collect::<Vec<_>>(), ["hr", "sr", "sr"]);
        assert!(c[2].translated);
        // the same fit: serbian, then bosnian, then croatian
        let mut c = vec![cand(fit.clone(), 2, "hr", &rel), cand(fit.clone(), 0, "sr", &rel), cand(fit, 1, "bs", &rel)];
        order(&mut c);
        assert_eq!(c.iter().map(|x| x.lang.as_str()).collect::<Vec<_>>(), ["sr", "bs", "hr"]);
        assert_eq!(two_letter("srp").as_deref(), Some("sr"));
        assert_eq!(two_letter("eng").as_deref(), Some("en"));
        assert_eq!(two_letter("en-US").as_deref(), Some("en"));
        assert_eq!(two_letter("es-419").as_deref(), Some("es"));
    }

    #[test]
    fn the_exact_release_beats_its_group() {
        let rel = Release { name: "Show.S01E02.1080p.WEB-DL.H.264-GRP.mkv".into(), group: Some("GRP".into()), resolution: 1080, codec: Some("AVC".into()), fps: 23.976, ..Default::default() };
        let exact = json!({ "release": "show s01e02 1080p web-dl h 264-grp" });
        let group = json!({ "release": "Show.S01E02.1080p.WEB.H264-GRP", "fps": 23.976 });
        assert!(match_score(&exact, &rel) > match_score(&group, &rel));
        assert!(!same_name("Show.S01E02.720p.HDTV-GRP", &rel.name));
    }

    #[test]
    fn fits_by_release_group() {
        let rel = Release { name: "Show.S01E02.1080p.WEB-DL.H.264-GRP".into(), group: Some("GRP".into()), resolution: 1080, codec: Some("AVC".into()), fps: 0.0, ..Default::default() };
        let pool = vec![
            ("en".to_owned(), json!({ "release": "Show.S01E02.1080p.WEB-DL.H.264-GRP" })),
            ("en".to_owned(), json!({ "release": "Show.S01E02.WEB.h264-GRP" })),
            ("hr".to_owned(), json!({ "release": "Show.S01E02.1080p.WEB-DL.H.264-GRP" })),
            ("sr".to_owned(), json!({ "release": "Show.S01E02.1080p.WEB.H264-OTHER" })),
        ];
        let sets = vec![vec!["en".to_owned()], vec!["sr".to_owned(), "bs".to_owned(), "hr".to_owned()], vec!["de".to_owned()]];
        assert_eq!(fits(&pool, &sets, &rel), (2, 3));
        let other = Release { name: "Show.S01E02.2160p.WEB.H265-ZZZ".into(), group: Some("ZZZ".into()), resolution: 2160, ..Default::default() };
        assert_eq!(fits(&pool, &sets, &other), (0, 0));
    }

    #[test]
    fn subtitle_length_against_the_file() {
        assert_eq!(last_cue("1\n00:00:01,000 --> 00:00:02,500\nhi\n\n2\n00:52:10,250 --> 00:52:12,000\nbye\n"), 3132.0);
        assert_eq!(last_cue("Dialogue: 0,0:01:02.03,0:44:04.50,Default,,0,0,0,,x"), 2644.5);
        let dir = std::env::temp_dir().join(format!("noonix-len-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let file = |name: &str, end: &str| {
            let p = dir.join(name);
            std::fs::write(&p, format!("1\n00:00:05,000 --> {end}\nx\n")).unwrap();
            p.to_string_lossy().into_owned()
        };
        let rel = Release { duration: 3216.0, ..Default::default() };
        assert!(wrong_length(&file("ok.srt", "00:52:40,000"), &rel).is_none());
        // an extended cut, and one that stops halfway
        assert!(wrong_length(&file("long.srt", "01:01:00,000"), &rel).is_some());
        assert!(wrong_length(&file("short.srt", "00:30:00,000"), &rel).is_some());
        // unknown duration: no opinion
        assert!(wrong_length(&file("any.srt", "01:30:00,000"), &Release::default()).is_none());
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn fit_weights() {
        let rel = Release { name: "Show.S01E02.2160p.WEB-DL.DDP5.1.DV.H.265-GRP".into(), group: Some("GRP".into()), resolution: 2160, codec: Some("HEVC".into()), fps: 23.976, ..Default::default() };
        let score = |release: &str, fps: f64| match_score(&json!({ "release": release, "fps": fps }), &rel);
        // group 20 + fps 8 + resolution 5 + codec 3 + web 4
        assert_eq!(score("Show.S01E02.2160p.WEB-DL.H.265-GRP", 23.976), 40.0);
        // another web group at the same fps still times well
        assert_eq!(score("Show.S01E02.1080p.WEB-DL.x264-ZZZ", 23.976), 12.0);
        // a bluray at 25 fps goes behind one that says nothing
        assert_eq!(score("Show.S01E02.1080p.BluRay.x264-DEMAND", 25.0), -6.0);
        assert_eq!(score("Show.S01E02.1080p.BluRay.x264-DEMAND", 0.0), 0.0);
        assert!(translated(&json!({ "ai_translated": true })) && !translated(&json!({})));
    }

    #[test]
    fn a_subtitle_of_another_episode_or_order_goes_last() {
        let ident = crate::ident::Ident {
            titles: vec!["The Amazing World of Gumball".into()],
            year: Some(2011),
            episode: Some("The Third".into()),
            others: vec!["The DVD".into(), "The Responsible".into(), "The Debt".into(), "The End".into()],
            ..Default::default()
        };
        let rel = Release { name: "The.Amazing.World.of.Gumball.S01E03.The.Third.1080p.AMZN.WEB-DL.mkv".into(), group: Some("DL".into()), resolution: 1080, ident: ident.into(), ..Default::default() };
        let score = |release: &str| match_score(&json!({ "release": release }), &rel);
        // "DL" is no group, and isn't in "MNKYDDL" either
        assert_eq!(score("The Amazing World of Gumball S01E03 1080p H265-MNKYDDL"), 5.0);
        assert!(score("The.Amazing.World.of.Gumball.S01E03.The.End.WEB-DL") <= -30.0);
        assert!(score("The.Amazing.World.of.Gumball.S01E03-E04.WEB-DL") < 0.0);
        assert!(score("The.Amazing.World.of.Gumball.S01E02.The.Third.WEB-DL") > 0.0);
        assert!(has_word("show.web.h264-grp", "grp") && !has_word("show-mnkyddl", "dl"));
    }

    #[test]
    fn v3_answers() {
        // the shape opensubtitles-v3.strem.io returns (euphoria s03e04, trimmed)
        let v = json!({ "subtitles": [
            { "id": "1", "url": "https://subs5.strem.io/a", "lang": "eng", "subtitleFileName": "Euphoria.US.S03E04.720p.HDTV.x264-OLD.srt", "movieReleaseName": "Euphoria.US.S03E04.720p.HDTV.x264-OLD", "fpsMilli": 25000 },
            { "id": "2", "url": "https://subs5.strem.io/b", "lang": "eng", "subtitleFileName": "Euphoria.US.S03E04.2160p.WEB-DL.H.265-GRP.srt", "movieReleaseName": "Euphoria.US.S03E04.2160p.WEB-DL.H.265-GRP", "fpsMilli": 23976 },
            { "id": "3", "url": "https://subs5.strem.io/c", "lang": "hrv", "subtitleFileName": "Euphoria.S03E04.WEB.srt", "movieReleaseName": "", "fpsMilli": 23976 },
            { "id": "4", "url": "https://subs5.strem.io/d", "lang": "pob", "subtitleFileName": "x.srt" },
            { "id": "5", "lang": "srp" },
        ] });
        let pool = v3_parse(&v);
        // no url: dropped; brazilian portuguese has no 2-letter match in our list: dropped
        assert_eq!(pool.iter().map(|p| p.0.as_str()).collect::<Vec<_>>(), ["en", "en", "hr"]);
        assert_eq!(pool[2].2, Src::Addon("3".into(), "https://subs5.strem.io/c".into()));
        let rel = Release { name: "Euphoria.US.S03E04.2160p.WEB-DL.DDP5.1.H.265-GRP".into(), group: Some("GRP".into()), resolution: 2160, codec: Some("HEVC".into()), fps: 23.976, ..Default::default() };
        // the one made for this release wins over the addon's first pick
        let en = ranked(&["en".to_owned()], &pool, &rel, &SubLearn::default());
        assert_eq!(en[0].src, Src::Addon("2".into(), "https://subs5.strem.io/b".into()));
        assert_eq!(en[0].release, "Euphoria.US.S03E04.2160p.WEB-DL.H.265-GRP");
        // balkan set: croatian is all there is
        let b = ranked(&["sr".to_owned(), "bs".to_owned(), "hr".to_owned()], &pool, &rel, &SubLearn::default());
        assert_eq!((b.len(), b[0].lang.as_str(), b[0].lang_rank), (1, "hr", 2));
    }

    #[test]
    fn viewers_picks_steer_the_subtitles() {
        let rel = Release { name: "Euphoria.US.S01E02.1080p.WEB.H264-OTHER".into(), group: Some("OTHER".into()), resolution: 1080, codec: Some("AVC".into()), fps: 23.976, ..Default::default() };
        let pool = vec![
            ("en".to_owned(), json!({ "release": "Euphoria.US.S01E02.1080p.WEB.H264-POPULAR", "download_count": 9000 }), Src::Addon("1".into(), "u1".into())),
            ("en".to_owned(), json!({ "release": "Euphoria.US.S01E02.720p.HDTV.x264-OLD", "download_count": 50 }), Src::Addon("2".into(), "u2".into())),
            ("en".to_owned(), json!({ "release": "Euphoria.US.S01E02.1080p.WEB.H264-BAD", "download_count": 9999 }), Src::Addon("3".into(), "u3".into())),
        ];
        let en = ["en".to_owned()];
        // nothing learned: the popular ones (popularity caps, so the addon's order breaks the tie)
        assert_eq!(ranked(&en, &pool, &rel, &SubLearn::default())[0].src, Src::Addon("1".into(), "u1".into()));
        // the show liked v3 subtitles made for OLD, and one here was reported
        let learn = SubLearn {
            liked: vec![("v3".into(), "old".into(), "en".into())],
            bad: [Src::Addon("3".into(), "u3".into()).key()].into_iter().collect(),
            ..Default::default()
        };
        let r = ranked(&en, &pool, &rel, &learn);
        assert_eq!(r.len(), 2);
        // the reported one's copy on the other source goes too
        let copy = SubLearn { bad_names: ["euphoria.us.s01e02.1080p.web.h264-popular".to_owned()].into_iter().collect(), ..Default::default() };
        assert!(ranked(&en, &pool, &rel, &copy).iter().all(|c| c.src != Src::Addon("1".into(), "u1".into())));
        assert_eq!(r[0].src, Src::Addon("2".into(), "u2".into()));
        // the same liked group from another source or language doesn't count
        let learn = SubLearn { liked: vec![("opensubtitles".into(), "old".into(), "en".into()), ("v3".into(), "old".into(), "sr".into())], ..Default::default() };
        assert_eq!(ranked(&en, &pool, &rel, &learn)[0].src, Src::Addon("1".into(), "u1".into()));
        // timed by hand with this video group: its kind wins over the exact group's subtitle
        let mut pool2 = pool.clone();
        pool2.push(("en".to_owned(), json!({ "release": "Euphoria.US.S01E02.1080p.WEB.H264-OTHER", "download_count": 9000 }), Src::Addon("4".into(), "u4".into())));
        let tuned = SubLearn { tuned: vec![("v3".into(), "Euphoria.US.S01E01.720p.HDTV.x264-OLD".into(), "en".into())], ..Default::default() };
        assert_eq!(ranked(&en, &pool2, &rel, &SubLearn::default())[0].src, Src::Addon("4".into(), "u4".into()));
        assert_eq!(ranked(&en, &pool2, &rel, &tuned)[0].src, Src::Addon("2".into(), "u2".into()));
        // identity round trip
        for src in [Src::OpenSubtitles(42), Src::Addon("a/b.c".into(), "https://x".into())] {
            assert_eq!(Src::from_json(&src.json()), Some(src.clone()));
        }
        assert_eq!(Src::Addon("a/b.c".into(), "u".into()).key(), "ext:v3-a_b_c.srt");
    }

    #[test]
    fn org_answers() {
        // the shape rest.opensubtitles.org returns (harry potter 1, trimmed)
        let v = json!([
            { "IDSubtitleFile": "1961541744", "ISO639": "sr", "SubLanguageID": "scc", "IDMovieImdb": "241527", "MatchedBy": "imdbid",
              "SubFileName": "Hari Poter i Kamen Mudrosti.srt", "MovieReleaseName": "1080p.BluRay.EXTENDED [YTS.MX]",
              "SubDownloadLink": "https://dl.opensubtitles.org/en/download/src-api/vrf-19ac0c53/filead/1961541744.gz",
              "SubDownloadsCnt": "1733", "MovieFPS": "23.976", "SubHearingImpaired": "0", "SubAutoTranslation": "0", "SubLastTS": "02:29:53" },
            { "IDSubtitleFile": "2", "ISO639": "hr", "SubLanguageID": "hrv", "IDMovieImdb": "295297", "MatchedBy": "moviehash",
              "SubDownloadLink": "https://dl.opensubtitles.org/en/download/src-api/vrf-aa/filead/2.gz" },
            { "IDSubtitleFile": "3", "ISO639": "en", "SubLanguageID": "eng", "IDMovieImdb": "0241527", "MatchedBy": "moviehash",
              "SubDownloadLink": "https://dl.opensubtitles.org/en/download/src-api/vrf-bb/sid-x/filead/3.gz", "SubHearingImpaired": "1" },
        ]);
        let p = org_parse(&v, "tt0241527");
        // another title's hash hit is dropped
        assert_eq!(p.iter().map(|x| x.0.as_str()).collect::<Vec<_>>(), ["sr", "en"]);
        assert_eq!(p[0].2, Src::Org("1961541744".into(), "https://dl.opensubtitles.org/en/download/src-api/vrf-19ac0c53/subencoding-utf8/file/1961541744".into()));
        assert_eq!(p[0].1["last"], 8993.0);
        assert_eq!(p[0].1["download_count"], 1733.0);
        assert_eq!((p[1].1["hash"].as_bool(), p[1].1["hearing_impaired"].as_bool()), (Some(true), Some(true)));
        assert_eq!(p[1].2, Src::Org("3".into(), "https://dl.opensubtitles.org/en/download/src-api/vrf-bb/subencoding-utf8/file/3".into()));
        assert_eq!(org_code("sr"), Some("scc"));
        assert_eq!(org_code("de"), Some("ger"));
        // the hash beats every name match
        let rel = Release { name: "x.mkv".into(), ..Default::default() };
        assert!(match_score(&p[1].1, &rel) >= 60.0);
        for src in [Src::Org("9".into(), "https://u".into()), Src::Stremio("Subs".into(), "1".into(), "https://u".into())] {
            assert_eq!(Src::from_json(&src.json()), Some(src.clone()));
        }
    }

    #[test]
    fn ads_go_and_the_rest_stays() {
        let t = "1\n00:00:06,000 --> 00:00:12,074\nWatch Online Movies and Series for FREE\nwww.osdb.link/lm\n\n2\n00:00:21,245 --> 00:00:23,545\nŠimširova ulica.\n";
        assert_eq!(strip_ads(t), "2\n00:00:21,245 --> 00:00:23,545\nŠimširova ulica.\n");
        let vtt = "WEBVTT\n\nheader\n00:00:01.000 --> 00:00:06.000\n>>OpenSubtitles v3+ v0.0.4<<\n\n1\n00:00:21.245 --> 00:00:23.545\nhi\n";
        assert_eq!(strip_ads(vtt), "WEBVTT\n\n1\n00:00:21.245 --> 00:00:23.545\nhi\n");
        assert_eq!(kind_of(vtt), "vtt");
        assert_eq!(kind_of("\u{feff}1\n00:00:01,000"), "srt");
        let plain = "1\n00:00:01,000 --> 00:00:02,000\nno ads\n";
        assert_eq!(strip_ads(plain), plain);
    }

    #[test]
    fn the_files_own_hash() {
        // the reference file of the hash's docs is 12 909 756 bytes; here: a known pattern
        let dir = std::env::temp_dir().join(format!("noonix-hash-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let p = dir.join("v.bin");
        let bytes: Vec<u8> = (0..200_000u32).map(|i| (i % 251) as u8).collect();
        std::fs::write(&p, &bytes).unwrap();
        let words = |b: &[u8]| b.as_chunks::<8>().0.iter().map(|w| u64::from_le_bytes(*w)).fold(0u64, u64::wrapping_add);
        let want = 200_000u64.wrapping_add(words(&bytes[..65536])).wrapping_add(words(&bytes[200_000 - 65536..]));
        let rel = Release { url: Some(p.to_string_lossy().into_owned()), ..Default::default() };
        let got = crate::app::RUNTIME.block_on(movie_hash(&rel)).unwrap();
        assert_eq!(got, (200_000, format!("{want:016x}")));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn one_subtitle_once_across_sources() {
        let mk = |src: Src, release: &str| Cand { translated: false, fit: 0.0, lang_rank: 0, quality: 0.0, src, release: release.into(), lang: "sr".into() };
        let mut c = vec![
            mk(Src::Org("1".into(), "u".into()), "A.720p-GRP"),
            mk(Src::Org("2".into(), "v".into()), "A.720p-GRP"),
            mk(Src::Addon("9".into(), "w".into()), "a.720p-grp"),
            mk(Src::Addon("8".into(), "x".into()), "B.1080p"),
        ];
        dedupe(&mut c);
        // two uploads on one source stay, the other source's copy goes
        assert_eq!(c.iter().map(|x| x.src.key()).collect::<Vec<_>>(), ["ext:org-1.srt", "ext:org-2.srt", "ext:v3-8.srt"]);
    }

    /// live: XDG_* pointing at scratch dirs, then cargo test -- --ignored hp1_live
    #[test]
    #[ignore]
    fn hp1_live() {
        // the title that had no serbian (v3 alone has 13 subtitles for it, none sr/hr/bs/en)
        let rel = Release { name: "Harry.Potter.and.the.Sorcerers.Stone.2001.EXTENDED.1080p.BluRay.x264-SPARKS".into(), group: Some("SPARKS".into()), resolution: 1080, codec: Some("AVC".into()), fps: 23.976, duration: 9180.0, ..Default::default() };
        let t = std::time::Instant::now();
        let found = crate::app::RUNTIME.block_on(find("tt0241527", None, None, &["balkan".into(), "en".into()], None, &[], &rel, &SubLearn::default())).unwrap();
        eprintln!("{} found in {} ms", found.len(), t.elapsed().as_millis());
        for f in &found {
            eprintln!("{} {:.0} [{}] {} {}", f.lang, f.score, f.provider, f.title, f.path);
            let text = std::fs::read_to_string(&f.path).unwrap();
            assert!(text.len() > 1000 && !text.to_lowercase().contains("osdb.link"));
        }
        assert!(found.iter().any(|f| ["sr", "hr", "bs"].contains(&f.lang.as_str())));
        assert!(found.iter().any(|f| f.lang == "en"));
    }

    /// live: XDG_* pointing at scratch dirs, then cargo test -- --ignored v3_live
    #[test]
    #[ignore]
    fn v3_live() {
        let rel = Release { name: "Euphoria.US.S03E04.2160p.WEB-DL.DDP5.1.H.265-GRP".into(), group: Some("GRP".into()), resolution: 2160, codec: Some("HEVC".into()), fps: 23.976, ..Default::default() };
        let found = crate::app::RUNTIME.block_on(find("tt8772296", Some(3), Some(4), &["en".into(), "balkan".into()], None, &[], &rel, &SubLearn::default())).unwrap();
        for f in &found {
            eprintln!("{} {:.0} {} {}", f.lang, f.score, f.title, f.path);
            assert!(std::fs::metadata(&f.path).unwrap().len() > 1000);
        }
        assert!(found.iter().any(|f| f.lang == "en"));
        assert!(found.iter().any(|f| ["sr", "hr", "bs"].contains(&f.lang.as_str())));
    }

    /// live: XDG_* pointing at scratch dirs, then cargo test -- --ignored addon_live.
    /// a subtitle addon added by an http address (v3's real answer, served from here) is
    /// listed for the title, asked the way stremio asks, and its subtitle downloads
    #[test]
    #[ignore]
    fn addon_live() {
        crate::app::RUNTIME.block_on(async {
            let (_, answer) = http::send(&Req::get(format!("{V3}/subtitles/movie/tt0241527.json")).timeout(10)).await.unwrap();
            let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
            let port = listener.local_addr().unwrap().port();
            let asked = std::sync::Arc::new(std::sync::Mutex::new(Vec::<String>::new()));
            let seen = asked.clone();
            tokio::spawn(async move {
                use tokio::io::{AsyncReadExt, AsyncWriteExt};
                loop {
                    let (mut sock, _) = listener.accept().await.unwrap();
                    let mut buf = vec![0u8; 8192];
                    let n = sock.read(&mut buf).await.unwrap_or(0);
                    let path = String::from_utf8_lossy(&buf[..n]).split_whitespace().nth(1).unwrap_or("").to_owned();
                    seen.lock().unwrap().push(path.clone());
                    let body: Vec<u8> = if path == "/manifest.json" {
                        json!({ "id": "test.local.subs", "name": "Local subs", "version": "1.0.0", "resources": ["subtitles"],
                                "types": ["movie", "series"], "idPrefixes": ["tt"], "catalogs": [] }).to_string().into_bytes()
                    } else if path.starts_with("/subtitles/movie/tt0241527") {
                        answer.to_vec()
                    } else {
                        b"{\"subtitles\":[]}".to_vec()
                    };
                    let head = format!("HTTP/1.1 200 OK\r\ncontent-type: application/json\r\ncontent-length: {}\r\nconnection: close\r\n\r\n", body.len());
                    let _ = sock.write_all(head.as_bytes()).await;
                    let _ = sock.write_all(&body).await;
                }
            });
            let row = crate::addons::add(&format!("http://127.0.0.1:{port}/manifest.json")).await.unwrap();
            let listed = addon_list("movie", "tt0241527").await;
            let a = listed.into_iter().find(|a| a.manifest_url.contains(&format!(":{port}/"))).expect("the added addon answers for the title");
            let rel = Release { name: "Harry.Potter.and.the.Sorcerers.Stone.2001.1080p.BluRay.x264-SPARKS".into(), size: 9_000_000_000, ..Default::default() };
            let found = addon_candidates(a, "tt0241527".into(), None, None, rel, None).await;
            eprintln!("{} from the addon; asked {:?}", found.len(), asked.lock().unwrap());
            assert!(!found.is_empty());
            assert!(asked.lock().unwrap().iter().any(|p| p.contains("filename=Harry.Potter") && p.contains("videoSize=9000000000")));
            let (lang, _, src) = &found[0];
            assert!(matches!(src, Src::Stremio(n, ..) if n.starts_with("Local subs")));
            let path = download(src).await.unwrap();
            eprintln!("{lang} -> {path}");
            assert!(std::fs::metadata(&path).unwrap().len() > 1000);
            crate::addons::remove(row.id).await.unwrap();
        });
    }
}
