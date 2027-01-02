// subtitle lines as times: read from a file, laid over another track's (the video's own subtitles are
// its clock), and written back moved. languages don't matter: lines start when somebody speaks
use once_cell::sync::Lazy;
use regex::Regex;
use serde::Serialize;

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
pub struct Cue {
    pub start: f64,
    pub end: f64,
    pub text: String,
}

static RANGE: Lazy<Regex> = Lazy::new(|| Regex::new(r"(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,.](\d{1,3})\s*-->\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,.](\d{1,3})").unwrap());
static ASS: Lazy<Regex> = Lazy::new(|| Regex::new(r"(?m)^(Dialogue:\s*[^,]*,)(\d+):(\d{2}):(\d{2})\.(\d{2}),(\d+):(\d{2}):(\d{2})\.(\d{2}),").unwrap());
static TAGS: Lazy<Regex> = Lazy::new(|| Regex::new(r"<[^>]*>|\{[^}]*\}").unwrap());

fn secs(c: &regex::Captures, i: usize) -> f64 {
    let n = |k: usize| c.get(k).and_then(|m| m.as_str().parse::<f64>().ok()).unwrap_or(0.0);
    let f = c.get(i + 3).map_or("0", |m| m.as_str());
    n(i) * 3600.0 + n(i + 1) * 60.0 + n(i + 2) + f.parse::<f64>().unwrap_or(0.0) / 10f64.powi(f.len() as i32)
}

/// what a line says, without its markup
pub fn plain(t: &str) -> String {
    let t = TAGS.replace_all(t, "").replace("\\N", "\n").replace("\\n", "\n").replace("\\h", " ");
    t.lines().map(str::trim).filter(|l| !l.is_empty()).collect::<Vec<_>>().join("\n")
}

/// srt, vtt or ass
pub fn parse(text: &str) -> Vec<Cue> {
    let mut out: Vec<Cue> = if text.trim_start_matches('\u{feff}').trim_start().starts_with("[Script Info]") {
        text.lines()
            .filter_map(|l| {
                let c = ASS.captures(l)?;
                let body = l[c.get(0)?.end()..].splitn(7, ',').nth(6).unwrap_or("");
                Some(Cue { start: secs(&c, 2), end: secs(&c, 6), text: plain(body) })
            })
            .collect()
    } else {
        let mut v = Vec::new();
        let lines: Vec<&str> = text.lines().collect();
        let mut i = 0;
        while i < lines.len() {
            if let Some(c) = RANGE.captures(lines[i]) {
                let mut j = i + 1;
                while j < lines.len() && !lines[j].trim().is_empty() && !RANGE.is_match(lines[j]) {
                    j += 1;
                }
                v.push(Cue { start: secs(&c, 1), end: secs(&c, 5), text: plain(&lines[i + 1..j].join("\n")) });
                i = j;
            } else {
                i += 1;
            }
        }
        v
    };
    out.retain(|c| !c.text.is_empty() && c.end >= c.start);
    out.sort_by(|a, b| a.start.total_cmp(&b.start));
    out
}

/// the old .sub that counts frames ("{120}{180}Hello|there") as srt. its first line can say the speed
/// ("{1}{1}25.000"), else it's the video's (fps, 0 = not known: none then)
pub fn from_frames(text: &str, fps: f64) -> Option<String> {
    static LINE: Lazy<Regex> = Lazy::new(|| Regex::new(r"^\s*\{(\d+)\}\{(\d*)\}(.*)$").unwrap());
    let mut fps = fps;
    let (mut out, mut n) = (String::new(), 0);
    for c in text.lines().filter_map(|l| LINE.captures(l.trim_end())) {
        let (from, to) = (c[1].parse::<f64>().unwrap_or(0.0), c[2].parse::<f64>().unwrap_or(0.0));
        if n == 0 && from <= 1.0 {
            if let Some(f) = c[3].trim().replace(',', ".").parse::<f64>().ok().filter(|f| (10.0..=120.0).contains(f)) {
                fps = f;
                continue;
            }
        }
        if fps <= 0.0 {
            return None;
        }
        let body = plain(&c[3].replace('|', "\n"));
        if body.is_empty() {
            continue;
        }
        n += 1;
        let start = from / fps;
        let end = if to > from { to / fps } else { start + 3.0 };
        out.push_str(&format!("{n}\n{} --> {}\n{body}\n\n", stamp(start, ','), stamp(end, ',')));
    }
    (n > 0).then_some(out)
}

/// how one track's times become another's: t * scale + offset
#[derive(Debug, Clone, Copy, PartialEq, Serialize)]
pub struct Fit {
    pub scale: f64,
    pub offset: f64,
    /// the part of the lines that land on one of the other's (0..1)
    pub share: f64,
}

