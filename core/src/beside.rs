// the subtitle files that came with a video on a disk or a share: next to it, or in a Subs folder there. which
// ones are its own goes by their names, the language by the name too or else by what's written in
// them. the tv's data/beside.ts has the same rules and passes the same cases (fixtures/beside.json)
use crate::http::{self, Req};
use crate::{ranking, shares, stremio, subtitles};
use anyhow::{ensure, Context, Result};
use once_cell::sync::Lazy;
use regex::Regex;
use std::collections::HashSet;

const KINDS: &[&str] = &["srt", "vtt", "ass", "ssa", "sub"];
/// subtitles as pictures: the player opens these itself, from a disk only
const PICTURES: &[&str] = &["idx", "sup"];
const FOLDERS: &[&str] = &["subs", "sub", "subtitles", "subtitle", "titlovi", "titl", "prevod", "prevodi"];
/// bigger than this is no text
const MAX: u64 = 8 << 20;
/// so many are read at most from a share, a folder can hold thirty languages
const MANY: usize = 8;

/// words in a name that say something else than the language
const MARKS: &[&str] = &[
    "forced", "sdh", "hi", "cc", "full", "default", "utf", "sub", "subs", "subtitles", "latn", "latin", "lat", "latinica", "cyrl", "cyr", "cirilica",
    "br", "us", "gb", "rs", "hans", "hant", "cn", "tw",
];
/// what stremio.rs doesn't know a language by (it reads release names, where "dan" and "fin" are people)
const MORE: &[(&str, &[&str])] = &[
    ("sr", &["scc"]), ("hr", &["scr", "hrvatski"]), ("bs", &["bosanski"]), ("sl", &["slovenski"]), ("mk", &["mac", "makedonski"]), ("pt", &["pob"]),
    ("da", &["dan"]), ("no", &["nob"]), ("fi", &["fin"]), ("ro", &["rum", "ron"]), ("lt", &["lit"]), ("vi", &["vie"]), ("zh", &["zho"]),
];

#[derive(Debug, Clone, PartialEq)]
pub struct Near {
    pub name: String,
    /// "" when the name doesn't say
    pub lang: String,
    /// only the lines in foreign languages
    pub forced: bool,
    /// for the hard of hearing
    pub hi: bool,
    pub picture: bool,
}

/// the language a word in a name stands for
pub fn language(word: &str) -> Option<&'static str> {
    stremio::LANGUAGE_NAMES
        .iter()
        .find(|(c, name)| name.eq_ignore_ascii_case(word) || stremio::iso639_tags(c).iter().any(|t| t == word) || MORE.iter().any(|(m, l)| m == c && l.contains(&word)))
        .map(|(c, _)| *c)
        .or_else(|| stremio::lang_word(word))
}

struct Said<'a> {
    /// the last word that isn't a mark
    word: &'a str,
    /// there are others
    more: bool,
    forced: bool,
    hi: bool,
}

/// what a name (lower case) says about the language
fn said(text: &str) -> Said<'_> {
    let all: Vec<&str> = text.split(|c: char| !c.is_alphabetic()).filter(|w| !w.is_empty()).collect();
    let words: Vec<&str> = all.iter().copied().filter(|w| !MARKS.contains(w)).collect();
    Said {
        word: words.last().copied().unwrap_or(""),
        more: words.len() > 1,
        forced: all.contains(&"forced"),
        hi: ["sdh", "hi", "cc"].iter().any(|m| all.contains(m)),
    }
}

/// the language at the end of a file's name: movie.sr-Latn.forced.srt
pub fn named(name: &str) -> String {
    let lower = name.to_lowercase();
    language(said(stem(&lower)).word).unwrap_or("").to_owned()
}

fn stem(name: &str) -> &str {
    name.rsplit_once('.').map_or(name, |n| n.0)
}

