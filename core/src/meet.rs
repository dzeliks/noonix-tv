// this device's spots and trakt's: the newest one wins, by time. what trakt has newer is written into this
// device's own rows, so home, the title's page and the player all read one place
use crate::{
    home,
    store::{self, Progress},
    tmdb,
    trakt::Account,
};
use anyhow::Result;
use once_cell::sync::Lazy;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::sync::Mutex;
use std::time::Duration;

/// the same pause, told by both: their clocks and the trip up to trakt are this far apart at most (seconds)
const SAME: i64 = 120;
/// spots taken over at once: a first sign-in can have many, each may ask for the title's length
const MOST: usize = 25;

/// signed in, but whose history counts isn't answered yet: nothing here changes till then
static ASKING: Lazy<Mutex<HashSet<i64>>> = Lazy::new(Default::default);
/// titles cleared since the start: what was read from trakt before that doesn't come back
static CLEARED: Lazy<Mutex<HashMap<(i64, String), i64>>> = Lazy::new(Default::default);

pub fn asking(profile: i64, on: bool) {
    let mut a = ASKING.lock().unwrap();
    if on { a.insert(profile); } else { a.remove(&profile); }
}

pub fn cleared(profile: i64, kind: &str, tmdb: i64) {
    CLEARED.lock().unwrap().insert((profile, title(kind, tmdb)), store::now());
}

fn title(kind: &str, tmdb: i64) -> String {
    format!("{}:{tmdb}", if kind == "movie" { "movie" } else { "show" })
}

fn was_cleared(profile: i64, t: &Theirs) -> bool {
    CLEARED.lock().unwrap().get(&(profile, title(t.kind, t.tmdb))).is_some_and(|at| t.at <= *at)
}

/// what trakt knows of a title: paused at a share, or watched to the end
#[derive(Debug, Clone, PartialEq)]
struct Theirs {
    key: String,
    kind: &'static str,
    tmdb: i64,
    season: Option<i64>,
    episode: Option<i64>,
    /// None: watched
    share: Option<f64>,
    at: i64,
}

fn theirs(it: &Value, watched: bool) -> Option<Theirs> {
    let num = |k: &str| it.get(k).and_then(Value::as_i64);
    let at = if watched { num("watchedAt")? } else { chrono::DateTime::parse_from_rfc3339(it.get("pausedAt")?.as_str()?).ok()?.timestamp() };
    let share = if watched { None } else { Some(it.get("progress")?.as_f64()?) };
    match it.get("kind")?.as_str()? {
        "movie" => {
            let id = num("id")?;
            Some(Theirs { key: store::movie_key(id), kind: "movie", tmdb: id, season: None, episode: None, share, at })
        }
        "episode" => {
            let (show, s, e) = (num("show")?, num("season")?, num("episode")?);
            Some(Theirs { key: store::episode_key(show, s, e), kind: "episode", tmdb: show, season: Some(s), episode: Some(e), share, at })
        }
        _ => None,
    }
}

/// the last word trakt has on each title, newest first
fn last_words(mut all: Vec<Theirs>) -> Vec<Theirs> {
    all.sort_by_key(|t| std::cmp::Reverse(t.at));
    let mut seen = HashSet::new();
    all.retain(|t| seen.insert(t.key.clone()));
    all
}

/// is trakt's newer than the row here?
fn wins(t: &Theirs, ours: Option<&Progress>) -> bool {
    match (t.share, ours) {
        // hardly begun or as good as done: no spot
        (Some(s), _) if !(0.02..0.90).contains(&s) => false,
        (Some(_), None) => true,
        // watched elsewhere: only a half watched one here has to go (the ticks come from trakt anyway)
        (None, None) => false,
        (None, Some(p)) if p.completed => false,
        (_, Some(p)) => t.at > p.updated + SAME,
    }
}

/// trakt's paused spot is older than what's here: it was finished here since
pub fn outdated(paused: &Value, ours: Option<&Progress>) -> bool {
    theirs(paused, false).is_some_and(|t| ours.is_some_and(|p| p.completed && t.at <= p.updated + SAME))
}

async fn length(t: &Theirs) -> Option<f64> {
    let d = match (t.season, t.episode) {
        (Some(s), Some(e)) => tmdb::episode_details(t.tmdb, s, e).await.ok()?,
        _ => tmdb::details("movie", t.tmdb).await.ok()?,
    };
    d.get("runtime").and_then(Value::as_f64).filter(|m| *m > 0.0).map(|m| m * 60.0)
}

/// takes over what's newer on trakt. nothing to do (or no trakt, or it's out of reach): nothing changes.
/// false: trakt didn't answer in time, the rows go on without it
pub async fn trakt(profile: i64, wait: Duration) -> bool {
    look(profile, wait).await.unwrap_or_else(|e| {
        tracing::warn!("trakt spots: {e:#}");
        true
    })
}

