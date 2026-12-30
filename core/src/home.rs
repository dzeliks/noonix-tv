use crate::store;
use crate::tmdb;
use crate::trakt::Account;
use anyhow::{bail, Result};
use serde_json::{json, Value};

/// the library's row: a phone, tablet or tv box is a device, not a pc
const LOCAL: &str = if cfg!(any(target_os = "android", target_os = "ios")) { "On This Device" } else { "On This PC" };

/// the home rows: yours first, then each service, what's popular everywhere last
pub fn rows() -> Value {
    json!([
        { "id": "upnext",        "title": "Up Next",          "style": "episode" },
        { "id": "continue",      "title": "Continue Watching", "style": "landscape" },
        { "id": "recent",        "title": "Recently Played",  "style": "poster" },
        { "id": "library",       "title": LOCAL,       "style": "poster" },
        { "id": "netflix-tv",    "title": "Netflix Shows",    "style": "poster", "brand": "netflix" },
        { "id": "netflix-movie", "title": "Netflix Movies",   "style": "poster", "brand": "netflix" },
        { "id": "max-tv",        "title": "Max Shows",        "style": "poster", "brand": "max" },
        { "id": "max-movie",     "title": "Max Movies",       "style": "poster", "brand": "max" },
        { "id": "disney-tv",     "title": "Disney+ Shows",    "style": "poster", "brand": "disney" },
        { "id": "disney-movie",  "title": "Disney+ Movies",   "style": "poster", "brand": "disney" },
        { "id": "apple-tv",      "title": "Apple TV Shows",   "style": "poster", "brand": "apple" },
        { "id": "apple-movie",   "title": "Apple TV Movies",  "style": "poster", "brand": "apple" },
        { "id": "popular-tv",    "title": "Popular TV Shows", "style": "poster" },
        { "id": "popular-movie", "title": "Popular Movies",   "style": "poster" },
    ])
}

pub fn movie_rows() -> Value {
    json!([
        { "id": "continue-movie",    "title": "Continue Watching",    "style": "landscape" },
        { "id": "library-movie",     "title": LOCAL,                  "style": "poster" },
        { "id": "trending-movie",    "title": "Trending",             "style": "poster" },
        { "id": "netflix-movie",     "title": "Netflix",              "style": "poster", "brand": "netflix" },
        { "id": "max-movie",         "title": "Max",                  "style": "poster", "brand": "max" },
        { "id": "disney-movie",      "title": "Disney+",              "style": "poster", "brand": "disney" },
        { "id": "apple-movie",       "title": "Apple TV",             "style": "poster", "brand": "apple" },
        { "id": "genre-movie-28",    "title": "Action",               "style": "poster" },
        { "id": "genre-movie-35",    "title": "Comedy",               "style": "poster" },
        { "id": "genre-movie-18",    "title": "Drama",                "style": "poster" },
        { "id": "genre-movie-53",    "title": "Thriller",             "style": "poster" },
        { "id": "genre-movie-878",   "title": "Science Fiction",      "style": "poster" },
        { "id": "genre-movie-27",    "title": "Horror",               "style": "poster" },
        { "id": "genre-movie-12",    "title": "Adventure",            "style": "poster" },
        { "id": "genre-movie-10751", "title": "Family",               "style": "poster" },
        { "id": "genre-movie-16",    "title": "Animation",            "style": "poster" },
        { "id": "genre-movie-80",    "title": "Crime",                "style": "poster" },
        { "id": "genre-movie-10749", "title": "Romance",              "style": "poster" },
        { "id": "popular-movie",     "title": "Popular",              "style": "poster" },
    ])
}