/// the speeds films get: 23.976, 24 and 25 frames a second
const SCALES: [f64; 7] = [1.0, 25.0 / 23.976, 23.976 / 25.0, 24.0 / 23.976, 23.976 / 24.0, 25.0 / 24.0, 24.0 / 25.0];
/// further apart than this isn't a delay, it's another video
const REACH: f64 = 90.0;
const BIN: f64 = 0.1;
/// two people time the same line this close
const NEAR: f64 = 0.35;

/// the differences of the line starts pile up at one value when two tracks belong together
fn pile(a: &[f64], b: &[f64], scale: f64) -> (f64, f64, f64) {
    let n = (2.0 * REACH / BIN) as usize + 1;
    let mut bins = vec![0u32; n];
    let mut lo = 0;
    for x in a {
        let x = x * scale;
        while lo < b.len() && b[lo] < x - REACH {
            lo += 1;
        }
        for y in b[lo..].iter().take_while(|y| **y <= x + REACH) {
            bins[(((y - x) + REACH) / BIN) as usize] += 1;
        }
    }
    let wide = |i: usize| bins[i.saturating_sub(3)..(i + 4).min(n)].iter().sum::<u32>();
    let best = (0..n).max_by_key(|i| (wide(*i), bins[*i])).unwrap_or(0);
    // the next best somewhere else: chance alone
    let other = (0..n).filter(|i| i.abs_diff(best) > 12).map(wide).max().unwrap_or(0);
    ((best as f64 + 0.5) * BIN - REACH, wide(best) as f64, other as f64)
}

/// starts closer together than two lines can be spoken are one (a picture track's parts)
fn starts(l: &[f64]) -> Vec<f64> {
    let mut v = l.to_vec();
    v.sort_by(f64::total_cmp);
    v.dedup_by(|b, a| *b - *a < 0.25);
    v
}

/// the middle difference of the lines that meet within NEAR, and how many do
fn refine(a: &[f64], b: &[f64], scale: f64, offset: f64) -> (f64, usize) {
    let mut d: Vec<f64> = a
        .iter()
        .filter_map(|x| {
            let x = x * scale + offset;
            let i = b.partition_point(|y| *y < x);
            [i.checked_sub(1), Some(i)].into_iter().flatten().filter_map(|k| b.get(k)).map(|y| y - x).min_by(|p, q| p.abs().total_cmp(&q.abs())).filter(|d| d.abs() <= NEAR)
        })
        .collect();
    if d.is_empty() {
        return (offset, 0);
    }
    d.sort_by(f64::total_cmp);
    (offset + d[d.len() / 2], d.len())
}

/// `lines` laid over `clock` (starts in seconds). none: they don't belong together, or it can't be told
pub fn align(lines: &[f64], clock: &[f64]) -> Option<Fit> {
    let (a, b) = (starts(lines), starts(clock));
    if a.len() < 15 || b.len() < 15 {
        return None;
    }
    let few = a.len().min(b.len()) as f64;
    let (scale, offset, hits, other) = SCALES
        .iter()
        .map(|s| {
            let (o, n, x) = pile(&a, &b, *s);
            (*s, o, n, x)
        })
        // another speed has to be clearly better than none
        .max_by(|p, q| (p.2 * if p.0 == 1.0 { 1.15 } else { 1.0 }).total_cmp(&(q.2 * if q.0 == 1.0 { 1.15 } else { 1.0 })))?;
    if hits < few * 0.35 || hits < other * 1.6 {
        return None;
    }
    let (o, _) = refine(&a, &b, scale, offset);
    let (offset, n) = refine(&a, &b, scale, o);
    let fit = Fit { scale, offset, share: n as f64 / few };
    if fit.share < 0.4 {
        return None;
    }
    // the same all through: a cut with a scene more fits one half only
    let mid = a[a.len() / 2];
    let halves = [a.iter().filter(|x| **x < mid).copied().collect::<Vec<_>>(), a.iter().filter(|x| **x >= mid).copied().collect()];
    let shares = halves.map(|h| refine(&h, &b, scale, offset).1 as f64 / h.len().max(1) as f64);
    (shares.iter().all(|s| *s >= 0.28)).then_some(fit)
}