/// what comes after the video's name in a file's ("Show 1" isn't in "Show 10")
fn after<'a>(bare: &'a str, stem: &str) -> Option<&'a str> {
    bare.strip_prefix(stem).filter(|r| !r.chars().next().is_some_and(char::is_alphanumeric))
}

/// (season, episode, the last one of a double) and where the name goes on after it
fn episode(lower: &str) -> Option<((u32, u32, u32), usize)> {
    static SE: Lazy<Regex> = Lazy::new(|| Regex::new(r"(?:^|[^a-z0-9])s(\d{1,2})[ ._-]?e(\d{1,3})(?:-?e(\d{1,3}))?").unwrap());
    static X: Lazy<Regex> = Lazy::new(|| Regex::new(r"(?:^|[^a-z0-9])(\d{1,2})x(\d{2,3})(?:[^a-z0-9]|$)").unwrap());
    let c = SE.captures(lower).or_else(|| X.captures(lower))?;
    let n = |i: usize| c.get(i).and_then(|m| m.as_str().parse::<u32>().ok()).unwrap_or(0);
    Some(((n(1), n(2), n(3)), c.get(3).or(c.get(2))?.end()))
}

fn video(name: &str) -> bool {
    name.rsplit_once('.').is_some_and(|(_, e)| crate::library::VIDEO.contains(&e.to_lowercase().as_str()))
}

/// of a folder's files, the subtitles that go with a video: named after it, of the same episode, or any
/// when it's the only video. videos: what's in the video's own folder
pub fn matching(name: &str, videos: &[String], files: &[String]) -> Vec<Near> {
    let lower = name.to_lowercase();
    let own = stem(&lower);
    let others: Vec<String> =
        videos.iter().map(|v| v.to_lowercase()).filter(|v| video(v) && *v != lower && !v.contains("sample")).map(|v| stem(&v).to_owned()).collect();
    let mine = episode(own).map(|e| e.0);
    files
        .iter()
        .filter_map(|f| {
            let low = f.to_lowercase();
            let (bare, ext) = low.rsplit_once('.')?;
            let picture = PICTURES.contains(&ext);
            if low.starts_with('.') || !picture && !KINDS.contains(&ext) {
                return None;
            }
            // pictures, the .idx stands for both
            if ext == "sub" && files.iter().any(|x| x.to_lowercase() == format!("{bare}.idx")) {
                return None;
            }
            let rest = after(bare, own);
            // another video's: "Film.Extended.srt" isn't for Film.mkv when Film.Extended.mkv is there
            if others.iter().any(|o| after(bare, o).is_some() && (rest.is_none() || o.len() > own.len())) {
                return None;
            }
            let s = match (rest, episode(bare)) {
                (Some(r), _) => said(r),
                (None, Some((e, end))) => {
                    if Some(e) != mine {
                        return None;
                    }
                    said(&bare[end..])
                }
                (None, None) if others.is_empty() => {
                    let mut s = said(bare);
                    // a title, not a language: "Let.It.srt", or "It.srt" for It.2017.mkv
                    if s.more && s.word.chars().count() == 2 || own.split(|c: char| !c.is_alphabetic()).any(|w| w == s.word) {
                        s.word = "";
                    }
                    s
                }
                _ => return None,
            };
            Some(Near { name: f.clone(), lang: language(s.word).unwrap_or("").to_owned(), forced: s.forced, hi: s.hi, picture })
        })
        .collect()
}

