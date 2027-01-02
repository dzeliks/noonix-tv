// one playback session: resume, progress, scrobble, skip segments, next episode, tv side effects.
// c++ owns mpv and reports open -> loaded -> tick... -> stop; everything here is bookkeeping
use crate::addons::{self, Query};
use crate::ranking;
use crate::skip::{self, Segment};
use crate::store::{self, Progress};
use crate::stremio::Stream;
use crate::system::{self, ModeSwitch};
use crate::matches::{self, Rel, Sub};
use crate::preflight::{self, Look};
use crate::{app, beside, home, subtitles, tmdb, trakt};
use std::collections::HashSet;
use anyhow::{Context, Result};
use once_cell::sync::Lazy;
use serde::Serialize;
use serde_json::{json, Value};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Instant;
use tokio::sync::Mutex;

const SAVE_EVERY_SECS: u64 = 10;
const HEARTBEAT_SECS: u64 = 300;
const COMPLETED: f64 = 0.90;
const NEXT_AT: f64 = 0.70;
const OUTRO_GUESS_SECS: f64 = 50.0;
/// shorter than this, a "movie" or "episode" is a debrid error clip ("unexpected provider response")
const DUD_SECS: f64 = 90.0;
/// a file that isn't the video, or can't be played, is left alone this long
const DEAD_SECS: i64 = 12 * 3600;
/// "watched to the end" counts as a quiet good only for a real file
const REAL_SECS: f64 = 300.0;
/// the online subtitles wait this long for the ones next to the video (a share can be slow)
const DISK_WAIT: std::time::Duration = std::time::Duration::from_secs(5);

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Item {
    pub kind: String, // movie | episode
    pub tmdb: i64,    // movie id or show id
    pub imdb: Option<String>,
    pub season: Option<i64>,
    pub episode: Option<i64>,
    pub title: String,
    pub subtitle: Option<String>,
    pub episode_title: Option<String>,
    pub logo: Value,
    pub backdrop: Value,
    pub still: Value,
    pub year: Value,
    pub original_language: Option<String>,
}

impl Item {
    fn key(&self) -> String {
        match (self.season, self.episode) {
            (Some(s), Some(e)) if self.kind == "episode" => store::episode_key(self.tmdb, s, e),
            _ => store::movie_key(self.tmdb),
        }
    }
    fn trakt_target(&self) -> Value {
        let kind = if self.kind == "episode" { "show" } else { "movie" };
        trakt::target(kind, self.tmdb, self.imdb.as_deref(), self.season, self.episode)
    }
}

struct Session {
    id: u64,
    profile: i64,
    item: Item,
    position: f64,
    duration: f64,
    paused: bool,
    started: bool,
    last_save: Instant,
    last_heartbeat: Instant,
    mode: Option<ModeSwitch>,
    output: String,
    leds: bool,
    segments: Vec<Segment>,
    next_asked: bool,
    next: Option<Value>,
    release: subtitles::Release,
    stream: Stream,
    rel: Rel,
    /// the subtitle on screen (none = off)
    sub: Option<Sub>,
    /// every external subtitle handed to the player, by path
    ext: Vec<subtitles::Found>,
    tried_subs: HashSet<String>,
    /// the subtitles menu's order, kept once shown: a line never moves while this plays
    sub_order: Vec<String>,
    /// "other subtitles" switched by hand: the next one the player puts on is the viewer's pick
    sub_by_hand: bool,
    /// the viewer picked subtitles (or off) while this plays: nothing found later goes over it
    sub_touched: bool,
    /// the language of the file next to the video that went on by itself ("" = nobody can tell)
    disk_on: Option<String>,
    reported: bool,
    /// an error clip, not the title: nothing saved or scrobbled for it
    dud: bool,
    /// its length was known once and looked at for that
    dud_checked: bool,
    /// the subtitles noonix put on by itself: found for the preferences, or the first one on
    auto_subs: HashSet<String>,
    sub_seen: bool,
    /// waits for the internet while playing (not after a seek), and how long they took in all
    stalls: u32,
    stalled: f64,
    /// a lower quality was suggested for this title already
    slow_said: bool,
    /// the source was picked by hand: kept as this title's file as soon as it plays
    picked: bool,
    /// its link answered with a video
    answered: bool,
    /// the subtitle delay the core knows of (applied or kept); a different one at stop was set by hand
    delay_ms: i64,
}

/// why playback isn't smooth, from what the player saw: "net" (it keeps waiting for data) or
/// "device" (data's there, frames are dropped). none while it's fine
fn verdict(stalls: u32, stalled: f64, dropped: u64, frames: u64) -> Option<&'static str> {
    if stalls >= 3 || stalled >= 12.0 {
        Some("net")
    } else if stalls == 0 && frames >= 1500 && dropped * 20 > frames {
        Some("device")
    } else {
        None
    }
}

// sources already tried for one title ("picture or sound problem" moves on, never back)
/// per title: the files tried, and (resolution, size) of each so the same encode under another name counts too
#[allow(clippy::type_complexity)]
static TRIED_SOURCES: Lazy<Mutex<(String, HashSet<String>, Vec<(u32, u64)>)>> = Lazy::new(|| Mutex::new((String::new(), HashSet::new(), Vec::new())));

/// another scraper's name for a file already tried: same resolution, size within 0.5 %
fn same_copy(s: &Stream, tried: &[(u32, u64)]) -> bool {
    let Some(size) = s.size.filter(|n| *n > 0) else { return false };
    tried.iter().any(|(res, other)| *res == s.resolution && (size as f64 - *other as f64).abs() <= *other as f64 * 0.005)
}

static SESSION: Lazy<Mutex<Option<Session>>> = Lazy::new(|| Mutex::new(None));
static IDS: AtomicU64 = AtomicU64::new(1);

/// NOONIX_TEST=1: no refresh switching, no pad leds (tests run beside real use of the tv)
fn test_mode() -> bool {
    std::env::var_os("NOONIX_TEST").is_some_and(|v| v != "0")
}

async fn setting_on(key: &'static str) -> bool {
    setting_or(key, true).await
}

async fn setting_or(key: &'static str, default: bool) -> bool {
    store::with(move |c| store::get_setting(c, "app", key)).await.ok().flatten().and_then(|v| v.as_bool()).unwrap_or(default)
}

async fn item_for(kind: &str, tmdb_id: i64, season: Option<i64>, episode: Option<i64>) -> Result<Item> {
    let d = tmdb::details(if kind == "movie" { "movie" } else { "show" }, tmdb_id).await?;
    let s = |k: &str| d.get(k).and_then(Value::as_str).map(str::to_owned);
    let mut item = Item {
        kind: if kind == "movie" { "movie".into() } else { "episode".into() },
        tmdb: tmdb_id,
        imdb: s("imdb"),
        season,
        episode,
        title: s("title").unwrap_or_default(),
        subtitle: None,
        episode_title: None,
        logo: d.get("logo").cloned().unwrap_or(Value::Null),
        backdrop: d.get("backdrop").cloned().unwrap_or(Value::Null),
        still: Value::Null,
        year: d.get("year").cloned().unwrap_or(Value::Null),
        original_language: s("originalLanguage"),
    };
    if let (Some(se), Some(ep)) = (season, episode) {
        if let Ok(e) = tmdb::episode_details(tmdb_id, se, ep).await {
            item.episode_title = e.get("episodeTitle").and_then(Value::as_str).map(str::to_owned);
            item.still = e.get("still").cloned().unwrap_or(Value::Null);
        }
        item.subtitle = Some(match &item.episode_title {
            Some(t) => format!("S{se} · E{ep}  {t}"),
            None => format!("S{se} · E{ep}"),
        });
    }
    Ok(item)
}

