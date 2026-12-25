// subtitle timing by ear: which line to listen for. a line of the video's own subtitles in the language
// that's spoken, a little ahead; the viewer presses when it's said, and that is the delay
use crate::clock::Clock;
use crate::cues::{self, Cue};
use crate::mkv::Track;
use once_cell::sync::Lazy;
use regex::Regex;

/// time to read it before it's said
const AHEAD: f64 = 12.0;
/// a short "yeah" is only taken when nothing better comes this soon after it
const BETTER: f64 = 20.0;

/// letters the viewer can follow while listening
pub fn readable(lang: &str) -> bool {
    !matches!(
        lang,
        "ja" | "zh" | "ko" | "th" | "ar" | "he" | "fa" | "ur" | "hi" | "bn" | "ta" | "te" | "ml" | "kn" | "mr" | "pa" | "gu" | "ru" | "uk" | "bg" | "mk" | "be" | "el" | "ka" | "hy" | "my" | "km" | "lo" | "si" | "ne" | "mn" | "kk"
    )
}

static NOT_SAID: Lazy<Regex> = Lazy::new(|| Regex::new(r"\[[^\]]*\]|\([^)]*\)|[♪♫#][^♪♫#]*[♪♫#]?").unwrap());
static WHO: Lazy<Regex> = Lazy::new(|| Regex::new(r"(?m)^\s*(?:[-–—]\s*)?(?:[A-Z][A-Z0-9 .'’]+:\s*)?").unwrap());

/// what is really said in a line: no sounds, songs or names of who speaks
pub fn said(t: &str) -> Option<String> {
    let t = NOT_SAID.replace_all(t, "");
    let t = WHO.replace_all(&t, "");
    let t = t.lines().map(str::trim).filter(|l| l.chars().any(char::is_alphabetic)).collect::<Vec<_>>().join(" ");
    let (latin, letters) = t.chars().filter(|c| c.is_alphabetic()).fold((0, 0), |(a, n), c| (a + ((c as u32) < 0x250 || (0x1E00..0x1F00).contains(&(c as u32))) as usize, n + 1));
    (letters >= 2 && latin * 10 >= letters * 9).then_some(t)
}

pub enum Lines<'a> {
    /// a track of the video
    Track(&'a Clock, &'a Track),
    /// the subtitle on screen itself, when it's in the spoken language
    Own(Vec<Cue>),
}

impl Lines<'_> {
    fn starts(&self) -> Vec<f64> {
        match self {
            Lines::Track(_, t) => t.starts(),
            Lines::Own(c) => c.iter().map(|c| c.start).collect(),
        }
    }
    async fn at(&self, i: usize) -> Option<Cue> {
        let mut c = match self {
            Lines::Track(k, t) => k.subs().await?.line(t, i).await.ok()?,
            Lines::Own(c) => c.get(i)?.clone(),
        };
        c.text = said(&c.text)?;
        Some(c)
    }
    /// the line to listen for after `time`, and the one said before it
    pub async fn next(&self, time: f64) -> Option<(Cue, Option<Cue>)> {
        let starts = self.starts();
        let first = starts.partition_point(|s| *s < time + AHEAD);
        let mut short: Option<(usize, Cue)> = None;
        let mut hit = None;
        for i in (first..starts.len()).take(10) {
            if short.as_ref().is_some_and(|(_, s)| starts[i] > s.start + BETTER) {
                break;
            }
            let Some(c) = self.at(i).await else { continue };
            if c.text.split_whitespace().count() >= 3 {
                hit = Some((i, c));
                break;
            }
            short.get_or_insert((i, c));
        }
        let (i, line) = hit.or(short)?;
        let mut before = None;
        for k in (i.saturating_sub(3)..i).rev() {
            before = self.at(k).await;
            if before.is_some() {
                break;
            }
        }
        Some((line, before))
    }
}

/// the video's own track in the spoken language: the plain one before the one for the hard of hearing
pub async fn track<'a>(clock: &'a Clock, spoken: &str) -> Option<Lines<'a>> {
    let sdh = |t: &Track| t.name.to_lowercase().contains("sdh") || t.name.to_lowercase().contains("cc");
    clock
        .subs()
        .await?
        .tracks
        .iter()
        .filter(|t| t.text() && !t.forced && t.starts().len() >= 40 && crate::subtitles::two_letter(&t.lang).as_deref() == Some(spoken))
        .max_by_key(|t| (!sdh(t), t.starts().len()))
        .map(|t| Lines::Track(clock, t))
}

pub fn own(path: &str) -> Option<Lines<'static>> {
    let c = cues::parse(&String::from_utf8_lossy(&std::fs::read(path).ok()?));
    (c.len() >= 15).then_some(Lines::Own(c))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_what_is_said() {
        assert_eq!(said("[door slams]"), None);
        assert_eq!(said("♪ la la la ♪"), None);
        assert_eq!(said("- JOHN: Where are you?\n- (sighs) Here.").as_deref(), Some("Where are you? Here."));
        assert_eq!(said("Gde si, čoveče? Đak.").as_deref(), Some("Gde si, čoveče? Đak."));
        assert_eq!(said("どこにいるの"), None);
        assert!(readable("en") && readable("sr") && !readable("ja"));
    }

    #[tokio::test]
    async fn the_next_line_worth_waiting_for() {
        let c = |s: f64, t: &str| Cue { start: s, end: s + 1.0, text: t.into() };
        let l = Lines::Own(vec![c(1.0, "Hello there, you"), c(14.0, "Yeah."), c(16.0, "[music]"), c(18.0, "I told you so."), c(90.0, "Much later on.")]);
        let (a, b) = l.next(1.0).await.unwrap();
        assert_eq!((a.start, a.text.as_str(), b.unwrap().text.as_str()), (18.0, "I told you so.", "Yeah."));
        // nobody speaks for a while: the next one whenever it comes
        assert_eq!(l.next(30.0).await.unwrap().0.start, 90.0);
        assert!(l.next(100.0).await.is_none());
        let l = Lines::Own(vec![c(14.0, "Yeah."), c(60.0, "I told you so.")]);
        assert_eq!(l.next(0.0).await.unwrap().0.start, 14.0);
    }
}