pub fn show_rows() -> Value {
    json!([
        { "id": "upnext",            "title": "Up Next",              "style": "episode" },
        { "id": "library-show",      "title": LOCAL,                  "style": "poster" },
        { "id": "trending-tv",       "title": "Trending",             "style": "poster" },
        { "id": "netflix-tv",        "title": "Netflix",              "style": "poster", "brand": "netflix" },
        { "id": "max-tv",            "title": "Max",                  "style": "poster", "brand": "max" },
        { "id": "disney-tv",         "title": "Disney+",              "style": "poster", "brand": "disney" },
        { "id": "apple-tv",          "title": "Apple TV",             "style": "poster", "brand": "apple" },
        { "id": "genre-tv-18",       "title": "Drama",                "style": "poster" },
        { "id": "genre-tv-35",       "title": "Comedy",               "style": "poster" },
        { "id": "genre-tv-80",       "title": "Crime",                "style": "poster" },
        { "id": "genre-tv-10765",    "title": "Sci-Fi & Fantasy",     "style": "poster" },
        { "id": "genre-tv-10759",    "title": "Action & Adventure",   "style": "poster" },
        { "id": "genre-tv-9648",     "title": "Mystery",              "style": "poster" },
        { "id": "genre-tv-16",       "title": "Animation",            "style": "poster" },
        { "id": "genre-tv-10751",    "title": "Family",               "style": "poster" },
        { "id": "genre-tv-99",       "title": "Documentary",          "style": "poster" },
        { "id": "popular-tv",        "title": "Popular",              "style": "poster" },
    ])
}

/// pages a catalog row goes to (tmdb's 20 each): 100 titles
pub const ROW_PAGES: u32 = 5;

/// one page of a row. the personal rows and the library come whole on page 1; past it they're empty
pub async fn row(profile: i64, id: &str, page: u32) -> Result<Value> {
    let kind = |k: &str| if k == "tv" { "show" } else { "movie" };
    if profile == 0 && matches!(id, "upnext" | "continue" | "continue-movie" | "recent") {
        return Ok(json!([]));
    }
    let page = page.max(1);
    let catalog = !matches!(id, "upnext" | "continue" | "continue-movie" | "recent" | "library" | "library-movie" | "library-show");
    if page > 1 && (!catalog || page > ROW_PAGES) {
        return Ok(json!([]));
    }
    Ok(match id {
        "upnext" => up_next(profile).await?,
        "continue" => continue_watching(profile, None).await?,
        "continue-movie" => continue_watching(profile, Some("movie")).await?,
        "recent" => recently_played(profile).await?,
        "library" => Value::Array(enrich_all(crate::library::items(None).await?).await),
        "library-movie" => Value::Array(enrich_all(crate::library::items(Some("movie")).await?).await),
        "library-show" => Value::Array(enrich_all(crate::library::items(Some("show")).await?).await),
        _ => {
            let parts: Vec<&str> = id.split('-').collect();
            match parts.as_slice() {
                ["popular", k] => tmdb::popular(kind(k), page).await?,
                ["trending", k] => tmdb::trending(kind(k), page).await?,
                ["toprated", k] => tmdb::top_rated(kind(k), page).await?,
                ["netflix", k] => tmdb::discover(kind(k), Some(tmdb::NETFLIX), None, page).await?,
                ["max", k] => tmdb::discover(kind(k), Some(tmdb::MAX), None, page).await?,
                ["disney", k] => tmdb::discover(kind(k), Some(tmdb::DISNEY), None, page).await?,
                ["apple", k] => tmdb::discover(kind(k), Some(tmdb::APPLE), None, page).await?,
                ["genre", k, g] => tmdb::discover(kind(k), None, g.parse().ok(), page).await?,
                _ => bail!("unknown row {id}"),
            }
        }
    })
}

/// the big picture's own titles while nothing is picked: what's trending, popular and on each service in a new
/// order every time. home mixes films and shows, the other two pages keep to their kind
pub async fn mix(page: &str) -> Result<Value> {
    let kinds: &[&str] = match page {
        "movies" => &["movie"],
        "shows" => &["show"],
        _ => &["show", "movie"],
    };
    let lists = futures::future::join_all(kinds.iter().map(|k| async move {
        let on = |service| tmdb::discover(k, Some(service), None, 1);
        let (t, p, q, n, m, d, a) = tokio::join!(
            tmdb::trending(k, 1), tmdb::popular(k, 1), tmdb::popular(k, 2),
            on(tmdb::NETFLIX), on(tmdb::MAX), on(tmdb::DISNEY), on(tmdb::APPLE)
        );
        [t, p, q, n, m, d, a]
    }))
    .await;
    let mut mixed = Vec::new();
    for l in lists {
        // one page missing is fine, none at all is an error
        if l.iter().all(Result::is_err) {
            return l.into_iter().next().unwrap();
        }
        let mut l = worth_showing(l.into_iter().flatten().filter_map(|v| v.as_array().cloned()).flatten().collect());
        shuffle(&mut l);
        mixed.push(l);
    }
    Ok(Value::Array(take_turns(mixed)))
}