/// what c++ needs to start mpv: url, headers, start point, languages, osd metadata
pub async fn open(profile: i64, args: &Value) -> Result<Value> {
    let kind = args.get("kind").and_then(Value::as_str).context("missing kind")?;
    let tmdb_id = args.get("tmdb").and_then(Value::as_i64).context("missing tmdb")?;
    let season = args.get("season").and_then(Value::as_i64);
    let episode = args.get("episode").and_then(Value::as_i64);
    let stream: Stream = serde_json::from_value(args.get("stream").cloned().context("missing stream")?)?;
    stop(&json!({ "reason": "replaced" })).await.ok();
    let url = match (&stream.url, &stream.info_hash) {
        (Some(u), _) if crate::shares::is_share(u) => crate::shares::url_for(u).await?,
        (Some(u), _) => u.clone(),
        (None, Some(h)) if store::with(|c| Ok(addons::torrents(c))).await? == Some(true) => match crate::torrent::url_for(h, stream.file_idx, &stream.sources).await {
            Ok(u) => u,
            Err(e) => {
                // nobody shares it: not the first choice again for a while
                if e.to_string() != crate::torrent::REPLACED {
                    if let Ok(item) = item_for(kind, tmdb_id, season, episode).await {
                        let rel = matches::rel_of(&item.key(), None, &stream);
                        store::with(move |c| addons::add_dead(c, &rel.title, &rel.file, 600)).await.ok();
                    }
                }
                return Err(e);
            }
        },
        (None, None) if stream.packed.is_some() => crate::usenet::url_for(stream.packed.as_ref().unwrap()).await?,
        _ => anyhow::bail!("this source has no playable address"),
    };
    let item = item_for(kind, tmdb_id, season, episode).await?;

    // explicit start (seconds) from the resume prompt, else the saved point
    let start: Option<f64> = match args.get("start") {
        Some(Value::Number(n)) => n.as_f64(),
        _ => {
            let key = item.key();
            // watched on somewhere else since home was loaded? usually known by now, never worth a long wait
            crate::meet::trakt(profile, std::time::Duration::from_millis(1500)).await;
            store::with(move |c| store::get_progress(c, profile, &key))
                .await
                .ok()
                .flatten()
                .filter(|p| !p.completed && p.position > 30.0 && p.duration > 0.0 && p.position / p.duration < COMPLETED)
                .map(|p| (p.position - 5.0).max(0.0))
        }
    };

    if item.kind == "episode" {
        // a release of another show once pinned itself here (friends -> "your friends and neighbors")
        if !stream.off_title {
            addons::remember(profile, tmdb_id, &stream).await.ok();
        }
    }
    let ident = addons::ident_of(kind, tmdb_id, season, episode).await;
    let prefs = addons::prefs(profile).await;
    let original = item.original_language.as_deref();
    let plain = stream.headers.iter().map(|(k, v)| (k.clone(), v.clone())).collect();
    let headers: Vec<String> = stream.headers.iter().map(|(k, v)| format!("{k}: {v}")).collect();
    // the mac: https through the core's own tls (relay.rs), which then sends the stream's headers itself
    let relayed = if crate::relay::wanted() { crate::relay::url_for(&url, &stream.headers).await } else { None };
    let clock = std::sync::Arc::new(crate::clock::Clock::new(&url, plain));
    let (url, headers) = match relayed {
        Some(local) => (local, Vec::new()),
        None => (url, headers),
    };

    let id = IDS.fetch_add(1, Ordering::Relaxed);
    *SESSION.lock().await = Some(Session {
        id,
        profile,
        item: item.clone(),
        position: start.unwrap_or(0.0),
        duration: 0.0,
        paused: false,
        started: false,
        last_save: Instant::now(),
        last_heartbeat: Instant::now(),
        mode: None,
        output: String::new(),
        leds: false,
        segments: Vec::new(),
        next_asked: false,
        next: None,
        release: subtitles::Release { title: item.title.clone(), ident, clock, ..subtitles::Release::of(&stream) },
        rel: matches::rel_of(&item.key(), (item.kind == "episode").then_some(tmdb_id), &stream),
        stream: stream.clone(),
        sub: None,
        ext: Vec::new(),
        tried_subs: HashSet::new(),
        sub_order: Vec::new(),
        sub_by_hand: false,
        sub_touched: false,
        disk_on: None,
        reported: false,
        dud: false,
        dud_checked: false,
        auto_subs: HashSet::new(),
        sub_seen: false,
        stalls: 0,
        stalled: 0.0,
        slow_said: false,
        picked: args.get("picked").and_then(Value::as_bool).unwrap_or(false),
        answered: false,
        delay_ms: 0,
    });
    // the link is looked at while the player opens it: one that isn't the video is left before it shows
    if !stream.local {
        let s = stream.clone();
        app::RUNTIME.spawn(async move {
            match preflight::look(&s).await {
                Look::Good => {
                    if let Some(s) = SESSION.lock().await.as_mut().filter(|s| s.id == id) {
                        s.answered = true;
                    }
                }
                Look::Bad => not_the_video(id).await,
                Look::Unclear => {}
            }
        });
    }
    system::write_state(Some(json!({ "state": "loading", "title": item.title })));
    // what was picked by hand on this show's earlier episodes goes first
    let kept = if kind == "episode" { show_tracks(profile, tmdb_id).await } else { Value::Null };
    let mut alang = ranking::mpv_langs(&prefs.languages, original);
    if let Some(a) = kept.get("audio").and_then(Value::as_str) {
        alang = format!("{},{alang}", crate::stremio::iso639_tags(a).join(","));
    }
    let subs_off = kept.get("subsOff") == Some(&json!(true));
    Ok(json!({
        "session": id,
        "url": url,
        "headers": headers,
        "start": start,
        "alang": alang,
        "slang": if subs_off { String::new() } else { ranking::mpv_langs(&prefs.subtitles, original) },
        "subsOff": subs_off,
        "item": item,
        "stream": { "resolution": stream.resolution, "hdr": stream.hdr, "codec": stream.codec, "audio": stream.audio, "group": stream.group },
    }))
}