fn stamp(t: f64, sep: char) -> String {
    let ms = (t.max(0.0) * 1000.0).round() as u64;
    format!("{:02}:{:02}:{:02}{sep}{:03}", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
}

/// the file with every time moved, the rest of it as it is
pub fn retime(text: &str, fit: &Fit) -> String {
    let at = |t: f64| t * fit.scale + fit.offset;
    if text.trim_start_matches('\u{feff}').trim_start().starts_with("[Script Info]") {
        let s = |t: f64| {
            let cs = (t.max(0.0) * 100.0).round() as u64;
            format!("{}:{:02}:{:02}.{:02}", cs / 360_000, cs / 6000 % 60, cs / 100 % 60, cs % 100)
        };
        return ASS.replace_all(text, |c: &regex::Captures| format!("{}{},{},", &c[1], s(at(secs(c, 2))), s(at(secs(c, 6))))).into_owned();
    }
    let sep = if text.trim_start_matches('\u{feff}').starts_with("WEBVTT") { '.' } else { ',' };
    RANGE.replace_all(text, |c: &regex::Captures| format!("{} --> {}", stamp(at(secs(c, 1)), sep), stamp(at(secs(c, 5)), sep))).into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    // somebody talking for a while: gaps like a film's, always the same for one seed
    fn talk(seed: u64, n: usize) -> Vec<f64> {
        let mut x = seed.wrapping_mul(0x9e37_79b9_7f4a_7c15) | 1;
        let mut t = 20.0;
        (0..n)
            .map(|_| {
                x ^= x << 13;
                x ^= x >> 7;
                x ^= x << 17;
                let r = (x % 1000) as f64 / 1000.0;
                t += 1.2 + 5.0 * r * r + if x.is_multiple_of(11) { 14.0 } else { 0.0 };
                t
            })
            .collect()
    }

    #[test]
    fn frames_become_times() {
        let c = parse(&from_frames("{1}{1}25.000\r\n{25}{50}{y:i}Hi|there\r\n{100}{}bye\r\n", 23.976).unwrap());
        assert_eq!((c.len(), c[0].start, c[0].end, c[0].text.as_str(), c[1].start, c[1].end), (2, 1.0, 2.0, "Hi\nthere", 4.0, 7.0));
        assert_eq!(parse(&from_frames("{240}{480}Hi", 24.0).unwrap())[0].start, 10.0);
        // no speed anywhere, or another kind of .sub
        assert!(from_frames("{240}{480}Hi", 0.0).is_none());
        assert!(from_frames("00:00:01.00,00:00:02.00\nHi", 25.0).is_none());
    }

    #[test]
    fn reads_the_three_kinds() {
        let srt = "1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>Hi</i>\r\nthere\r\n\r\n2\r\n00:01:00,250 --> 00:01:02,000\r\nbye\r\n";
        let c = parse(srt);
        assert_eq!((c.len(), c[0].start, c[0].end, c[0].text.as_str(), c[1].start), (2, 1.0, 2.5, "Hi\nthere", 60.25));
        assert_eq!(parse("WEBVTT\n\n01:02.500 --> 01:03.000 line:90%\nhey\n")[0].start, 62.5);
        let ass = "[Script Info]\n[Events]\nDialogue: 0,0:01:02.03,0:01:04.50,Default,,0,0,0,,{\\an8}One, two\\Nthree\n";
        assert_eq!(parse(ass), [Cue { start: 62.03, end: 64.5, text: "One, two\nthree".into() }]);
        let f = Fit { scale: 1.0, offset: 1.5, share: 1.0 };
        assert!(retime(srt, &f).contains("00:00:02,500 --> 00:00:04,000\r\n<i>Hi</i>"));
        assert!(retime(ass, &f).contains("Dialogue: 0,0:01:03.53,0:01:06.00,Default"));
        assert!(retime(srt, &Fit { offset: -5.0, ..f }).contains("00:00:00,000 --> 00:00:00,000"));
    }

    #[test]
    fn finds_the_delay_and_the_speed() {
        let clock = talk(7, 400);
        // a translation: another hand's timing, lines joined and left out
        let sub = |scale: f64, offset: f64| -> Vec<f64> {
            clock.iter().enumerate().filter(|(i, _)| i % 5 != 2).map(|(i, t)| (t + (i % 7) as f64 * 0.04 - 0.12 - offset) / scale).collect()
        };
        for (scale, offset) in [(1.0, 0.0), (1.0, 8.0), (1.0, -41.3), (25.0 / 23.976, 2.5), (23.976 / 25.0, -3.0)] {
            let f = align(&sub(scale, offset), &clock).unwrap_or_else(|| panic!("nothing for {scale} {offset}"));
            assert!((f.scale - scale).abs() < 1e-9 && (f.offset - offset).abs() < 0.12 && f.share > 0.8, "{scale} {offset}: {f:?}");
        }
    }

    #[test]
    fn another_episode_never_fits() {
        for seed in 1..40 {
            assert_eq!(align(&talk(seed, 350), &talk(seed + 100, 380)), None, "{seed}");
        }
        // a scene more in the middle: no one delay is right
        let clock = talk(3, 400);
        let cut: Vec<f64> = clock.iter().enumerate().map(|(i, t)| if i > 200 { t + 25.0 } else { *t }).collect();
        assert_eq!(align(&cut, &clock), None);
        assert_eq!(align(&talk(1, 8), &talk(1, 8)), None);
    }
}