/// the words people say all the time, per language
const WORDS: &[(&str, &[&str])] = &[
    ("en", &["the", "and", "you", "that", "what", "are", "have", "not", "this", "with", "for", "your", "was"]),
    ("sr", &["je", "da", "sam", "nije", "što", "šta", "sto", "sta", "ali", "samo", "ovo", "nisam", "kako"]),
    ("sl", &["je", "da", "sem", "ni", "kaj", "bi", "pa", "zdaj", "ampak", "nisem", "tudi", "lahko", "kako"]),
    ("de", &["der", "die", "und", "ich", "nicht", "das", "ist", "sie", "wir", "ein", "mit", "auf"]),
    ("fr", &["les", "est", "pas", "je", "vous", "que", "une", "dans", "pour", "nous", "qui", "mais", "avec"]),
    ("es", &["el", "los", "que", "no", "una", "por", "está", "qué", "para", "con", "pero", "es", "como"]),
    ("pt", &["que", "não", "uma", "você", "para", "está", "isso", "com", "mas", "ele", "eu", "é", "como"]),
    ("it", &["che", "non", "di", "è", "il", "per", "una", "sono", "mi", "ho", "ma", "con"]),
    ("pl", &["nie", "się", "to", "jest", "na", "że", "jak", "co", "ty", "ale", "czy", "mnie"]),
    ("nl", &["de", "het", "een", "ik", "niet", "je", "van", "dat", "wat", "zijn", "maar", "en"]),
    ("cs", &["je", "to", "se", "že", "na", "jsem", "co", "jak", "ale", "není", "jsi", "proč"]),
    ("tr", &["bir", "ve", "bu", "ne", "için", "değil", "evet", "ben", "sen", "var", "çok"]),
    ("hu", &["a", "az", "és", "nem", "hogy", "egy", "van", "ez", "mit", "igen", "itt"]),
    ("ro", &["nu", "și", "să", "este", "ce", "pe", "un", "sunt", "mai", "ai", "că"]),
    ("sv", &["jag", "är", "det", "och", "inte", "att", "du", "en", "som", "vi", "har", "på"]),
    ("da", &["jeg", "ikke", "hvad", "mig", "dig", "af", "noget", "blev", "nej", "og", "det"]),
    ("no", &["jeg", "ikke", "hva", "meg", "deg", "av", "noe", "ble", "nei", "og", "det"]),
    ("fi", &["on", "ei", "ja", "se", "minä", "hän", "että", "mitä", "olen", "oli", "niin", "mutta"]),
    ("lt", &["ir", "kad", "tai", "ne", "aš", "yra", "kaip", "tu", "su", "bet", "jis"]),
    ("vi", &["không", "là", "và", "có", "tôi", "của", "anh", "em", "đã", "cho"]),
];
/// serbian and croatian write these differently (bosnian goes with croatian here)
const EKAVIAN: &[&str] = &["gde", "vreme", "dete", "uvek", "ovde", "lepo", "videti", "video", "hteo", "mesto", "reč", "neko", "ko"];
const IJEKAVIAN: &[&str] = &["gdje", "vrijeme", "dijete", "uvijek", "ovdje", "lijepo", "vidjeti", "vidio", "htio", "mjesto", "riječ", "netko", "tko"];