/// file is loaded (paused): match the tv's refresh rate, dim pads, start scrobbling
pub async fn loaded(args: &Value) -> Result<Value> {
    let duration = args.get("duration").and_then(Value::as_f64).unwrap_or(0.0);
    let fps = args.get("fps").and_then(Value::as_f64).unwrap_or(0.0);
    let output = args.get("output").and_then(Value::as_str).unwrap_or("").to_owned();
    let chapters: Vec<(String, f64)> = args
        .get("chapters")
        .and_then(Value::as_array)
        .map(|a| {
            a.iter()
                .filter_map(|c| Some((c.get("title").and_then(Value::as_str).unwrap_or("").to_owned(), c.get("time")?.as_f64()?)))
                .collect()
        })
        .unwrap_or_default();

    let (id, item, profile, mut release, rel, stream, picked) = {
        let mut g = SESSION.lock().await;
        let s = g.as_mut().context("no playback session")?;
        s.duration = duration;
        s.dud_checked = duration > 0.0;
        s.release.fps = fps;
        s.release.duration = duration;
        s.output = output.clone();
        (s.id, s.item.clone(), s.profile, s.release.clone(), s.rel.clone(), s.stream.clone(), s.picked)
    };
    let local = stream.local;
    // picked by hand: this title's file from now on, not only once watched to the end (a resume
    // after leaving early comes back to it)
    if picked && duration >= REAL_SECS {
        let (r, s, p) = (rel.clone(), stream, profile);
        store::with(move |c| {
            addons::keep_pick(c, p, &r.title, r.show, &s)?;
            // chosen again after a report: the viewer knows better
            if matches::get(c, &r, "")?.is_some_and(|m| m.verdict == matches::BAD) {
                matches::judge(c, &r, None, matches::WATCHED, None)?;
            }
            matches::watched(c, &r, None)
        })
        .await
        .ok();
    }
    release.fps = fps;
    release.duration = duration;

    // dolby vision profile 5 has no hdr10 base: vo_gpu shows it green and purple (gpu-next reshapes
    // it). reported like a picture problem, the ui moves to another version when there is one and
    // keeps this one otherwise
    let dv_profile = args.get("dvProfile").and_then(Value::as_i64).unwrap_or(0);
    if dv_profile > 0 {
        tracing::info!("dolby vision profile {dv_profile}");
    }
    if dv_profile == 5 && !crate::ranking::display().dv {
        tracing::warn!("dolby vision profile 5 without an hdr10 base: looking for another version");
        let r = rel.clone();
        store::with(move |c| matches::judge(c, &r, None, matches::BAD, Some("av"))).await.ok();
        app::emit("playback.dv", json!({ "session": id }));
    }

    // an error clip instead of the title: reported, and the ui moves on to the next source (a file
    // of the user's own is whatever it is, and so is a title tmdb lists as that short)
    let dud = !local && duration > 0.0 && duration < DUD_SECS && !listed_short(&item).await;
    if dud {
        tracing::warn!("{duration:.0} s long: an error clip, not the title");
        not_the_video(id).await;
    }

    // the file's own subtitle tracks, minus the ones the viewers reported for this release
    let tracks: Vec<Value> = args.get("tracks").and_then(Value::as_array).cloned().unwrap_or_default();
    let learn = {
        let rel = rel.clone();
        store::with(move |c| matches::sub_learn(c, &rel)).await.unwrap_or_default()
    };
    // subtitles turned off by hand on this show's earlier episodes: off here too, nothing fetched
    let off = item.kind == "episode" && show_tracks(profile, item.tmdb).await.get("subsOff") == Some(&json!(true));
    let (embedded, sub_pick) = pick_embedded(&tracks, &learn);
    let sub_pick = if off { Some(-1) } else { sub_pick };
    let take = sub_pick == Some(-1) || learn.exact.iter().any(|s| !s.is_embedded() && s.provider != "file");
    // a file the viewer added to this title last time comes back on, after the player's own pick
    let imported = {
        let key = imported_key(&item.key());
        store::with(move |c| store::get_setting(c, &format!("profile:{profile}"), &key)).await.ok().flatten()
    }
    .and_then(|v| serde_json::from_value::<subtitles::Found>(v).ok())
    .filter(|f| !off && std::path::Path::new(&f.path).exists());
    let take = take && imported.is_none();
    // the subtitle files that came with your own file lead. one the viewer added to this title or picked for it
    // stays the one
    let disk = release.url.clone().filter(|_| local).map(|video| {
        let (release, learn, tracks) = (release.clone(), learn.clone(), embedded.clone());
        let (original, hold) = (item.original_language.clone(), off || imported.is_some());
        app::RUNTIME.spawn(async move { from_disk(id, profile, &video, original.as_deref(), &release, &learn, &tracks, hold).await })
    });
    if let Some(f) = imported {
        let release = release.clone();
        app::RUNTIME.spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(400)).await;
            let f = subtitles::on_time(f, &release).await;
            hand_over(id, vec![f], true).await;
        });
    }
    // extra subtitles for the preferences the file has no (good) track for; arrive a moment later
    if let (Some(imdb), false, true, false) = (item.imdb.clone(), dud, setting_on("extra_subs").await, off) {
        let (season, ep, original) = (item.season, item.episode, item.original_language.clone());
        app::RUNTIME.spawn(async move {
            let prefs = addons::prefs(profile).await;
            // one from the disk is on: nothing to get online, only the menu's list
            let (mut embedded, mut learn) = (embedded, learn);
            if let Some(h) = disk {
                if let Ok(Ok((langs, leads))) = tokio::time::timeout(DISK_WAIT, h).await {
                    if leads {
                        warm_list(id).await;
                        return;
                    }
                    embedded.extend(langs);
                }
            }
            // a file isn't something to get again online
            learn.exact.retain(|s| s.provider != "file");
            let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<subtitles::Delivery>();
            // each pick goes to the player as it comes: the fast sources first, a better fit later
            let feed = app::RUNTIME.spawn(async move {
                let mut first = true;
                while let Some(d) = rx.recv().await {
                    let (take_now, quiet) = {
                        let mut g = SESSION.lock().await;
                        let Some(s) = g.as_mut().filter(|s| s.id == id) else { return };
                        s.auto_subs.extend(d.found.iter().map(|f| f.key.clone()));
                        // never over the disk's file, unless nobody can tell what that one is in
                        let free = s.disk_on.as_deref().is_none_or(str::is_empty);
                        let fits = match &d.upgrade {
                            // only over the app's own pick in that language: a viewer's choice (or off) stays
                            Some(set) => s.sub.as_ref().is_some_and(|cur| {
                                s.auto_subs.contains(&cur.key) && subtitles::two_letter(&cur.lang).is_some_and(|l| set.contains(&l))
                            }),
                            // the first find: on when the core says so, or when the file only has a lower preference
                            None => first && (take || d.outranks),
                        };
                        let take_now = fits && free && !s.sub_touched;
                        let quiet = d.upgrade.is_some() || s.sub_touched || s.disk_on.is_some();
                        if take_now {
                            s.disk_on = None;
                        }
                        (take_now, quiet)
                    };
                    if d.upgrade.is_none() {
                        first = false;
                    }
                    hand_over_as(id, d.found, take_now, quiet).await;
                }
            });
            match subtitles::find_live(&imdb, season, ep, &prefs.subtitles, original.as_deref(), &embedded, &release, &learn, tx).await {
                Ok(out) if out.none => {
                    let _ = feed.await;
                    if SESSION.lock().await.as_ref().is_some_and(|s| s.id == id && s.disk_on.is_none()) {
                        app::emit("playback.nosubs", json!({ "session": id, "languages": prefs.subtitles }));
                    }
                }
                Ok(_) => {}
                Err(e) => tracing::warn!("extra subtitles: {e:#}"),
            }
            // the subtitles menu lists every source's answer for your languages (embedded ones
            // too): asked once now so it opens at once (the answers are cached, nothing downloaded)
            warm_list(id).await;
        });
    }
    let episode = item.kind == "episode";
    let from_chapters = skip::from_chapters(&chapters, duration);
    let segments = skip::merge(from_chapters.clone(), Vec::new(), duration, OUTRO_GUESS_SECS, episode);

    // introdb fills what chapters didn't cover; arrives after playback started
    if let (true, Some(imdb), Some(se), Some(ep)) = (episode, item.imdb.clone(), item.season, item.episode) {
        let have = segments.clone();
        app::RUNTIME.spawn(async move {
            let found = skip::introdb(&imdb, se, ep).await;
            let merged = skip::merge(from_chapters, found, duration, OUTRO_GUESS_SECS, true);
            let line: Vec<String> = merged.iter().map(|g| format!("{} {:.0}-{:.0} ({})", g.kind, g.start, g.end, g.source)).collect();
            tracing::info!("skip segments: {}", line.join(", "));
            if merged != have {
                let mut g = SESSION.lock().await;
                if let Some(s) = g.as_mut().filter(|s| s.id == id) {
                    s.segments = merged.clone();
                    app::emit("playback.skip", json!({ "session": id, "segments": merged }));
                }
            }
        });
    }

    let allow_refresh = args.get("refresh").and_then(Value::as_bool).unwrap_or(true)
        && !test_mode()
        && !output.is_empty()
        && setting_or("refresh_match", false).await;
    let (mode, exact) = if allow_refresh {
        system::match_refresh(&output, fps).await.unwrap_or_else(|e| {
            tracing::warn!("refresh match: {e:#}");
            (None, false)
        })
    } else {
        (None, false)
    };
    let leds = !test_mode() && setting_on("pad_leds").await;
    if leds {
        system::pads_dim(true);
    }
    {
        let mut g = SESSION.lock().await;
        if let Some(s) = g.as_mut().filter(|s| s.id == id) {
            s.mode = mode;
            s.leds = leds;
            s.segments = segments.clone();
        } else if let Some(m) = mode {
            system::restore_refresh(&m).await; // stopped while we switched
        }
    }
    Ok(json!({
        "session": id,
        "sync": if exact { "audio" } else { "display-resample" },
        "segments": segments,
        "refresh": allow_refresh,
        "subPick": sub_pick,
        "subSize": sub_size_for(profile, &item).await,
    }))
}

/// (languages of the usable embedded tracks, the track to select: an id, -1 = off until the
/// externals arrive, none = leave mpv's own pick). a track liked with this file wins; one the
/// viewers reported is never the pick
fn pick_embedded(tracks: &[Value], learn: &matches::SubLearn) -> (Vec<String>, Option<i64>) {
    let key = |t: &Value| {
        let s = |k: &str| t.get(k).and_then(Value::as_str).unwrap_or("").to_owned();
        Sub::embedded(&s("lang"), &s("title"), &s("codec")).key
    };
    let full: Vec<&Value> = tracks.iter().filter(|t| !t.get("forced").and_then(Value::as_bool).unwrap_or(false)).collect();
    let usable: Vec<&&Value> = full.iter().filter(|t| !learn.avoid_embedded.contains(&key(t))).collect();
    let langs = usable.iter().filter_map(|t| t.get("lang").and_then(Value::as_str).map(str::to_owned)).collect();
    if let Some(t) = full.iter().find(|t| learn.exact.iter().any(|s| s.key == key(t))) {
        return (langs, t.get("id").and_then(Value::as_i64));
    }
    let selected = full.iter().find(|t| t.get("selected").and_then(Value::as_bool).unwrap_or(false));
    match selected {
        Some(t) if learn.avoid_embedded.contains(&key(t)) => {
            // another track in the same language, else off until the externals come
            let lang = t.get("lang").and_then(Value::as_str).unwrap_or("");
            let other = usable.iter().find(|u| u.get("lang").and_then(Value::as_str) == Some(lang));
            (langs, Some(other.and_then(|u| u.get("id").and_then(Value::as_i64)).unwrap_or(-1)))
        }
        _ => (langs, None),
    }
}

/// the subtitle files next to your own video, to the player. hold: offered, none goes on.
/// answers the languages they cover and whether one in the viewer's languages went on
#[allow(clippy::too_many_arguments)]
async fn from_disk(
    id: u64,
    profile: i64,
    video: &str,
    original: Option<&str>,
    release: &subtitles::Release,
    learn: &matches::SubLearn,
    embedded: &[String],
    hold: bool,
) -> (Vec<String>, bool) {
    let start = tokio::time::Instant::now();
    let sets = ranking::expand(&addons::prefs(profile).await.subtitles, original);
    let mut near = beside::of_video(video, &sets, release, &learn.bad).await;
    if near.is_empty() {
        return Default::default();
    }
    let pick = if hold {
        None
    } else if !learn.chosen.is_empty() {
        // picked for this file before: one of these, or another that comes back by itself
        near.iter().position(|n| learn.chosen.contains(&n.found.key))
    } else {
        let have: Vec<String> = embedded.iter().filter_map(|t| subtitles::two_letter(t)).collect();
        let list: Vec<(&str, bool)> = near.iter().map(|n| (n.found.lang.as_str(), n.aside)).collect();
        beside::pick(&sets, &list, &have)
    };
    if let Some(i) = pick {
        let first = near.remove(i);
        near.insert(0, first);
    }
    let langs = near.iter().filter(|n| !n.aside && !n.found.lang.is_empty()).map(|n| n.found.lang.clone()).collect();
    // after the player's own pick
    tokio::time::sleep_until(start + std::time::Duration::from_millis(400)).await;
    let take = {
        let mut g = SESSION.lock().await;
        let Some(s) = g.as_mut().filter(|s| s.id == id) else { return Default::default() };
        s.auto_subs.extend(near.iter().map(|n| n.found.key.clone()));
        let take = pick.is_some() && !s.sub_touched;
        if take {
            s.disk_on = near.first().map(|n| n.found.lang.clone());
        }
        take
    };
    let leads = take && near.first().is_some_and(|n| !n.found.lang.is_empty());
    // quiet: the player puts the first one on by itself otherwise when nothing is on
    hand_over_as(id, near.into_iter().map(|n| n.found).collect(), take, !take).await;
    (langs, leads)
}