/// a title once, with a wide picture and a story, that enough people know (tmdb's popular lists hold plenty
/// nobody has heard of; a new one has few votes yet); no talk shows, news or soaps
fn worth_showing(list: Vec<Value>) -> Vec<Value> {
    let mut seen = std::collections::HashSet::new();
    let new = i64::from(chrono::Datelike::year(&chrono::Utc::now())) - 1;
    list.into_iter()
        .filter(|v| {
            let text = |k: &str| v.get(k).and_then(Value::as_str).is_some_and(|s| !s.is_empty());
            let daily = v.get("genres").and_then(Value::as_array).is_some_and(|g| g.iter().any(|g| matches!(g.as_str(), Some("Talk" | "News" | "Soap"))));
            let num = |k: &str| v.get(k).and_then(Value::as_i64).unwrap_or(0);
            let known = num("votes") >= if num("year") >= new { 100 } else { 1000 };
            known && text("backdrop") && text("overview") && !daily && v.get("id").and_then(Value::as_i64).is_some_and(|id| seen.insert(id))
        })
        .collect()
}

fn shuffle<T>(l: &mut [T]) {
    for i in (1..l.len()).rev() {
        let r = getrandom::u32().unwrap_or(0) as usize;
        l.swap(i, r % (i + 1));
    }
}

/// one of each list after the other, what's left of the longer one at the end
fn take_turns(lists: Vec<Vec<Value>>) -> Vec<Value> {
    let mut its: Vec<_> = lists.into_iter().map(Vec::into_iter).collect();
    let mut out = Vec::new();
    loop {
        let had = out.len();
        out.extend(its.iter_mut().filter_map(Iterator::next));
        if out.len() == had {
            return out;
        }
    }
}

/// still, show art and runtime for an episode card
async fn enrich_episode(mut e: Value) -> Value {
    let Some(show) = e.get("show").and_then(Value::as_i64) else { return e };
    let season = e.get("season").and_then(Value::as_i64).unwrap_or(0);
    let number = e.get("episode").and_then(Value::as_i64).unwrap_or(0);
    let (art, season_v) = tokio::join!(tmdb::art("show", show), tmdb::season(show, season));
    let o = e.as_object_mut().unwrap();
    if let Ok(a) = art {
        for k in ["poster", "backdrop", "genres", "rating", "overview", "title"] {
            if let Some(v) = a.get(k) {
                let key = if k == "title" { "showTitle" } else if k == "overview" { "showOverview" } else { k };
                if o.get(key).is_none_or(Value::is_null) {
                    o.insert(key.into(), v.clone());
                }
            }
        }
    }
    if let Ok(sv) = season_v {
        if let Some(ep) = sv
            .get("episodes")
            .and_then(Value::as_array)
            .and_then(|a| a.iter().find(|x| x.get("episode").and_then(Value::as_i64) == Some(number)))
        {
            for k in ["still", "runtime", "overview", "airDate", "episodeTitle"] {
                if let Some(v) = ep.get(k) {
                    if o.get(k).is_none_or(Value::is_null) {
                        o.insert(k.into(), v.clone());
                    }
                }
            }
        }
    }
    e
}

/// search without tmdb (offline): the titles on this pc whose name has what was typed
pub async fn local_search(query: &str) -> Vec<Value> {
    let q = plain(query);
    if q.is_empty() {
        return Vec::new();
    }
    let Ok(items) = crate::library::items(None).await else { return Vec::new() };
    enrich_all(items)
        .await
        .into_iter()
        .filter(|it| {
            let t = it.get("title").and_then(Value::as_str).or_else(|| it.get("name").and_then(Value::as_str)).unwrap_or("");
            plain(t).contains(&q)
        })
        .collect()
}

