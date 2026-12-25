// the playing video's own subtitle times (mkv.rs), read once: every subtitle from outside is laid over
// them, moved when it's off and left out when it belongs to something else
use crate::cues::{self, Fit};
use crate::mkv::{self, Place, Subs, Track};
use std::time::Duration;
use tokio::sync::OnceCell;

/// subtitles wait this long for the video's index at most
const WAIT: Duration = Duration::from_secs(6);
/// fewer lines than this say nothing
const LINES: usize = 40;
/// closer than this is on time
const ON_TIME: f64 = 0.25;

#[derive(Debug, Default)]
pub struct Clock {
    pub place: Place,
    subs: OnceCell<Option<Subs>>,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Verdict {
    /// on the video's own times already
    OnTime,
    /// fits once moved
    Off(Fit),
    /// another cut or another episode
    Other,
    /// nothing to hold it against
    Unknown,
}

impl Clock {
    pub fn new(url: &str, headers: std::collections::HashMap<String, String>) -> Self {
        Clock { place: Place { url: url.to_owned(), headers }, subs: OnceCell::new() }
    }

    pub async fn subs(&self) -> Option<&Subs> {
        self.subs
            .get_or_init(|| async {
                if self.place.url.is_empty() {
                    return None;
                }
                let t = std::time::Instant::now();
                match tokio::time::timeout(WAIT, mkv::read(self.place.clone())).await {
                    Ok(Ok(s)) => {
                        let l: Vec<String> = s.tracks.iter().map(|t| format!("{} {}", t.lang, t.starts().len())).collect();
                        tracing::info!("the video's own subtitle times in {} ms: {}", t.elapsed().as_millis(), l.join(", "));
                        Some(s)
                    }
                    // no urls in the log: they carry keys
                    Ok(Err(e)) => {
                        tracing::info!("no subtitle times from the video: {}", if e.is::<reqwest::Error>() { "the link".into() } else { e.to_string() });
                        None
                    }
                    Err(_) => {
                        tracing::info!("no subtitle times from the video in time");
                        None
                    }
                }
            })
            .await
            .as_ref()
    }

    pub async fn judge(&self, starts: &[f64]) -> Verdict {
        match self.subs().await {
            Some(s) => judge(starts, &s.tracks),
            None => Verdict::Unknown,
        }
    }
}

/// the tracks with the most lines first, the forced ones left out
fn full(tracks: &[Track]) -> Vec<Vec<f64>> {
    let mut v: Vec<Vec<f64>> = tracks.iter().filter(|t| !t.forced).map(Track::starts).filter(|s| s.len() >= LINES).collect();
    v.sort_by_key(|s| std::cmp::Reverse(s.len()));
    v.truncate(4);
    v
}

fn judge(starts: &[f64], tracks: &[Track]) -> Verdict {
    let full = full(tracks);
    if let Some(f) = full.iter().filter_map(|t| cues::align(starts, t)).max_by(|a, b| a.share.total_cmp(&b.share)) {
        return if f.scale == 1.0 && f.offset.abs() < ON_TIME { Verdict::OnTime } else { Verdict::Off(f) };
    }
    // signs and songs only, or a handful of lines: no clock for a whole subtitle
    let enough = full.first().is_some_and(|t| starts.len() >= LINES && t.len() * 2 >= starts.len());
    if enough { Verdict::Other } else { Verdict::Unknown }
}

#[cfg(test)]
mod tests {
    use super::*;

    // uneven gaps, like talk
    fn talk(n: usize, seed: u64) -> Vec<f64> {
        let mut x = seed;
        let mut t = 20.0;
        (0..n)
            .map(|_| {
                x = x.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
                t += 1.2 + (x >> 40) as f64 / (1u64 << 24) as f64 * 5.0;
                t
            })
            .collect()
    }

    #[test]
    fn on_time_off_or_another() {
        let own = talk(300, 7);
        let t = |s: &[f64], forced| Track::with(s, forced);
        assert_eq!(judge(&own, &[t(&own, false)]), Verdict::OnTime);
        let late: Vec<f64> = own.iter().map(|x| x + 3.4).collect();
        match judge(&late, &[t(&own, false)]) {
            Verdict::Off(f) => assert!((f.offset + 3.4).abs() < 0.1 && f.scale == 1.0, "{f:?}"),
            v => panic!("{v:?}"),
        }
        let other = talk(300, 99);
        assert_eq!(judge(&other, &[t(&own, false)]), Verdict::Other);
        // signs only, forced, or nothing: can't be told
        assert_eq!(judge(&other, &[t(&own[..60], false)]), Verdict::Unknown);
        assert_eq!(judge(&other, &[t(&own, true)]), Verdict::Unknown);
        assert_eq!(judge(&other, &[]), Verdict::Unknown);
    }
}