/// external subtitles to the player (take = select the first even when a track is on)
async fn hand_over(id: u64, found: Vec<subtitles::Found>, take: bool) {
    hand_over_as(id, found, take, false).await
}

/// quiet: a later, better find; the player adds it and puts it on only when told to take it
async fn hand_over_as(id: u64, found: Vec<subtitles::Found>, take: bool, quiet: bool) {
    let mut g = SESSION.lock().await;
    let Some(s) = g.as_mut().filter(|s| s.id == id) else { return };
    for f in &found {
        if !s.ext.iter().any(|e| e.path == f.path) {
            s.ext.push(f.clone());
        }
    }
    tracing::info!("subtitles to the player: {} (take {take}, quiet {quiet})", found.len());
    app::emit("playback.subs", json!({ "session": id, "subs": found, "take": take, "quiet": quiet }));
}

fn track_sub(s: &Session, t: &Value) -> Option<Sub> {
    let str_of = |k: &str| t.get(k).and_then(Value::as_str).unwrap_or("").to_owned();
    if t.get("external").and_then(Value::as_bool).unwrap_or(false) {
        let file = str_of("file");
        return Some(match s.ext.iter().find(|e| e.path == file) {
            Some(f) => f.sub(),
            None => {
                let name = std::path::Path::new(&file).file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or(file.clone());
                Sub { key: format!("ext:{name}"), lang: str_of("lang"), name: str_of("title"), provider: "file".into(), src: None }
            }
        });
    }
    t.get("id")?;
    Some(Sub::embedded(&str_of("lang"), &str_of("title"), &str_of("codec")))
}

/// a show's tracks picked by hand, per profile: {audio: "ja", subsOff: true}
async fn show_tracks(profile: i64, show: i64) -> Value {
    store::with(move |c| store::get_setting(c, "show_tracks", &format!("{profile}:{show}"))).await.ok().flatten().unwrap_or(Value::Null)
}

/// a track picked by hand: {kind: "audio", lang} or {kind: "sub", off}. episodes keep it for the
/// show's next ones; a movie is its own thing
pub async fn track_pick(args: &Value) -> Result<Value> {
    let (profile, item, rel, picked) = {
        let mut g = SESSION.lock().await;
        let s = g.as_mut().context("nothing is playing")?;
        s.sub_touched |= args.get("kind").and_then(Value::as_str) == Some("sub");
        let picked = match args.get("track").filter(|t| t.is_object()) {
            Some(t) if args.get("kind").and_then(Value::as_str) == Some("sub") => track_sub(s, t),
            _ => None,
        };
        (s.profile, s.item.clone(), s.rel.clone(), picked)
    };
    // a subtitle picked by hand: kept with this file right away (the newest pick wins), so leaving early
    // and coming back brings the same file and subtitle
    if let Some(sub) = picked {
        store::with(move |c| matches::picked(c, &rel, &sub)).await.ok();
    }
    if item.kind != "episode" {
        return Ok(json!({}));
    }
    let mut v = show_tracks(profile, item.tmdb).await;
    if !v.is_object() {
        v = json!({});
    }
    match args.get("kind").and_then(Value::as_str) {
        Some("audio") => match args.get("lang").and_then(Value::as_str).and_then(subtitles::two_letter) {
            Some(l) => v["audio"] = json!(l),
            // a track without a language says nothing to keep
            None => return Ok(json!({})),
        },
        Some("sub") if args.get("off") == Some(&json!(true)) => v["subsOff"] = json!(true),
        Some("sub") => {
            v.as_object_mut().map(|o| o.remove("subsOff"));
        }
        _ => anyhow::bail!("kind is audio or sub"),
    }
    let key = format!("{profile}:{}", item.tmdb);
    store::with(move |c| store::set_setting(c, "show_tracks", &key, &v)).await?;
    Ok(json!({}))
}

/// the player switched subtitles (or turned them off): the timing that goes with this one
pub async fn sub_changed(args: &Value) -> Result<Value> {
    let (rel, sub, by_hand) = {
        let mut g = SESSION.lock().await;
        let Some(s) = g.as_mut() else { return Ok(json!({ "delayMs": 0 })) };
        let sub = args.get("track").filter(|t| t.is_object()).and_then(|t| track_sub(s, t));
        if !s.sub_seen {
            if let Some(k) = sub.as_ref().map(|x| x.key.clone()) {
                s.sub_seen = true;
                s.auto_subs.insert(k);
            }
        }
        s.sub = sub.clone();
        let by_hand = std::mem::take(&mut s.sub_by_hand) && sub.is_some();
        (s.rel.clone(), sub, by_hand)
    };
    let Some(sub) = sub else { return Ok(json!({ "delayMs": 0 })) };
    // switched to by hand: kept with this file at once (like a pick from the list), so leaving now
    // still brings these back
    if by_hand {
        let (rel, sub) = (rel.clone(), sub.clone());
        store::with(move |c| matches::picked(c, &rel, &sub)).await.ok();
    }
    let found = store::with(move |c| matches::offset_for(c, &rel, &sub)).await.unwrap_or(None);
    if let Some(s) = SESSION.lock().await.as_mut() {
        s.delay_ms = found.as_ref().map_or(0, |f| f.0);
    }
    Ok(match found {
        // the ui translates the note (qml/CoreStrings.js) and fills in the args
        Some((ms, from)) => match from.as_deref().and_then(matches::episode_label) {
            Some(e) => json!({ "delayMs": ms, "note": "Subtitle timing %1, as on %2", "noteArgs": [signed_secs(ms), e] }),
            None => json!({ "delayMs": ms }),
        },
        None => json!({ "delayMs": 0 }),
    })
}

pub fn signed_secs(ms: i64) -> String {
    format!("{}{:.1} s", if ms < 0 { "−" } else { "+" }, ms.abs() as f64 / 1000.0)
}

/// the player's refresh button: matching on / off right now (and from now on)
pub async fn refresh(args: &Value) -> Result<Value> {
    let on = args.get("on").and_then(Value::as_bool).unwrap_or(false);
    store::with(move |c| store::set_setting(c, "app", "refresh_match", &json!(on))).await?;
    let (id, output, fps, mode) = {
        let mut g = SESSION.lock().await;
        let s = g.as_mut().context("no playback session")?;
        (s.id, s.output.clone(), s.release.fps, s.mode.take())
    };
    if let Some(m) = &mode {
        system::restore_refresh(m).await;
    }
    let (mode, exact) = if on && !test_mode() && !output.is_empty() {
        system::match_refresh(&output, fps).await.unwrap_or_else(|e| {
            tracing::warn!("refresh match: {e:#}");
            (None, false)
        })
    } else {
        (None, false)
    };
    let mut g = SESSION.lock().await;
    match g.as_mut().filter(|s| s.id == id) {
        Some(s) => s.mode = mode,
        None => {
            if let Some(m) = &mode {
                system::restore_refresh(m).await;
            }
        }
    }
    Ok(json!({ "on": on, "sync": if exact { "audio" } else { "display-resample" } }))
}

fn scrobble(profile: i64, item: &Item, action: &'static str, progress: f64) {
    let target = item.trakt_target();
    app::RUNTIME.spawn(async move {
        if let Ok(Some(acc)) = trakt::Account::for_profile(profile).await {
            if let Err(e) = acc.scrobble(action, &target, progress).await {
                tracing::warn!("scrobble {action}: {e:#}");
            }
            if action == "stop" {
                acc.invalidate().await;
                // trakt's rows (up next, its paused ones) have it now
                app::emit("progress", json!({ "trakt": true }));
            }
        }
    });
}

fn progress_row(s: &Session, completed: bool) -> Progress {
    Progress {
        key: s.item.key(),
        kind: s.item.kind.clone(),
        tmdb: s.item.tmdb,
        imdb: s.item.imdb.clone(),
        season: s.item.season,
        episode: s.item.episode,
        title: Some(s.item.title.clone()),
        position: s.position,
        duration: s.duration,
        completed,
        updated: store::now(),
    }
}

/// position reports: every ~10 s while playing, and on pause/resume/seek
fn imported_key(item: &str) -> String {
    format!("imported_sub:{item}")
}