/// lowercase words, punctuation gone: "Harry Potter: the..." and "harry potter the" meet
fn plain(s: &str) -> String {
    s.to_lowercase().split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()).collect::<Vec<_>>().join(" ")
}

async fn enrich_all(items: Vec<Value>) -> Vec<Value> {
    use futures::stream::{self, StreamExt};
    stream::iter(items)
        .map(|it| async move {
            let kind = it.get("kind").and_then(Value::as_str).unwrap_or("").to_owned();
            match kind.as_str() {
                "episode" => enrich_episode(it).await,
                "movie" | "show" => enrich_title(&kind, it).await,
                _ => it,
            }
        })
        .buffered(8)
        .collect()
        .await
}

async fn enrich_title(kind: &str, mut it: Value) -> Value {
    let Some(id) = it.get("id").and_then(Value::as_i64) else { return it };
    if let Ok(a) = tmdb::art(kind, id).await {
        let o = it.as_object_mut().unwrap();
        for (k, v) in a {
            if o.get(&k).is_none_or(Value::is_null) {
                o.insert(k, v);
            }
        }
    }
    it
}

/// local progress overrides trakt's (it is newer while noonix tv is the player)
fn merge_local(items: &mut [Value], local: &[store::Progress]) {
    for it in items.iter_mut() {
        let key = match it.get("kind").and_then(Value::as_str) {
            Some("episode") => store::episode_key(
                it.get("show").and_then(Value::as_i64).unwrap_or(0),
                it.get("season").and_then(Value::as_i64).unwrap_or(0),
                it.get("episode").and_then(Value::as_i64).unwrap_or(0),
            ),
            Some("movie") => store::movie_key(it.get("id").and_then(Value::as_i64).unwrap_or(0)),
            _ => continue,
        };
        if let Some(p) = local.iter().find(|p| p.key == key) {
            if p.duration > 0.0 {
                it["progress"] = json!(p.position / p.duration);
                it["position"] = json!(p.position);
                it["duration"] = json!(p.duration);
            }
        }
    }
}

pub async fn dismissed(profile: i64) -> Vec<String> {
    store::with(move |c| store::get_setting(c, &format!("profile:{profile}"), "dismissed"))
        .await
        .ok()
        .flatten()
        .and_then(|v| serde_json::from_value(v).ok())
        .unwrap_or_default()
}

fn dismiss_key(it: &Value) -> String {
    match it.get("kind").and_then(Value::as_str) {
        Some("episode") => format!("show:{}", it.get("show").and_then(Value::as_i64).unwrap_or(0)),
        Some(k) => format!("{k}:{}", it.get("id").and_then(Value::as_i64).unwrap_or(0)),
        None => String::new(),
    }
}

/// how long home waits for trakt before it goes on with this device's own
const TRAKT_WAIT: std::time::Duration = std::time::Duration::from_secs(3);

pub async fn up_next(profile: i64) -> Result<Value> {
    let there = crate::meet::trakt(profile, TRAKT_WAIT).await;
    up_next_with(profile, there).await
}