async fn look(profile: i64, wait: Duration) -> Result<bool> {
    if ASKING.lock().unwrap().contains(&profile) {
        return Ok(true);
    }
    let Some(acc) = Account::for_reads(profile).await? else { return Ok(true) };
    let Ok((paused, history)) = tokio::time::timeout(wait, futures::future::join(acc.playback(), acc.history())).await else {
        tracing::info!("trakt didn't answer in time");
        return Ok(false);
    };
    let all = paused.unwrap_or_default().iter().filter_map(|v| theirs(v, false))
        .chain(history.unwrap_or_default().iter().filter_map(|v| theirs(v, true))).collect();
    let words = last_words(all);
    let gone = home::dismissed(profile).await;
    let mut new: Vec<(Theirs, f64)> = store::with(move |c| {
        let mut out = Vec::new();
        for t in words {
            let ours = store::get_progress(c, profile, &t.key)?;
            // taken out of its row here by hand: stays out, nothing to write down
            let hidden = ours.is_none() && gone.contains(&title(t.kind, t.tmdb));
            if !hidden && !was_cleared(profile, &t) && wins(&t, ours.as_ref()) {
                out.push((t, ours.map_or(0.0, |p| p.duration)));
            }
        }
        Ok(out)
    })
    .await?;
    new.truncate(MOST);
    use futures::stream::{self, StreamExt};
    let lengths = stream::iter(new)
        .map(|(t, secs)| async move {
            let secs = if secs > 0.0 || t.share.is_none() { secs } else { length(&t).await.unwrap_or(0.0) };
            (t, secs)
        })
        .buffered(6)
        .collect::<Vec<(Theirs, f64)>>();
    // too slow: they're taken over the next time, the lengths that came are kept
    let Ok(ready) = tokio::time::timeout(wait, lengths).await else { return Ok(true) };
    store::with(move |c| {
        for (t, secs) in &ready {
            // looked at again: it may have played here meanwhile
            let ours = store::get_progress(c, profile, &t.key)?;
            if was_cleared(profile, t) || ASKING.lock().unwrap().contains(&profile) || !wins(t, ours.as_ref()) {
                continue;
            }
            if let Some(row) = row(t, *secs, ours) {
                store::save_progress(c, profile, &row)?;
            }
        }
        Ok(true)
    })
    .await
}

fn row(t: &Theirs, secs: f64, ours: Option<Progress>) -> Option<Progress> {
    let Some(share) = t.share else { return ours.map(|p| Progress { completed: true, updated: t.at, ..p }) };
    if secs <= 0.0 {
        return None;
    }
    Some(Progress {
        key: t.key.clone(),
        kind: t.kind.to_owned(),
        tmdb: t.tmdb,
        imdb: None,
        season: t.season,
        episode: t.episode,
        title: None,
        // a listed length is rounded: a little early beats a little late
        position: (share - 0.01).max(0.0) * secs,
        duration: secs,
        completed: false,
        updated: t.at,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn ours(position: f64, completed: bool, updated: i64) -> Progress {
        Progress { key: "movie:603".into(), kind: "movie".into(), tmdb: 603, imdb: Some("tt0133093".into()), season: None, episode: None,
                   title: Some("The Matrix".into()), position, duration: 1000.0, completed, updated }
    }

    fn paused(share: f64, at: i64) -> Theirs {
        Theirs { key: "movie:603".into(), kind: "movie", tmdb: 603, season: None, episode: None, share: Some(share), at }
    }

    #[test]
    fn a_cleared_title_stays_cleared() {
        // read from trakt before it was cleared: gone. paused again elsewhere later: back
        cleared(7, "movie", 603);
        let now = store::now();
        assert!(was_cleared(7, &paused(0.6, now - 50)));
        assert!(!was_cleared(7, &paused(0.6, now + 50)));
        assert!(!was_cleared(8, &paused(0.6, now - 50)));
    }

    #[test]
    fn the_newest_spot_wins() {
        // 20% here, 60% on the phone later: the phone's. the other way round: this one's
        assert!(wins(&paused(0.6, 5000), Some(&ours(200.0, false, 1000))));
        assert!(!wins(&paused(0.6, 1000), Some(&ours(200.0, false, 5000))));
        // this device's own pause coming back from trakt a moment later
        assert!(!wins(&paused(0.2, 1005), Some(&ours(200.0, false, 1000))));
        // nothing here: trakt's, unless it's hardly begun or as good as done
        assert!(wins(&paused(0.6, 1), None));
        assert!(!wins(&paused(0.01, 9000), None));
        assert!(!wins(&paused(0.95, 9000), Some(&ours(200.0, false, 1000))));
        // finished here, begun again elsewhere
        assert!(wins(&paused(0.3, 9000), Some(&ours(1000.0, true, 1000))));
        let r = row(&paused(0.6, 5000), 1000.0, Some(ours(200.0, false, 1000))).unwrap();
        assert_eq!((r.position.round(), r.updated, r.completed), (590.0, 5000, false));
        assert!(row(&paused(0.6, 5000), 0.0, None).is_none());
    }

    #[test]
    fn finished_elsewhere_ends_it_here() {
        let watched = |at| Theirs { share: None, ..paused(0.0, at) };
        assert!(wins(&watched(5000), Some(&ours(200.0, false, 1000))));
        // watched long ago and begun again here since
        assert!(!wins(&watched(500), Some(&ours(200.0, false, 1000))));
        assert!(!wins(&watched(5000), Some(&ours(1000.0, true, 1000))));
        assert!(!wins(&watched(5000), None));
        let r = row(&watched(5000), 0.0, Some(ours(200.0, false, 1000))).unwrap();
        assert_eq!((r.completed, r.updated, r.title.as_deref()), (true, 5000, Some("The Matrix")));
        // paused, then watched to the end: the last one counts
        assert_eq!(last_words(vec![paused(0.5, 10), watched(20)]), vec![watched(20)]);
    }

    #[test]
    fn a_spot_older_than_the_end_here_is_outdated() {
        let v = json!({ "kind": "movie", "id": 603, "progress": 0.5, "pausedAt": "1970-01-01T00:16:40.000Z" });
        assert!(outdated(&v, Some(&ours(1000.0, true, 2000))));
        assert!(!outdated(&v, Some(&ours(1000.0, true, 100))));
        assert!(!outdated(&v, None));
        let ep = json!({ "kind": "episode", "show": 85552, "season": 3, "episode": 4, "watchedAt": 77 });
        let t = theirs(&ep, true).unwrap();
        assert_eq!((t.key, t.at, t.share), (store::episode_key(85552, 3, 4), 77, None));
    }
}