/// the language something is written in, "" when it can't be told
pub fn spoken(text: &str) -> &'static str {
    let text: String = text.chars().take(40_000).collect::<String>().to_lowercase();
    let latin = |c: char| matches!(c, 'a'..='z' | '\u{c0}'..='\u{24f}' | '\u{1e00}'..='\u{1eff}');
    let count = |from: char, to: char| text.chars().filter(|c| (from..=to).contains(c)).count();
    let letters = text.chars().filter(|c| latin(*c)).count();
    let (cyr, han, kana) = (count('\u{400}', '\u{4ff}'), count('\u{4e00}', '\u{9fff}'), count('\u{3040}', '\u{30ff}'));
    let scripts = [
        ("cyr", cyr),
        ("zh", han + kana),
        ("ko", count('\u{ac00}', '\u{d7af}')),
        ("el", count('\u{370}', '\u{3ff}')),
        ("he", count('\u{590}', '\u{5ff}')),
        ("ar", count('\u{600}', '\u{6ff}')),
        ("hi", count('\u{900}', '\u{97f}')),
        ("th", count('\u{e00}', '\u{e7f}')),
    ];
    let (script, most) = scripts.iter().copied().max_by_key(|s| s.1).unwrap_or(("", 0));
    if most > letters {
        if most < 20 {
            return "";
        }
        let has = |set: &str| text.chars().any(|c| set.contains(c));
        return match script {
            "zh" if kana * 10 > most => "ja",
            "cyr" if has("ђћ") => "sr",
            "cyr" if has("ѓќѕ") => "mk",
            "cyr" if has("јљњџ") => "sr",
            "cyr" if has("іїє") => "uk",
            "cyr" if has("ыэё") => "ru",
            "cyr" if has("ъ") => "bg",
            "cyr" => "",
            // persian and urdu have letters arabic doesn't
            "ar" if has("پچگ") => "",
            s => s,
        };
    }
    let words: Vec<&str> = text.split(|c: char| !latin(c)).filter(|w| !w.is_empty()).collect();
    let hits = |set: &[&str]| words.iter().filter(|w| set.contains(w)).count();
    let mut by: Vec<(&'static str, usize)> = WORDS.iter().map(|(l, set)| (*l, hits(set))).collect();
    by.sort_by_key(|x| std::cmp::Reverse(x.1));
    let (lang, n) = by[0];
    if n < 6 || n * 100 < words.len() * 6 || n * 4 < by[1].1 * 5 {
        return "";
    }
    if lang == "sr" && hits(IJEKAVIAN) > hits(EKAVIAN) {
        return "hr";
    }
    lang
}

/// a subtitle file of the video's, read and on its times
#[derive(Debug, Clone)]
pub struct Ready {
    pub found: subtitles::Found,
    /// not one to put on by itself: only the foreign lines, or made for another cut
    pub aside: bool,
}

/// the names in a folder, without what's too big for text (pictures run to tens of mb)
fn names(all: &[shares::Entry]) -> Vec<String> {
    let picture = |n: &str| n.rsplit_once('.').is_some_and(|(_, e)| PICTURES.contains(&e.to_lowercase().as_str()));
    all.iter().filter(|e| !e.dir && (e.size <= MAX || video(&e.name) || picture(&e.name))).map(|e| e.name.clone()).collect()
}

/// what's in a folder, of a share or a disk
async fn folder(path: &str) -> Result<Vec<shares::Entry>> {
    if shares::is_share(path) {
        return shares::folder(path).await;
    }
    // "/film.mkv" and "D:\film.mkv" have theirs at the top
    let path = format!("{path}/");
    tokio::task::spawn_blocking(move || {
        let list = std::fs::read_dir(&path)?.flatten().filter_map(|e| {
            // through a link too
            let m = std::fs::metadata(e.path()).ok()?;
            Some(shares::Entry { name: e.file_name().to_string_lossy().into_owned(), dir: m.is_dir(), size: m.len(), mtime: 0 })
        });
        Ok(list.collect())
    })
    .await?
}

/// the subtitle files of a video: (path, what its name says)
async fn listed(path: &str) -> Result<Vec<(String, Near)>> {
    let share = shares::is_share(path);
    let (dir, file) = path.rsplit_once(|c: char| c == '/' || cfg!(windows) && !share && c == '\\').context("not a file")?;
    let all = folder(dir).await?;
    let videos = names(&all);
    let mut out: Vec<(String, Near)> = matching(file, &videos, &videos).into_iter().map(|n| (format!("{dir}/{}", n.name), n)).collect();
    let lower = file.to_lowercase();
    for sub in all.iter().filter(|e| e.dir && FOLDERS.contains(&e.name.to_lowercase().as_str())) {
        let sub = format!("{dir}/{}", sub.name);
        let Ok(inside) = folder(&sub).await else { continue };
        out.extend(matching(file, &videos, &names(&inside)).into_iter().map(|n| (format!("{sub}/{}", n.name), n)));
        // Subs/<the video's name>/2_English.srt
        if let Some(d) = inside.iter().find(|e| e.dir && e.name.to_lowercase() == stem(&lower)) {
            let sub = format!("{sub}/{}", d.name);
            let Ok(inside) = folder(&sub).await else { continue };
            out.extend(matching(file, &[], &names(&inside)).into_iter().map(|n| (format!("{sub}/{}", n.name), n)));
        }
    }
    out.retain(|(_, n)| !share || !n.picture);
    Ok(out)
}