async fn up_next_with(profile: i64, trakt: bool) -> Result<Value> {
    let local = store::with(move |c| store::in_progress(c, profile, 200)).await?;
    let gone = dismissed(profile).await;
    let acc = if trakt { Account::for_reads(profile).await? } else { None };
    let mut items = match acc {
        // the first time it asks for every show, that takes a while
        Some(acc) => match tokio::time::timeout(4 * TRAKT_WAIT, acc.up_next(20)).await {
            Ok(Ok(v)) => v,
            _ => local_up_next(profile).await?,
        },
        None => local_up_next(profile).await?,
    };
    // up next owns the episodes: one card a show, the one half watched here if it's newer than the
    // one trakt (or the last watched) suggests, and shows only begun here (trakt lists a show once
    // an episode of it is done)
    let mut partial: Vec<&store::Progress> = local
        .iter()
        .filter(|p| p.kind == "episode" && p.season.unwrap_or(0) > 0 && (0.02..0.92).contains(&(p.position / p.duration.max(1.0))))
        .collect();
    partial.sort_by_key(|p| std::cmp::Reverse(p.updated));
    for p in partial {
        let (s, e) = (p.season.unwrap_or(0), p.episode.unwrap_or(0));
        let at = |it: &Value| (it.get("season").and_then(Value::as_i64).unwrap_or(0), it.get("episode").and_then(Value::as_i64).unwrap_or(0));
        match items.iter_mut().find(|it| it.get("show").and_then(Value::as_i64) == Some(p.tmdb)) {
            Some(it) if at(it) < (s, e) => *it = json!({ "kind": "episode", "show": p.tmdb, "season": s, "episode": e }),
            Some(_) => {}
            None => items.push(json!({ "kind": "episode", "show": p.tmdb, "season": s, "episode": e })),
        }
    }
    items.retain(|it| !gone.contains(&dismiss_key(it)));
    merge_local(&mut items, &local);
    // the show watched last comes first: trakt's watch / pause or noonix tv's own play, whichever is newer
    let recent = store::with(move |c| store::recent_shows(c, profile, 200)).await.unwrap_or_default();
    for it in items.iter_mut() {
        let show = it.get("show").and_then(Value::as_i64).unwrap_or(0);
        let ours = recent.iter().find(|r| r.0 == show).map(|r| r.3).unwrap_or(0);
        let theirs = it.get("lastActivity").and_then(Value::as_i64).unwrap_or(0);
        it["lastActivity"] = json!(ours.max(theirs));
    }
    items.sort_by_key(|it| std::cmp::Reverse(it.get("lastActivity").and_then(Value::as_i64).unwrap_or(0)));
    Ok(Value::Array(enrich_all(items).await))
}

/// next unwatched episode of locally watched shows (profiles without trakt)
async fn local_up_next(profile: i64) -> Result<Vec<Value>> {
    let recent = store::with(move |c| store::recent_shows(c, profile, 20)).await?;
    let mut out = Vec::new();
    for (show, season, episode, _) in recent {
        let key = store::episode_key(show, season, episode);
        let done = store::with(move |c| Ok(store::get_progress(c, profile, &key)?.is_some_and(|p| p.completed))).await?;
        let (s, e) = if done { next_episode(show, season, episode).await.unwrap_or((0, 0)) } else { (season, episode) };
        if s > 0 {
            out.push(json!({ "kind": "episode", "show": show, "season": s, "episode": e }));
        }
    }
    Ok(out)
}

/// next aired episode after s/e, rolling into the next season
pub async fn next_episode(show: i64, season: i64, episode: i64) -> Option<(i64, i64)> {
    let today = chrono::Utc::now().format("%Y-%m-%d").to_string();
    let aired = |e: &Value| e.get("airDate").and_then(Value::as_str).is_some_and(|d| d <= today.as_str());
    let cur = tmdb::season(show, season).await.ok()?;
    if let Some(n) = cur
        .get("episodes")
        .and_then(Value::as_array)?
        .iter()
        .find(|e| e.get("episode").and_then(Value::as_i64) == Some(episode + 1) && aired(e))
    {
        return Some((season, n.get("episode").and_then(Value::as_i64)?));
    }
    let next = tmdb::season(show, season + 1).await.ok()?;
    let first = next.get("episodes").and_then(Value::as_array)?.first()?;
    aired(first).then_some((season + 1, first.get("episode").and_then(Value::as_i64)?))
}