/// a subtitle file the viewer picked: on at once, and on again the next time this title plays
pub async fn import_sub(path: &str) -> Result<Value> {
    let path = path.to_owned();
    let found = tokio::task::spawn_blocking(move || subtitles::import(&path)).await??;
    let (id, profile, release, key) = {
        let g = SESSION.lock().await;
        let s = g.as_ref().context("nothing is playing")?;
        (s.id, s.profile, s.release.clone(), imported_key(&s.item.key()))
    };
    // kept as it came: the next play may be another file
    let v = serde_json::to_value(&found)?;
    store::with(move |c| store::set_setting(c, &format!("profile:{profile}"), &key, &v)).await?;
    hand_over(id, vec![subtitles::on_time(found, &release).await], true).await;
    Ok(json!({ "ok": true }))
}

pub async fn tick(args: &Value) -> Result<Value> {
    let position = args.get("position").and_then(Value::as_f64).unwrap_or(0.0);
    let paused = args.get("paused").and_then(Value::as_bool).unwrap_or(false);
    let mut g = SESSION.lock().await;
    let Some(s) = g.as_mut() else { return Ok(json!({ "session": null })) };
    if let Some(d) = args.get("duration").and_then(Value::as_f64).filter(|d| *d > 0.0) {
        s.duration = d;
    }
    s.position = position;
    // the player knew no length when the file opened (it came later): the error clip check now
    if !s.dud_checked && s.duration > 0.0 {
        s.dud_checked = true;
        if !s.stream.local && s.duration < DUD_SECS {
            let (id, item) = (s.id, s.item.clone());
            app::RUNTIME.spawn(async move {
                if !listed_short(&item).await {
                    not_the_video(id).await;
                }
            });
        }
    }
    if s.dud {
        return Ok(json!({ "session": s.id }));
    }
    let frac = if s.duration > 0.0 { position / s.duration } else { 0.0 };

    let state_changed = !s.started || paused != s.paused;
    s.paused = paused;
    if !s.started {
        let (profile, kind, tmdb) = (s.profile, s.item.kind.clone(), s.item.tmdb);
        app::RUNTIME.spawn(async move { crate::home::played_again(profile, &kind, tmdb).await.ok(); });
    }
    if state_changed {
        scrobble(s.profile, &s.item, if paused { "pause" } else { "start" }, frac);
        s.started = true;
        s.last_heartbeat = Instant::now();
        system::write_state(Some(json!({ "state": if paused { "paused" } else { "playing" }, "title": s.item.title })));
    } else if !paused && s.last_heartbeat.elapsed().as_secs() >= HEARTBEAT_SECS {
        scrobble(s.profile, &s.item, "start", frac);
        s.last_heartbeat = Instant::now();
    }

    if state_changed || s.last_save.elapsed().as_secs() >= SAVE_EVERY_SECS || args.get("reason").and_then(Value::as_str) == Some("seek") {
        s.last_save = Instant::now();
        if s.duration > 0.0 && position > 5.0 {
            let row = progress_row(s, false);
            let profile = s.profile;
            app::RUNTIME.spawn(async move {
                let _ = store::with(move |c| store::save_progress(c, profile, &row)).await;
            });
        }
    }

    // the player says how smooth it is: a wait for data just ended (stall: its seconds), frames dropped so far
    if let Some(w) = args.get("stall").and_then(Value::as_f64) {
        s.stalls += 1;
        s.stalled += w;
        tracing::info!("playback: waited {w:.1} s for data ({} times, {:.0} s in all)", s.stalls, s.stalled);
    }
    let dropped = args.get("dropped").and_then(Value::as_u64).unwrap_or(0);
    let frames = args.get("frames").and_then(Value::as_u64).unwrap_or(0);
    if !s.slow_said {
        if let Some(why) = verdict(s.stalls, s.stalled, dropped, frames).filter(|w| *w == "device" || !s.stream.local) {
            s.slow_said = true;
            let (id, res, remux) = (s.id, s.stream.resolution, s.stream.source.as_deref() == Some("Remux"));
            app::RUNTIME.spawn(async move {
                let now = crate::quality::current().await;
                if let Some(l) = crate::quality::below(res, remux, now) {
                    tracing::info!("playback: not smooth ({why}), suggesting {} for this run", l.id);
                    app::emit("playback.slow", json!({ "session": id, "why": why, "level": l.id }));
                }
            });
        }
    }

    if s.item.kind == "episode" && !s.next_asked && frac >= NEXT_AT {
        s.next_asked = true;
        let (id, profile, show, se, ep) = (s.id, s.profile, s.item.tmdb, s.item.season.unwrap_or(0), s.item.episode.unwrap_or(0));
        app::RUNTIME.spawn(async move {
            let next = find_next(profile, show, se, ep).await;
            let mut g = SESSION.lock().await;
            if let Some(s) = g.as_mut().filter(|s| s.id == id) {
                s.next = next.clone();
                app::emit("playback.next", json!({ "session": id, "next": next }));
            }
        });
    }
    Ok(json!({ "session": s.id }))
}

async fn find_next(profile: i64, show: i64, season: i64, episode: i64) -> Option<Value> {
    let (ns, ne) = home::next_episode(show, season, episode).await?;
    let q = Query { req: "next".into(), kind: "show".into(), tmdb: show, season: Some(ns), episode: Some(ne) };
    let found = addons::streams(profile, q).await.ok()?;
    let list: Vec<Stream> = found
        .get("streams")
        .and_then(Value::as_array)?
        .iter()
        .filter_map(|v| serde_json::from_value::<Stream>(v.clone()).ok())
        .filter(|s| !s.off_title && !s.broken)
        .take(4)
        .collect();
    // the first whose link answers: the next episode starts on something that plays
    let mut top = None;
    for s in &list {
        if preflight::look(s).await != Look::Bad {
            top = Some(s);
            break;
        }
        let (title, file) = (store::episode_key(show, ns, ne), matches::file_key(s));
        store::with(move |c| addons::add_dead(c, &title, &file, DEAD_SECS)).await.ok();
    }
    let top = top?.clone();
    let ep = tmdb::episode_details(show, ns, ne).await.ok();
    Some(json!({
        "kind": "show",
        "tmdb": show,
        "season": ns,
        "episode": ne,
        "title": ep.as_ref().and_then(|e| e.get("episodeTitle")).cloned(),
        "still": ep.as_ref().and_then(|e| e.get("still")).cloned(),
        "stream": top,
    }))
}

/// end of the session: final save + scrobble, history, undo the tv side effects
pub async fn stop(args: &Value) -> Result<Value> {
    let mut s = {
        let mut g = SESSION.lock().await;
        // a late goodbye from the video before this one: that one was closed when this one opened
        if let (Some(id), Some(s)) = (args.get("session").and_then(Value::as_u64), g.as_ref()) {
            if s.id != id {
                return Ok(json!({ "session": null }));
            }
        }
        let Some(s) = g.take() else { return Ok(json!({ "session": null })) };
        s
    };
    crate::torrent::stop().await;
    crate::relay::clear();
    crate::usenet::clear();
    if let Some(p) = args.get("position").and_then(Value::as_f64) {
        s.position = p;
    }
    if let Some(d) = args.get("duration").and_then(Value::as_f64).filter(|d| *d > 0.0) {
        s.duration = d;
    }
    let reason = args.get("reason").and_then(Value::as_str).unwrap_or("user");
    // a timing changed by hand and never kept with OK (the app closed, the player left with it set):
    // kept now, the next play of this pair starts with it
    if let (Some(d), Some(sub)) = (args.get("subDelayMs").and_then(Value::as_i64), s.sub.clone()) {
        if s.started && (d - s.delay_ms).abs() >= 50 {
            let rel = s.rel.clone();
            store::with(move |c| matches::set_offset(c, &rel, &sub, d)).await.ok();
        }
    }
    // it never played: not tried by itself again for now. briefly when nobody knows why (it may have
    // been the internet here)
    let gave_up = reason == "error" || (reason == "replaced" && s.last_save.elapsed().as_secs() >= 14);
    if gave_up && !s.started && !s.dud && !s.stream.local {
        let (title, file, secs) = (s.rel.title.clone(), s.rel.file.clone(), if s.answered && reason == "error" { DEAD_SECS } else { 600 });
        store::with(move |c| addons::add_dead(c, &title, &file, secs)).await.ok();
    }
    let frac = if s.duration > 0.0 { s.position / s.duration } else { 0.0 };
    // past the outro guess or at the end of file counts as watched
    let completed = s.duration > 0.0 && (frac >= COMPLETED || (reason == "eof" && frac > 0.5));

    if s.started && s.duration > 0.0 && !s.dud {
        let row = progress_row(&s, completed);
        let profile = s.profile;
        store::with(move |c| {
            store::save_progress(c, profile, &row)?;
            if row.completed {
                store::add_history(c, profile, &row)?;
            }
            Ok(())
        })
        .await
        .ok();
        // the rows that show it (up next, continue watching) load again
        app::emit("progress", json!({}));
        scrobble(s.profile, &s.item, "stop", if completed { frac.max(COMPLETED) } else { frac });
        // watched to the end without a report: a quiet "good" for the pair
        if completed && !s.reported && s.duration >= REAL_SECS {
            let (rel, sub) = (s.rel.clone(), s.sub.clone());
            store::with(move |c| matches::watched(c, &rel, sub.as_ref())).await.ok();
        }
    }
    if let Some(m) = &s.mode {
        system::restore_refresh(m).await;
    }
    if s.leds {
        system::pads_dim(false);
    }
    system::write_state(None);
    Ok(json!({ "session": s.id, "completed": completed, "next": s.next }))
}