async fn read(path: String, n: Near, wanted: &[String], rel: &subtitles::Release) -> Result<Ready> {
    if n.picture {
        let found = subtitles::Found {
            path,
            lang: n.lang,
            key: format!("ext:{}", n.name),
            title: n.name,
            score: 0.0,
            provider: "file".into(),
            src: serde_json::Value::Null,
            liked: false,
        };
        return Ok(Ready { found, aside: n.forced });
    }
    let bytes = if shares::is_share(&path) {
        let (status, bytes) = http::send(&Req::get(shares::url_for(&path).await?).timeout(15)).await?;
        ensure!(status.is_success(), "the share said {status}");
        bytes.to_vec()
    } else {
        tokio::fs::read(&path).await?
    };
    let mut found = subtitles::keep(&n.name, &n.lang, &bytes, rel.fps)?;
    // told from the text, serbian, croatian and bosnian are one: the viewer's own of them
    if n.lang.is_empty() && ranking::BALKAN.contains(&found.lang.as_str()) && !wanted.contains(&found.lang) {
        if let Some(l) = wanted.iter().find(|w| ranking::BALKAN.contains(&w.as_str())) {
            found.lang = l.clone();
        }
    }
    let (found, wrong) = subtitles::held(found, rel).await;
    Ok(Ready { found, aside: n.forced || wrong })
}

/// the subtitle files that came with a video, the viewer's languages (sets, best first) first, then the ones
/// that don't say, then the rest. bad: the ones reported wrong for it
pub async fn of_video(path: &str, sets: &[Vec<String>], rel: &subtitles::Release, bad: &HashSet<String>) -> Vec<Ready> {
    let wanted: Vec<String> = sets.concat();
    let share = shares::is_share(path);
    let mut list = match listed(path).await {
        Ok(l) => l,
        Err(e) => {
            tracing::info!("subtitles next to the video: {e:#}");
            return Vec::new();
        }
    };
    list.retain(|(_, n)| !bad.contains(&format!("ext:{}", n.name)));
    list.sort_by_key(|(_, n)| {
        let place = sets.iter().position(|s| s.contains(&n.lang)).unwrap_or(sets.len() + usize::from(!n.lang.is_empty()));
        (place, n.forced, n.picture, n.hi)
    });
    list.truncate(if share { MANY } else { MANY * 5 });
    let mut out = Vec::new();
    // a few at a time, an ftp server takes only so many connections
    for part in list.chunks(3) {
        let jobs = part.iter().cloned().map(|(path, n)| read(path, n, &wanted, rel));
        for r in futures::future::join_all(jobs).await {
            match r {
                Ok(r) => out.push(r),
                Err(e) => tracing::warn!("subtitle next to the video: {e:#}"),
            }
        }
    }
    let said: Vec<String> = out.iter().map(|r| format!("{} ({}{})", r.found.title, r.found.lang, if r.aside { ", aside" } else { "" })).collect();
    tracing::info!("subtitles next to the video: {}", if said.is_empty() { "none".into() } else { said.join(", ") });
    out
}