pub async fn continue_watching(profile: i64, only: Option<&str>) -> Result<Value> {
    let there = crate::meet::trakt(profile, TRAKT_WAIT).await;
    let local = store::with(move |c| store::in_progress(c, profile, 50)).await?;
    let gone = dismissed(profile).await;
    let mut items: Vec<Value> = Vec::new();
    let mut seen = std::collections::HashSet::new();
    // local first: what trakt had newer is among them already
    for p in &local {
        let it = if p.kind == "movie" {
            json!({ "kind": "movie", "id": p.tmdb, "progress": p.position / p.duration.max(1.0), "position": p.position, "duration": p.duration })
        } else {
            json!({ "kind": "episode", "show": p.tmdb, "season": p.season, "episode": p.episode,
                    "progress": p.position / p.duration.max(1.0), "position": p.position, "duration": p.duration })
        };
        if seen.insert(p.key.clone()) {
            items.push(it);
        }
    }
    let acc = if there { Account::for_reads(profile).await? } else { None };
    if let Some(acc) = acc {
        for it in acc.playback().await.unwrap_or_default() {
            let key = match it.get("kind").and_then(Value::as_str) {
                Some("movie") => store::movie_key(it.get("id").and_then(Value::as_i64).unwrap_or(0)),
                _ => store::episode_key(
                    it.get("show").and_then(Value::as_i64).unwrap_or(0),
                    it.get("season").and_then(Value::as_i64).unwrap_or(0),
                    it.get("episode").and_then(Value::as_i64).unwrap_or(0),
                ),
            };
            let k = key.clone();
            let ours = store::with(move |c| store::get_progress(c, profile, &k)).await.unwrap_or(None);
            if !crate::meet::outdated(&it, ours.as_ref()) && seen.insert(key) {
                items.push(it);
            }
        }
    }
    // episodes are up next's (resumed there, with their bar): here only those of a show it doesn't
    // have (dismissed from it, or trakt's paused ones of a show it left out)
    let shows: std::collections::HashSet<i64> = up_next_with(profile, there)
        .await
        .ok()
        .and_then(|v| v.as_array().cloned())
        .unwrap_or_default()
        .iter()
        .filter_map(|e| e.get("show")?.as_i64())
        .collect();
    items.retain(|it| it.get("kind").and_then(Value::as_str) != Some("episode") || !it.get("show").and_then(Value::as_i64).is_some_and(|s| shows.contains(&s)));
    items.retain(|it| {
        let p = it.get("progress").and_then(Value::as_f64).unwrap_or(0.0);
        (0.02..0.92).contains(&p)
            && !gone.contains(&dismiss_key(it))
            && only.is_none_or(|k| it.get("kind").and_then(Value::as_str) == Some(k))
    });
    items.truncate(20);
    Ok(Value::Array(enrich_all(items).await))
}

pub async fn recently_played(profile: i64) -> Result<Value> {
    let gone = dismissed(profile).await;
    let mut items = match Account::for_reads(profile).await? {
        Some(acc) => acc.shows_in_progress(20).await?,
        None => {
            let recent = store::with(move |c| store::recent_shows(c, profile, 20)).await?;
            recent.into_iter().map(|(show, ..)| json!({ "kind": "show", "id": show })).collect()
        }
    };
    items.retain(|it| !gone.contains(&dismiss_key(it)));
    Ok(Value::Array(enrich_all(items).await))
}

/// remove from up next / recently played / continue watching (trakt + local)
/// hidden here only, from up next, continue watching and recently played: trakt never hears of it
/// and search and recommendations don't look at this list. playing the title again brings it back
pub async fn dismiss(profile: i64, item: &Value, undo: bool) -> Result<()> {
    let key = dismiss_key(item);
    let mut gone = dismissed(profile).await;
    if undo {
        gone.retain(|k| k != &key);
    } else if !gone.contains(&key) {
        gone.push(key);
    }
    let v = json!(gone);
    store::with(move |c| store::set_setting(c, &format!("profile:{profile}"), "dismissed", &v)).await
}

/// it's being watched again, wherever it was started from
pub async fn played_again(profile: i64, kind: &str, tmdb: i64) -> Result<()> {
    let key = played_key(kind, tmdb);
    let gone = dismissed(profile).await;
    if !gone.contains(&key) {
        return Ok(());
    }
    let v = json!(gone.into_iter().filter(|k| k != &key).collect::<Vec<_>>());
    store::with(move |c| store::set_setting(c, &format!("profile:{profile}"), "dismissed", &v)).await
}

fn played_key(kind: &str, tmdb: i64) -> String {
    format!("{}:{tmdb}", if kind == "episode" { "show" } else { kind })
}