/// the prepared next episode, ready for open()
pub async fn next() -> Option<Value> {
    SESSION.lock().await.as_ref().and_then(|s| s.next.clone())
}

// ---- the player's match sheet: "good match", what's wrong, other subtitles / sources, timing

/// what's playing, for the sheet's header and its marks
pub async fn match_state() -> Result<Value> {
    let (rel, sub, stream) = {
        let g = SESSION.lock().await;
        let s = g.as_ref().context("nothing is playing")?;
        (s.rel.clone(), s.sub.clone(), s.stream.clone())
    };
    let sub_key = sub.as_ref().map(|s| s.key.clone());
    let (rm, sm) = store::with(move |c| {
        let rm = matches::get(c, &rel, "")?;
        let sm = match &sub_key {
            Some(k) => matches::get(c, &rel, k)?,
            None => None,
        };
        Ok((rm, sm))
    })
    .await?;
    Ok(json!({
        "release": { "label": release_label(&stream), "group": stream.group, "file": stream.filename },
        "sub": sub.map(|s| json!({
            "lang": s.lang, "name": s.name, "provider": s.provider, "embedded": s.is_embedded(),
            // a file of the viewer's own isn't made for any release, whatever its name says
            "group": if s.provider == "file" { None } else { matches::sub_group_name(&s.name) },
        })),
        "releaseMark": matches::state_json(rm),
        "subMark": matches::state_json(sm),
        "others": other_sources().await,
    }))
}

fn release_label(s: &Stream) -> String {
    let res = match s.resolution {
        2160 => "4K".to_owned(),
        0 => String::new(),
        r => format!("{r}p"),
    };
    [res, s.source.clone().unwrap_or_default(), s.group.clone().unwrap_or_default()]
        .into_iter()
        .filter(|x| !x.is_empty())
        .collect::<Vec<_>>()
        .join(" · ")
}

/// good: the release and the subtitle on screen are right. bad + why: sync | wrong (the
/// subtitle) or av (the release itself)
pub async fn match_rate(args: &Value) -> Result<Value> {
    let verdict = args.get("verdict").and_then(Value::as_str).context("missing verdict")?.to_owned();
    let reason = args.get("reason").and_then(Value::as_str).map(str::to_owned);
    let (rel, sub, stream, profile) = {
        let mut g = SESSION.lock().await;
        let s = g.as_mut().context("nothing is playing")?;
        s.reported = verdict == "bad";
        (s.rel.clone(), s.sub.clone(), s.stream.clone(), s.profile)
    };
    store::with(move |c| {
        match (verdict.as_str(), reason.as_deref()) {
            ("good", _) => {
                matches::judge(c, &rel, None, matches::GOOD, None)?;
                if let Some(s) = &sub {
                    matches::judge(c, &rel, Some(s), matches::GOOD, None)?;
                }
            }
            ("bad", Some("av")) => {
                matches::judge(c, &rel, None, matches::BAD, Some("av"))?;
                addons::drop_pick(c, profile, &rel.title, rel.show, &stream)?;
            }
            ("bad", Some(r @ ("sync" | "wrong"))) => {
                let s = sub.as_ref().context("no subtitles are on")?;
                matches::judge(c, &rel, Some(s), matches::BAD, Some(r))?;
            }
            _ => anyhow::bail!("unknown rating"),
        }
        Ok(())
    })
    .await?;
    Ok(json!({ "ok": true }))
}

/// "try other subtitles": tracks: every subtitle track the player has. the next one in the same
/// language set: a track already there (embedded first), else a new one from the sources.
/// {select: id} | {added: true} | {none: true}, with how many are left to try
pub async fn match_next_sub(args: &Value) -> Result<Value> {
    let tracks: Vec<Value> = args.get("tracks").and_then(Value::as_array).cloned().unwrap_or_default();
    let (id, item, profile, rel, release, cur, keyed, tried) = {
        let mut g = SESSION.lock().await;
        let s = g.as_mut().context("nothing is playing")?;
        if let Some(c) = &s.sub {
            s.tried_subs.insert(c.key.clone());
        }
        s.sub_by_hand = false;
        let mut keyed: Vec<(i64, bool, Sub)> = tracks
            .iter()
            .filter(|t| !t.get("forced").and_then(Value::as_bool).unwrap_or(false))
            .filter_map(|t| {
                let ext = t.get("external").and_then(Value::as_bool).unwrap_or(false);
                Some((t.get("id")?.as_i64()?, ext, track_sub(s, t)?))
            })
            .collect();
        keyed.sort_by_key(|(_, ext, _)| *ext);
        (s.id, s.item.clone(), s.profile, s.rel.clone(), s.release.clone(), s.sub.clone(), keyed, s.tried_subs.clone())
    };
    let learn = {
        let rel = rel.clone();
        store::with(move |c| matches::sub_learn(c, &rel)).await.unwrap_or_default()
    };
    let prefs = addons::prefs(profile).await;
    let sets = ranking::expand(&prefs.subtitles, item.original_language.as_deref());
    let two = cur.as_ref().and_then(|s| subtitles::two_letter(&s.lang));
    let set = two.as_ref().and_then(|l| sets.iter().find(|set| set.contains(l))).or(sets.first()).cloned().unwrap_or_default();
    let skip: HashSet<String> = tried.iter().chain(learn.bad.iter()).cloned().collect();
    // the release names of the ones ruled out: the other source's copy is skipped too
    let mut names: HashSet<String> = learn.bad_names.clone();
    names.extend(keyed.iter().filter(|(_, ext, s)| *ext && tried.contains(&s.key)).map(|(_, _, s)| s.name.to_lowercase()));
    let in_set = |s: &Sub| subtitles::two_letter(&s.lang).is_some_and(|l| set.contains(&l));
    let fresh = |ext: bool, s: &Sub| !skip.contains(&s.key) && !(ext && !s.name.is_empty() && names.contains(&s.name.to_lowercase()));
    let there: Vec<&(i64, bool, Sub)> = keyed.iter().filter(|(_, ext, s)| in_set(s) && fresh(*ext, s)).collect();
    if let Some((tid, _, s)) = there.first() {
        tracing::info!("trying subtitle track {tid}: {}", s.name);
        let tid = *tid;
        let left = there.len() - 1;
        hand_picked().await;
        return Ok(json!({ "select": tid, "left": left }));
    }
    let Some(imdb) = item.imdb.clone() else { return Ok(json!({ "none": true })) };
    // the ones the player has count as tried here
    let skip: HashSet<String> = skip.into_iter().chain(keyed.iter().map(|(_, _, s)| s.key.clone())).collect();
    let (found, left) = subtitles::next(&imdb, item.season, item.episode, &set, &release, &learn, &skip, &names).await?;
    match found {
        Some(f) => {
            tracing::info!("trying subtitle {} {}: {}", f.provider, f.key, f.title);
            hand_picked().await;
            hand_over(id, vec![f], true).await;
            Ok(json!({ "added": true, "left": left }))
        }
        None => {
            tracing::info!("no other subtitles to try");
            Ok(json!({ "none": true }))
        }
    }
}

async fn hand_picked() {
    if let Some(s) = SESSION.lock().await.as_mut() {
        s.sub_by_hand = true;
        s.sub_touched = true;
    }
}

/// sources of the playing title not tried yet (this one counts as tried). mark: remember this file as tried
async fn sources_left(mark: bool) -> Result<(Vec<Stream>, Item, f64)> {
    let (profile, item, file, copy, pos) = {
        let g = SESSION.lock().await;
        let s = g.as_ref().context("nothing is playing")?;
        (s.profile, s.item.clone(), s.rel.file.clone(), s.stream.size.map(|n| (s.stream.resolution, n)), s.position)
    };
    let (tried, copies) = {
        let mut t = TRIED_SOURCES.lock().await;
        if t.0 != item.key() {
            *t = (item.key(), HashSet::new(), Vec::new());
        }
        let mut tried = t.1.clone();
        let mut copies = t.2.clone();
        tried.insert(file.clone());
        copies.extend(copy);
        if mark {
            t.1.insert(file);
            t.2.extend(copy);
        }
        (tried, copies)
    };
    let q = Query {
        req: "reroll".into(),
        kind: q_kind(&item).into(),
        tmdb: item.tmdb,
        season: item.season,
        episode: item.episode,
    };
    let found = addons::streams(profile, q).await?;
    let left: Vec<Stream> = found
        .get("streams")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|v| serde_json::from_value::<Stream>(v.clone()).ok())
        // the list only has torrents when they're allowed
        .filter(|s| (s.url.is_some() || s.info_hash.is_some() || s.packed.is_some()) && !s.off_title && !s.broken && !tried.contains(&matches::file_key(s)) && !same_copy(s, &copies))
        .collect();
    Ok((left, item, pos))
}