/// which of them goes on by itself: one in the first of the viewer's languages that's there, whatever the video
/// itself or the internet has (user: "subtitle on disk should lead"). one in a language nobody can tell only when
/// the video has none of theirs
pub fn pick(sets: &[Vec<String>], near: &[(&str, bool)], embedded: &[String]) -> Option<usize> {
    let known = sets.iter().find_map(|set| near.iter().position(|(l, aside)| !aside && set.iter().any(|s| s == l)));
    if known.is_some() || sets.is_empty() || sets.iter().flatten().any(|s| embedded.contains(s)) {
        return known;
    }
    near.iter().position(|(l, aside)| !aside && l.is_empty())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    fn cases() -> Value {
        serde_json::from_str(include_str!("../fixtures/beside.json")).unwrap()
    }

    #[test]
    fn the_videos_own_files() {
        let list = |v: &Value| v.as_array().unwrap().iter().map(|s| s.as_str().unwrap().to_owned()).collect::<Vec<_>>();
        for c in cases()["files"].as_array().unwrap() {
            let got: Vec<Value> = matching(c["video"].as_str().unwrap(), &list(&c["videos"]), &list(&c["files"]))
                .into_iter()
                .filter(|n| !n.picture)
                .map(|n| serde_json::json!([n.name, n.lang, n.forced]))
                .collect();
            assert_eq!(Value::Array(got), c["want"], "{}", c["why"]);
        }
    }

    #[test]
    fn the_language_from_the_text() {
        for c in cases()["text"].as_array().unwrap() {
            assert_eq!(spoken(c["text"].as_str().unwrap()), c["lang"].as_str().unwrap(), "{}", c["text"]);
        }
    }

    #[test]
    fn the_file_on_disk_leads() {
        let sets = vec![vec!["sr".to_owned(), "bs".to_owned(), "hr".to_owned()], vec!["en".to_owned()]];
        let has = |l: &[&str]| l.iter().map(|s| s.to_string()).collect::<Vec<_>>();
        // over the video's own tracks, in the best of the viewer's languages there is
        assert_eq!(pick(&sets, &[("en", false), ("hr", false)], &has(&["sr", "en"])), Some(1));
        assert_eq!(pick(&sets, &[("en", false)], &has(&["sr"])), Some(0));
        // not in a language nobody asked for
        assert_eq!(pick(&sets, &[("de", false)], &[]), None);
        // forced or for another cut: offered only
        assert_eq!(pick(&sets, &[("sr", true), ("en", false)], &[]), Some(1));
        // nobody can tell its language: only when nothing else is there
        assert_eq!(pick(&sets, &[("", false)], &has(&["de"])), Some(0));
        assert_eq!(pick(&sets, &[("", false)], &has(&["en"])), None);
        // no subtitle languages: nothing goes on
        assert_eq!(pick(&[], &[("sr", false), ("", false)], &[]), None);
    }

    #[tokio::test]
    async fn finds_them_on_a_disk() {
        let dir = std::env::temp_dir().join(format!("noonix-beside-{}", std::process::id()));
        let deep = dir.join("Subs").join("Show.S01E02");
        std::fs::create_dir_all(&deep).unwrap();
        for f in ["Show.S01E01.mkv", "Show.S01E02.mkv", "Show.S01E02.sr.srt", "Show.S01E01.srt", "Show.S01E02.hr.sup", "Subs/Show.S01E02.de.ass", "Subs/Show.S01E02/2_English.srt"] {
            std::fs::write(dir.join(f), "x").unwrap();
        }
        // a .sup is often bigger than any text
        std::fs::File::create(dir.join("Show.S01E02.hr.sup")).unwrap().set_len(MAX + 1).unwrap();
        let got = listed(dir.join("Show.S01E02.mkv").to_str().unwrap()).await;
        std::fs::remove_dir_all(&dir).ok();
        let mut got: Vec<(String, String, bool)> = got.unwrap().into_iter().map(|(_, n)| (n.name, n.lang, n.picture)).collect();
        got.sort();
        let want = [("2_English.srt", "en", false), ("Show.S01E02.de.ass", "de", false), ("Show.S01E02.hr.sup", "hr", true), ("Show.S01E02.sr.srt", "sr", false)];
        assert_eq!(got, want.map(|(a, b, c)| (a.to_owned(), b.to_owned(), c)));
    }
}