/// in the library = noonix tv's watchlist or the profile's trakt watchlist
pub async fn in_library(profile: i64, kind: &str, tmdb: i64) -> Result<bool> {
    validate_library_target(kind, tmdb)?;
    let kind = kind.to_owned();
    let k = kind.clone();
    let local = store::with(move |c| store::watchlist(c, profile)).await?;
    if local.iter().any(|(lk, id)| *lk == k && *id == tmdb) {
        return Ok(true);
    }
    if let Some(acc) = Account::for_reads(profile).await? {
        let list = acc.watchlist().await?;
        return Ok(list.iter().any(|w| w.get("kind").and_then(Value::as_str) == Some(&kind) && w.get("id").and_then(Value::as_i64) == Some(tmdb)));
    }
    Ok(false)
}

/// trakt first: when it refuses, nothing changes here either
pub async fn set_library(profile: i64, kind: &str, tmdb: i64, on: bool) -> Result<()> {
    validate_library_target(kind, tmdb)?;
    if let Some(acc) = Account::for_reads(profile).await? {
        acc.set_watchlist(kind, tmdb, on).await?;
    }
    let kind = kind.to_owned();
    store::with(move |c| store::set_watchlist(c, profile, &kind, tmdb, on)).await?;
    Ok(())
}

fn validate_library_target(kind: &str, tmdb: i64) -> Result<()> {
    if !matches!(kind, "movie" | "show") || tmdb <= 0 {
        bail!("invalid library title");
    }
    Ok(())
}

pub async fn library(profile: i64, section: &str) -> Result<Value> {
    let mut items = match section {
        "watchlist" => store::with(move |c| store::watchlist(c, profile))
            .await?
            .into_iter()
            .map(|(kind, id)| json!({ "kind": kind, "id": id }))
            .collect(),
        "history" => store::with(move |c| store::history(c, profile, 100)).await?,
        // the files on this pc: no trakt side
        "files" => return Ok(json!({ "items": enrich_all(crate::library::items(None).await?).await, "traktUnavailable": false })),
        _ => bail!("unknown library section"),
    };
    let mut unavailable = false;
    if let Some(acc) = Account::for_reads(profile).await? {
        let remote = if section == "history" { acc.history().await } else { acc.watchlist().await };
        match remote {
            Ok(remote) => items.extend(remote),
            Err(e) if items.is_empty() => return Err(e),
            Err(_) => unavailable = true,
        }
    }
    let items = merge_library(items, section == "history");
    Ok(json!({ "items": enrich_all(items).await, "traktUnavailable": unavailable }))
}