/// is there another source to move to? the sheet hides "picture or sound problem" when not.
/// the list is cached from the pick; a slow refetch counts as yes (the move itself says when none is left)
async fn other_sources() -> bool {
    match tokio::time::timeout(std::time::Duration::from_millis(1500), sources_left(false)).await {
        Ok(Ok((left, _, _))) => !left.is_empty(),
        _ => true,
    }
}

/// "picture or sound problem": the next source for this title, past every one tried here.
/// {stream, start} or {stream: null}
pub async fn match_next_source(args: &Value) -> Result<Value> {
    let (left, item, pos) = sources_left(true).await?;
    // the player's own position: the session's lags up to a progress report behind
    let pos = args.get("position").and_then(Value::as_f64).filter(|p| *p > 0.0).unwrap_or(pos);
    // picked from the sources list with one addon shown: its next one, the rest when it has none
    let addon = args.get("addon").and_then(Value::as_str).unwrap_or("");
    // never at the price of a cached one from another addon
    let ready = left.iter().any(|s| s.cached == Some(true));
    let next = left.iter().find(|s| !addon.is_empty() && s.addon == addon && (!ready || s.cached == Some(true))).or(left.first());
    // the title to open it with (after "next episode" the ui's own target is the previous one)
    let target = json!({ "kind": q_kind(&item), "tmdb": item.tmdb, "season": item.season, "episode": item.episode });
    Ok(json!({ "stream": next, "start": pos, "target": target }))
}

/// tmdb lists this title as a couple of minutes at most (a short film, a mini episode): a clip that
/// short is the title itself. no length listed: a clip is a clip
async fn listed_short(item: &Item) -> bool {
    let mins = if item.kind == "episode" {
        let (Some(s), Some(e)) = (item.season, item.episode) else { return false };
        let Ok(season) = tmdb::season(item.tmdb, s).await else { return false };
        season
            .get("episodes")
            .and_then(Value::as_array)
            .and_then(|a| a.iter().find(|x| x.get("episode").and_then(Value::as_i64) == Some(e)))
            .and_then(|x| x.get("runtime"))
            .and_then(Value::as_f64)
    } else {
        tmdb::details("movie", item.tmdb).await.ok().and_then(|d| d.get("runtime").and_then(Value::as_f64))
    };
    matches!(mins, Some(m) if m > 0.0 && m <= 2.0)
}

/// an error clip or page instead of the title: the file is left alone for half a day, nothing of it
/// is saved or scrobbled, and the ui moves on to the next source
async fn not_the_video(id: u64) {
    let (rel, early) = {
        let mut g = SESSION.lock().await;
        let Some(s) = g.as_mut().filter(|s| s.id == id && !s.dud) else { return };
        s.reported = true;
        s.dud = true;
        (s.rel.clone(), !s.started)
    };
    tracing::warn!("the source isn't the video: moving on");
    store::with(move |c| addons::add_dead(c, &rel.title, &rel.file, DEAD_SECS)).await.ok();
    app::emit("playback.dud", json!({ "session": id, "early": early }));
}

fn q_kind(item: &Item) -> &'static str {
    if item.kind == "episode" { "show" } else { "movie" }
}

/// "all subtitles": everything found for this title by language (the viewer's languages first), the
/// player's own tracks with them. tracks: the player's subtitle tracks
/// subtitle size in percent of mpv's own (sub-scale): small, normal, large, larger
pub const SUB_SIZES: [i64; 4] = [80, 100, 125, 150];

/// a show keeps one size for all its episodes, a movie its own
fn size_key(item: &Item) -> String {
    if item.kind == "episode" {
        format!("sub_size:show:{}", item.tmdb)
    } else {
        format!("sub_size:{}", item.key())
    }
}

/// this title's size, else the default from settings, else 100
async fn sub_size_for(profile: i64, item: &Item) -> i64 {
    let key = size_key(item);
    let own = store::with(move |c| store::get_setting(c, &format!("profile:{profile}"), &key)).await.ok().flatten().and_then(|v| v.as_i64());
    let default = store::with(|c| store::get_setting(c, "app", "sub_size")).await.ok().flatten().and_then(|v| v.as_i64());
    own.or(default).filter(|n| SUB_SIZES.contains(n)).unwrap_or(100)
}

/// the player's size line: {size} for what's playing (and the rest of that show) -> {size}
pub async fn set_sub_size(args: &Value) -> Result<Value> {
    let size = args.get("size").and_then(Value::as_i64).filter(|n| SUB_SIZES.contains(n)).context("size is one of 80, 100, 125, 150")?;
    let (profile, key) = {
        let g = SESSION.lock().await;
        let s = g.as_ref().context("nothing is playing")?;
        (s.profile, size_key(&s.item))
    };
    store::with(move |c| store::set_setting(c, &format!("profile:{profile}"), &key, &json!(size))).await?;
    Ok(json!({ "size": size }))
}

/// every source asked for the viewer's languages once, for the menu (cached answers, no download)
async fn warm_list(id: u64) {
    let (item, profile, release, rel) = {
        let g = SESSION.lock().await;
        let Some(s) = g.as_ref().filter(|s| s.id == id) else { return };
        (s.item.clone(), s.profile, s.release.clone(), s.rel.clone())
    };
    let Some(imdb) = item.imdb.clone() else { return };
    let learn = store::with(move |c| matches::sub_learn(c, &rel)).await.unwrap_or_default();
    let prefs = addons::prefs(profile).await;
    let mine: Vec<String> = ranking::expand(&prefs.subtitles, item.original_language.as_deref()).into_iter().flatten().collect();
    let n = subtitles::everything(&imdb, item.season, item.episode, &mine, &release, &learn).await.len();
    tracing::info!("subtitles menu ready: {n} listed");
}

pub async fn all_subs(args: &Value) -> Result<Value> {
    let tracks: Vec<Value> = args.get("tracks").and_then(Value::as_array).cloned().unwrap_or_default();
    let (item, profile, release, rel, rows, cur, auto) = {
        let g = SESSION.lock().await;
        let s = g.as_ref().context("nothing is playing")?;
        let rows: Vec<(i64, bool, Sub)> = tracks
            .iter()
            .filter_map(|t| Some((t.get("id")?.as_i64()?, t.get("selected").and_then(Value::as_bool).unwrap_or(false), track_sub(s, t)?)))
            .collect();
        (s.item.clone(), s.profile, s.release.clone(), s.rel.clone(), rows, s.sub.as_ref().map(|x| x.key.clone()), s.auto_subs.clone())
    };
    let learn = {
        let rel = rel.clone();
        store::with(move |c| matches::sub_learn(c, &rel)).await.unwrap_or_default()
    };
    let prefs = addons::prefs(profile).await;
    let mine: Vec<String> = ranking::expand(&prefs.subtitles, item.original_language.as_deref()).into_iter().flatten().collect();
    let found = match item.imdb.as_deref() {
        Some(imdb) => subtitles::everything(imdb, item.season, item.episode, &mine, &release, &learn).await,
        None => Vec::new(),
    };
    let lang_of = |l: &str| subtitles::two_letter(l).unwrap_or_default();
    // the video's own and the viewer's file first in their language, the found ones after by how well they
    // fit (one already loaded = its track, in the same place)
    let mut lines: Vec<Value> = Vec::new();
    let track_line = |id: &i64, on: &bool, sub: &Sub| {
        let provider = match sub.provider.as_str() {
            "embedded" => "In the video",
            "file" => "Your file",
            "opensubtitles" => "OpenSubtitles",
            "v3" => "OpenSubtitles v3",
            "opensubtitles.org" => "OpenSubtitles.org",
            "titlovi" => "Titlovi.com",
            // a subtitle addon: its own name
            other => other,
        };
        let own = sub.is_embedded() || sub.provider == "file";
        json!({
            "key": sub.key, "track": id, "own": own, "lang": lang_of(&sub.lang), "title": sub.name, "provider": provider,
            "made": if own { None } else { matches::sub_group_name(&sub.name) },
            "fit": false, "hi": false, "downloads": Value::Null, "translated": false,
            "auto": auto.contains(&sub.key), "on": *on,
            // held against the video's own times (or moved onto them)
            "timed": sub.src.as_ref().is_some_and(|s| s.get("timed").is_some()),
        })
    };
    for (id, on, sub) in rows.iter().filter(|(_, _, s)| !found.iter().any(|f| f.key == s.key)) {
        lines.push(track_line(id, on, sub));
    }
    for f in found {
        if let Some((id, on, sub)) = rows.iter().find(|(_, _, s)| s.key == f.key) {
            let mut v = track_line(id, on, sub);
            v["fit"] = json!(f.fit);
            v["hi"] = json!(f.hi);
            v["downloads"] = json!(f.downloads);
            v["translated"] = json!(f.translated);
            lines.push(v);
            continue;
        }
        let mut v = serde_json::to_value(&f)?;
        v["auto"] = json!(auto.contains(&f.key));
        v["on"] = json!(cur.as_deref() == Some(f.key.as_str()));
        lines.push(v);
    }
    if let Some(s) = SESSION.lock().await.as_mut() {
        keep_order(&mut s.sub_order, &mut lines);
    }
    // groups: the viewer's languages in their order, then the rest by code, unknown last
    let mut order: Vec<String> = mine.clone();
    let mut rest: Vec<String> = lines.iter().filter_map(|l| l["lang"].as_str().map(str::to_owned)).filter(|l| !order.contains(l)).collect();
    rest.sort();
    rest.dedup();
    if let Some(i) = rest.iter().position(|l| l.is_empty()) {
        let e = rest.remove(i);
        rest.push(e);
    }
    order.extend(rest);
    let groups: Vec<Value> = order
        .iter()
        .filter_map(|l| {
            let items: Vec<&Value> = lines.iter().filter(|x| x["lang"].as_str() == Some(l.as_str())).collect();
            (!items.is_empty()).then(|| json!({ "lang": l, "mine": mine.contains(l), "items": items }))
        })
        .collect();
    Ok(json!({ "groups": groups }))
}

/// lines shown before stay where they were, new ones go after them
fn keep_order(order: &mut Vec<String>, lines: &mut [Value]) {
    let key = |l: &Value| l["key"].as_str().unwrap_or("").to_owned();
    lines.sort_by_cached_key(|l| order.iter().position(|k| *k == key(l)).unwrap_or(usize::MAX));
    for l in lines.iter() {
        if !order.contains(&key(l)) {
            order.push(key(l));
        }
    }
}

/// a pick from that list: on at once, and kept as a good match for this release.
/// {key, track?} -> {select: id} for a track the player has, else {added: true}
pub async fn pick_sub(args: &Value) -> Result<Value> {
    let key = args.get("key").and_then(Value::as_str).context("missing key")?.to_owned();
    let track = args.get("track").and_then(Value::as_i64);
    let (id, rel, release, known) = {
        let g = SESSION.lock().await;
        let s = g.as_ref().context("nothing is playing")?;
        (s.id, s.rel.clone(), s.release.clone(), s.ext.iter().find(|f| f.key == key).map(|f| f.sub()))
    };
    let (sub, out) = match track {
        Some(t) => {
            let sub = match (known, args.get("trackInfo").filter(|v| v.is_object())) {
                (Some(s), _) => Some(s),
                (None, Some(info)) => {
                    let g = SESSION.lock().await;
                    g.as_ref().and_then(|s| track_sub(s, info))
                }
                _ => None,
            };
            (sub, json!({ "select": t }))
        }
        None => {
            let f = subtitles::fetch_listed(&key, &release).await?;
            let sub = f.sub();
            hand_over(id, vec![f], true).await;
            (Some(sub), json!({ "added": true }))
        }
    };
    if let Some(sub) = sub {
        // the release as well (a quiet good): the next play picks this file, so the subtitle fits again
        store::with(move |c| matches::picked(c, &rel, &sub)).await?;
    }
    Ok(out)
}

/// timing by ear: {time, audio, probe?} -> {ear: false}, or the line to listen for and the one before it.
/// only where it can work: lines in the spoken language, in letters to follow, that the subtitle on screen
/// is on the same times as
pub async fn timing_ear(args: &Value) -> Result<Value> {
    use crate::ear;
    let time = args.get("time").and_then(Value::as_f64).unwrap_or(0.0);
    let (clock, sub, file, original) = {
        let g = SESSION.lock().await;
        let s = g.as_ref().context("nothing is playing")?;
        let Some(sub) = s.sub.clone() else { return Ok(json!({ "ear": false })) };
        let file = s.ext.iter().find(|f| f.key == sub.key).cloned();
        (s.release.clock.clone(), sub, file, s.item.original_language.clone())
    };
    let spoken = args.get("audio").and_then(Value::as_str).and_then(subtitles::two_letter).or_else(|| original.as_deref().and_then(subtitles::two_letter));
    let Some(spoken) = spoken.filter(|l| ear::readable(l)) else { return Ok(json!({ "ear": false })) };
    let same_times = sub.is_embedded() || file.as_ref().is_some_and(|f| f.src.get("timed").is_some());
    let mut lines = if same_times { ear::track(&clock, &spoken).await } else { None };
    if lines.is_none() && subtitles::two_letter(&sub.lang).as_deref() == Some(spoken.as_str()) {
        lines = file.as_ref().and_then(|f| ear::own(&f.path));
    }
    let Some(lines) = lines else { return Ok(json!({ "ear": false })) };
    if args.get("probe") == Some(&json!(true)) {
        return Ok(json!({ "ear": true }));
    }
    Ok(match lines.next(time).await {
        Some((line, before)) => json!({ "ear": true, "line": line.text, "start": line.start, "before": before.map(|b| b.text) }),
        // nothing more is said
        None => json!({ "ear": true, "line": Value::Null }),
    })
}

/// timing set by hand for the subtitle on screen
pub async fn match_offset(args: &Value) -> Result<Value> {
    let ms = args.get("ms").and_then(Value::as_i64).context("missing ms")?;
    let (rel, sub) = {
        let mut g = SESSION.lock().await;
        let s = g.as_mut().context("nothing is playing")?;
        s.delay_ms = ms;
        (s.rel.clone(), s.sub.clone().context("no subtitles are on")?)
    };
    store::with(move |c| matches::set_offset(c, &rel, &sub, ms)).await?;
    Ok(json!({ "ok": true }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_subtitles_menu_stays_put() {
        let l = |k: &[&str]| k.iter().map(|k| json!({ "key": k })).collect::<Vec<_>>();
        let mut order = Vec::new();
        let mut a = l(&["emb", "x", "y", "z"]);
        keep_order(&mut order, &mut a);
        assert_eq!(a, l(&["emb", "x", "y", "z"]));
        // z picked: it's a track now and fits best, a new one came too
        let mut b = l(&["z", "new", "emb", "y", "x"]);
        keep_order(&mut order, &mut b);
        assert_eq!(b, l(&["emb", "x", "y", "z", "new"]));
    }

    #[test]
    fn smooth_or_not() {
        assert_eq!(verdict(0, 0.0, 0, 0), None);
        assert_eq!(verdict(2, 5.0, 0, 0), None);
        assert_eq!(verdict(3, 4.0, 0, 0), Some("net"));
        assert_eq!(verdict(1, 13.0, 0, 0), Some("net"));
        // too soon to tell, then one in ten dropped with the data there
        assert_eq!(verdict(0, 0.0, 300, 1000), None);
        assert_eq!(verdict(0, 0.0, 300, 3000), Some("device"));
        assert_eq!(verdict(0, 0.0, 100, 3000), None);
    }

    #[test]
    fn same_encode_under_another_name() {
        let mut s = crate::stremio::parse_release("Euphoria (2019) S01E02 (2160p WEB-DL Hybrid H265 DV HDR DDP 5.1 English - GRP).mkv");
        s.size = Some(10_020_000_000);
        assert!(same_copy(&s, &[(2160, 10_000_000_000)]));
        assert!(!same_copy(&s, &[(1080, 10_000_000_000)]));
        assert!(!same_copy(&s, &[(2160, 9_000_000_000)]));
        s.size = None;
        assert!(!same_copy(&s, &[(2160, 10_000_000_000)]));
    }

    #[test]
    fn embedded_pick_follows_the_viewers() {
        let t = |id: i64, lang: &str, title: &str, selected: bool| json!({ "id": id, "lang": lang, "title": title, "codec": "subrip", "selected": selected, "forced": false });
        let tracks = vec![t(1, "eng", "English", true), t(2, "eng", "SDH", false), t(3, "srp", "Srpski", false)];
        let none = matches::SubLearn::default();
        assert_eq!(pick_embedded(&tracks, &none), (vec!["eng".to_owned(), "eng".to_owned(), "srp".to_owned()], None));
        // the selected english track was reported: the other english one, and it no longer counts
        let mut learn = matches::SubLearn::default();
        learn.avoid_embedded.insert(Sub::embedded("eng", "English", "subrip").key);
        assert_eq!(pick_embedded(&tracks, &learn), (vec!["eng".to_owned(), "srp".to_owned()], Some(2)));
        // both english tracks reported: off until the externals arrive, english is missing now
        learn.avoid_embedded.insert(Sub::embedded("eng", "SDH", "subrip").key);
        assert_eq!(pick_embedded(&tracks, &learn), (vec!["srp".to_owned()], Some(-1)));
        // a track liked with this file wins
        let mut liked = matches::SubLearn::default();
        liked.exact.push(Sub::embedded("srp", "Srpski", "subrip"));
        assert_eq!(pick_embedded(&tracks, &liked).1, Some(3));
        assert_eq!(signed_secs(-1250), "−1.2 s");
        assert_eq!(signed_secs(400), "+0.4 s");
    }
}