fn merge_library(mut items: Vec<Value>, history: bool) -> Vec<Value> {
    if history {
        items.sort_by_key(|it| std::cmp::Reverse(it.get("watchedAt").and_then(Value::as_i64).unwrap_or(0)));
    }
    let mut seen = std::collections::HashSet::new();
    items.retain(|it| {
        let kind = it.get("kind").and_then(Value::as_str).unwrap_or("");
        let id = it.get(if kind == "episode" { "show" } else { "id" }).and_then(Value::as_i64).unwrap_or(0);
        let s = it.get("season").and_then(Value::as_i64).unwrap_or(0);
        let e = it.get("episode").and_then(Value::as_i64).unwrap_or(0);
        id > 0 && matches!(kind, "movie" | "show" | "episode") && seen.insert((kind.to_owned(), id, s, e))
    });
    if history {
        items.truncate(100);
    }
    items
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_mix_keeps_good_pictures_and_takes_turns() {
        let v = |id: i64, back: &str, genre: &str| json!({"id": id, "backdrop": back, "overview": "x", "genres": [genre], "votes": 1500, "year": 2011});
        let shows = worth_showing(vec![v(1, "a", "Drama"), v(1, "a", "Drama"), v(2, "", "Drama"), v(3, "a", "Talk"), v(4, "a", "Crime")]);
        assert_eq!(shows.len(), 2);
        let year = chrono::Datelike::year(&chrono::Utc::now());
        let few = |year: i32| json!({"id": 9, "backdrop": "a", "overview": "x", "votes": 130, "year": year});
        assert_eq!((worth_showing(vec![few(1970)]).len(), worth_showing(vec![few(year)]).len()), (0, 1));
        let mut films = vec![v(5, "a", "War"), v(6, "a", "War"), v(7, "a", "War")];
        shuffle(&mut films);
        assert_eq!(films.len(), 3);
        let ids: Vec<i64> = take_turns(vec![shows, films]).iter().map(|x| x["id"].as_i64().unwrap()).collect();
        assert_eq!((ids[0], ids[2], ids.len()), (1, 4, 5));
        assert!(ids[1] > 4 && ids[3] > 4 && ids[4] > 4);
    }

    #[test]
    fn offline_search_matches_titles_loosely() {
        assert_eq!(plain("Harry Potter and the Philosopher's Stone"), "harry potter and the philosopher s stone");
        assert!(plain("Harry.Potter.2001.1080p").contains(&plain("harry potter")));
        assert!(plain("Šuplja Kosa").contains(&plain("šuplja")));
        assert_eq!(plain("  --  "), "");
    }

    #[test]
    fn library_keeps_media_types_and_distinct_episodes() {
        let items = vec![
            json!({"kind":"show","id":1}), json!({"kind":"movie","id":1}),
            json!({"kind":"show","id":1}), json!({"kind":"show","id":null}),
            json!({"kind":"episode","show":1,"season":1,"episode":1,"watchedAt":5}),
            json!({"kind":"episode","show":1,"season":1,"episode":1,"watchedAt":10}),
            json!({"kind":"episode","show":1,"season":1,"episode":2,"watchedAt":7}),
        ];
        let merged = merge_library(items, true);
        assert_eq!(merged.len(), 4);
        assert_eq!(merged[0]["watchedAt"], 10);
        assert_eq!(merged[1]["episode"], 2);
        assert!(validate_library_target("episode", 1).is_err());
        assert!(validate_library_target("show", 0).is_err());
    }

    #[test]
    fn local_progress_wins() {
        let p = |key: &str, position: f64, duration: f64| store::Progress {
            key: key.into(), kind: String::new(), tmdb: 0, imdb: None, season: None, episode: None, title: None,
            position, duration, completed: false, updated: 0,
        };
        let mut items = vec![
            json!({ "kind": "episode", "show": 85552, "season": 3, "episode": 4, "progress": 0.1 }),
            json!({ "kind": "movie", "id": 603, "progress": 0.2 }),
            json!({ "kind": "movie", "id": 604, "progress": 0.3 }),
            json!({ "kind": "show", "id": 1 }),
        ];
        let local = vec![p(&store::episode_key(85552, 3, 4), 1800.0, 3600.0), p(&store::movie_key(603), 10.0, 0.0)];
        merge_local(&mut items, &local);
        assert_eq!(items[0]["progress"], json!(0.5));
        assert_eq!(items[0]["position"], json!(1800.0));
        // no duration yet: keep trakt's
        assert_eq!(items[1]["progress"], json!(0.2));
        assert_eq!(items[2]["progress"], json!(0.3));
        assert!(items[3].get("progress").is_none());
    }

    #[test]
    fn dismiss_keys() {
        // an episode hides its whole show from the row
        assert_eq!(dismiss_key(&json!({ "kind": "episode", "show": 85552, "season": 3 })), "show:85552");
        assert_eq!(dismiss_key(&json!({ "kind": "movie", "id": 603 })), "movie:603");
        assert_eq!(dismiss_key(&json!({})), "");
    }

    #[test]
    fn playing_clears_the_key_a_dismissal_wrote() {
        // any episode of a dismissed show brings the show back
        let episode = json!({ "kind": "episode", "show": 85552, "season": 3 });
        assert_eq!(dismiss_key(&episode), played_key("episode", 85552));
        let recent = json!({ "kind": "show", "id": 85552 });
        assert_eq!(dismiss_key(&recent), played_key("episode", 85552));
        assert_eq!(dismiss_key(&json!({ "kind": "movie", "id": 603 })), played_key("movie", 603));
    }
}
