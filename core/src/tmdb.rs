use crate::config::{self, keys};
use crate::http::{self, Req};
use anyhow::{anyhow, Result};
use once_cell::sync::Lazy;
use serde_json::{json, Map, Value};

const API: &str = "https://api.themoviedb.org/3";
pub const IMG: &str = "https://image.tmdb.org/t/p/";
pub const REGION: &str = "RS";
/// tmdb's watch providers
pub const NETFLIX: i64 = 8;
pub const MAX: i64 = 1899;
pub const DISNEY: i64 = 337;
pub const APPLE: i64 = 350;
const LANG: &str = "en-US";

// ttl, seconds
const TTL_LIST: i64 = 6 * 3600;
/// a list this long past its time still shows while the new one comes
const LIST_STALE: i64 = 3 * 86400;
const TTL_DETAILS: i64 = 3 * 86400;
const TTL_SEASON: i64 = 12 * 3600;

fn request(path: &str, query: &[(&str, String)]) -> Result<Req> {
    let mut url = url::Url::parse(&format!("{API}{path}"))?;
    {
        let mut q = url.query_pairs_mut();
        q.append_pair("language", LANG);
        for (k, v) in query {
            q.append_pair(k, v);
        }
        if let Some(key) = config::secret(keys::TMDB_API_KEY) {
            q.append_pair("api_key", &key);
        }
    }
    let mut req = Req::get(url.to_string());
    if !config::has_secret(keys::TMDB_API_KEY) {
        let token = config::secret(keys::TMDB_READ_TOKEN).ok_or_else(|| anyhow!("no tmdb key"))?;
        req = req.header("authorization", &format!("Bearer {token}"));
    }
    Ok(req)
}

/// tmdb said no to the key this run (a revoked built-in one, a typo): settings offers your own
pub static REFUSED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// a row of titles: one kept from before shows at once, an old one is asked again behind it (the next
/// look has it), so a page never waits for the network it could do without
async fn list(path: &str, query: &[(&str, String)]) -> Result<Value> {
    let key = cache_key(path, query);
    if let Some((v, old)) = http::cached_any(&key, LIST_STALE).await {
        if old && fresh_try(&key) {
            let (path, query) = (path.to_owned(), query.iter().map(|(k, v)| (k.to_string(), v.clone())).collect::<Vec<_>>());
            tokio::spawn(async move {
                let q: Vec<(&str, String)> = query.iter().map(|(k, v)| (k.as_str(), v.clone())).collect();
                let _ = get(&path, &q, TTL_LIST).await;
            });
        }
        return Ok(v);
    }
    get(path, query, TTL_LIST).await
}

/// one try a list every few minutes: offline, each look would ask again
fn fresh_try(key: &str) -> bool {
    static TRIED: std::sync::Mutex<Option<std::collections::HashMap<String, std::time::Instant>>> = std::sync::Mutex::new(None);
    let mut t = TRIED.lock().unwrap_or_else(|e| e.into_inner());
    let t = t.get_or_insert_with(Default::default);
    if t.get(key).is_some_and(|at| at.elapsed().as_secs() < 300) {
        return false;
    }
    t.insert(key.to_owned(), std::time::Instant::now());
    true
}

fn cache_key(path: &str, query: &[(&str, String)]) -> String {
    format!("tmdb:{path}?{}", query.iter().map(|(k, v)| format!("{k}={v}")).collect::<Vec<_>>().join("&"))
}

async fn get(path: &str, query: &[(&str, String)], ttl: i64) -> Result<Value> {
    use std::sync::atomic::Ordering;
    let r = http::cached_json(&cache_key(path, query), ttl, request(path, query)?).await;
    if let Err(e) = &r {
        if e.downcast_ref::<http::HttpError>().is_some_and(|h| h.status() == 401) && !REFUSED.swap(true, Ordering::SeqCst) {
            crate::app::emit("notice", json!({ "message": "TMDB refused the key: add your own in Settings › Accounts" }));
        }
    }
    r
}

pub fn img(path: Option<&str>, size: &str) -> Value {
    match path {
        Some(p) if !p.is_empty() => Value::String(format!("{IMG}{size}{p}")),
        _ => Value::Null,
    }
}

fn year(date: Option<&str>) -> Value {
    date.and_then(|d| d.get(..4)).and_then(|y| y.parse::<i64>().ok()).map_or(Value::Null, Value::from)
}

fn genre_name(id: i64) -> Option<&'static str> {
    Some(match id {
        28 => "Action",
        12 => "Adventure",
        16 => "Animation",
        35 => "Comedy",
        80 => "Crime",
        99 => "Documentary",
        18 => "Drama",
        10751 => "Family",
        14 => "Fantasy",
        36 => "History",
        27 => "Horror",
        10402 => "Music",
        9648 => "Mystery",
        10749 => "Romance",
        878 => "Science Fiction",
        10770 => "TV Movie",
        53 => "Thriller",
        10752 => "War",
        37 => "Western",
        10759 => "Action & Adventure",
        10762 => "Kids",
        10763 => "News",
        10764 => "Reality",
        10765 => "Sci-Fi & Fantasy",
        10766 => "Soap",
        10767 => "Talk",
        10768 => "War & Politics",
        _ => return None,
    })
}

/// one shape for every list/card in the ui
pub fn item(kind: &str, v: &Value) -> Value {
    let is_movie = kind == "movie";
    let title = v.get(if is_movie { "title" } else { "name" }).or(v.get("title")).or(v.get("name"));
    let date = v
        .get(if is_movie { "release_date" } else { "first_air_date" })
        .and_then(Value::as_str);
    let genres: Vec<Value> = match v.get("genres").and_then(Value::as_array) {
        Some(g) => g.iter().filter_map(|g| g.get("name").cloned()).collect(),
        None => v
            .get("genre_ids")
            .and_then(Value::as_array)
            .map(|ids| ids.iter().filter_map(|i| i.as_i64().and_then(genre_name)).map(Value::from).collect())
            .unwrap_or_default(),
    };
    json!({
        "kind": if is_movie { "movie" } else { "show" },
        "id": v.get("id"),
        "title": title,
        "year": year(date),
        "date": date,
        "overview": v.get("overview"),
        "poster": img(v.get("poster_path").and_then(Value::as_str), "w500"),
        "backdrop": img(v.get("backdrop_path").and_then(Value::as_str), "w1280"),
        "rating": v.get("vote_average").and_then(Value::as_f64).map(|r| (r * 10.0).round() / 10.0),
        "votes": v.get("vote_count"),
        "genres": genres,
        "originalLanguage": v.get("original_language"),
    })
}

/// a list's entry worth a card: it has a poster, and tests and screenshots can keep titles out
/// (NOONIX_HIDE=<tmdb id>,<tmdb id>)
fn listed(r: &Value) -> bool {
    static HIDE: Lazy<Vec<i64>> = Lazy::new(|| std::env::var("NOONIX_HIDE").unwrap_or_default().split(',').filter_map(|x| x.trim().parse().ok()).collect());
    r.get("poster_path").is_some_and(|p| !p.is_null()) && !r.get("id").and_then(Value::as_i64).is_some_and(|id| HIDE.contains(&id))
}

fn results(kind: &str, v: &Value) -> Value {
    Value::Array(
        v.get("results")
            .and_then(Value::as_array)
            .map(|a| {
                a.iter()
                    .filter(|r| listed(r))
                    .map(|r| item(kind, r))
                    .collect()
            })
            .unwrap_or_default(),
    )
}

fn path_kind(kind: &str) -> &'static str {
    if kind == "movie" {
        "movie"
    } else {
        "tv"
    }
}

pub async fn popular(kind: &str, page: u32) -> Result<Value> {
    let v = list(&format!("/{}/popular", path_kind(kind)), &[("page", page.to_string()), ("region", REGION.into())]).await?;
    Ok(results(kind, &v))
}

pub async fn trending(kind: &str, page: u32) -> Result<Value> {
    let v = list(&format!("/trending/{}/week", path_kind(kind)), &[("page", page.to_string())]).await?;
    Ok(results(kind, &v))
}

pub async fn top_rated(kind: &str, page: u32) -> Result<Value> {
    let v = list(&format!("/{}/top_rated", path_kind(kind)), &[("page", page.to_string()), ("region", REGION.into())]).await?;
    Ok(results(kind, &v))
}

/// discover with an optional watch provider and genre
pub async fn discover(kind: &str, provider: Option<i64>, genre: Option<i64>, page: u32) -> Result<Value> {
    let mut q = vec![("sort_by", "popularity.desc".to_owned()), ("page", page.to_string())];
    if let Some(p) = provider {
        q.push(("with_watch_providers", p.to_string()));
        // tmdb has no apple tv in this region
        q.push(("watch_region", if p == APPLE { "US" } else { REGION }.into()));
    }
    if let Some(g) = genre {
        // titles people know (tmdb's popularity alone is soaps and talk shows on tv, unreleased films)
        q.push(("with_genres", g.to_string()));
        q.push(("vote_count.gte", if g == 99 { 50 } else { 200 }.to_string()));
        if kind != "movie" {
            q.push(("without_genres", "10763,10766,10767".into()));
        }
    }
    let v = list(&format!("/discover/{}", path_kind(kind)), &q).await?;
    Ok(results(kind, &v))
}

/// the best match for a name read from a file (and its year): the library's matching. a month
/// in the cache, the same names come back on every scan
pub async fn find(kind: &str, name: &str, year: Option<i64>) -> Result<Option<i64>> {
    let path = if kind == "movie" { "/search/movie" } else { "/search/tv" };
    let year_key = if kind == "movie" { "year" } else { "first_air_date_year" };
    let list = |v: Value| v.get("results").and_then(Value::as_array).cloned().unwrap_or_default();
    let mut q = vec![("query", name.to_owned()), ("include_adult", "false".into())];
    let mut found = Vec::new();
    if let Some(y) = year {
        q.push((year_key, y.to_string()));
        found = list(get(path, &q, 30 * 86400).await?);
        if let Some((id, 0 | 1)) = closest(&found, name, year) {
            return Ok(Some(id));
        }
        q.pop();
    }
    found.extend(list(get(path, &q, 30 * 86400).await?));
    Ok(closest(&found, name, year).map(|(id, _)| id))
}

/// the result a file's name and year mean, and how well it fits: 0 that name in that year, 1 that
/// year, 2 that name, 3 only the search's first. tmdb's own year counts every later release too
/// ("spring" 2019: spring breakers, 2012)
fn closest(found: &[Value], name: &str, want: Option<i64>) -> Option<(i64, u8)> {
    found
        .iter()
        .filter_map(|r| {
            let id = r.get("id").and_then(Value::as_i64)?;
            let named = ["title", "original_title", "name", "original_name"]
                .iter()
                .any(|k| r.get(*k).and_then(Value::as_str).is_some_and(|t| crate::ident::same_title(t, name)));
            let date = r.get("release_date").or_else(|| r.get("first_air_date")).and_then(Value::as_str);
            // a year off is the same film (a festival, then cinemas)
            let dated = want.is_some_and(|w| year(date).as_i64().is_some_and(|y| (y - w).abs() <= 1));
            Some((
                id,
                match (named, dated) {
                    (true, true) => 0,
                    (_, true) => 1,
                    (true, _) => 2,
                    _ => 3,
                },
            ))
        })
        .min_by_key(|(_, fit)| *fit)
}

/// every title of that very name but this one: (id, year, votes)
pub async fn namesakes(kind: &str, name: &str, id: i64) -> Result<Vec<(i64, Option<i64>, i64)>> {
    let path = if kind == "movie" { "/search/movie" } else { "/search/tv" };
    let v = get(path, &[("query", name.to_owned()), ("include_adult", "false".into())], 30 * 86400).await?;
    let (names, date) = if kind == "movie" { (["title", "original_title"], "release_date") } else { (["name", "original_name"], "first_air_date") };
    Ok(v.get("results")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter(|r| names.iter().any(|k| r.get(*k).and_then(Value::as_str).is_some_and(|t| crate::ident::same_title(t, name))))
        .filter_map(|r| {
            let other = r.get("id").and_then(Value::as_i64).filter(|i| *i != id)?;
            Some((other, year(r.get(date).and_then(Value::as_str)).as_i64(), r.get("vote_count").and_then(Value::as_i64).unwrap_or(0)))
        })
        .collect())
}

pub async fn search(query: &str) -> Result<Value> {
    // one multi search can be all shows ("big": 20 of them, no movie): each kind on its own
    let args = [("query", query.to_owned()), ("include_adult", "false".into())];
    let (shows, movies) = tokio::join!(get("/search/tv", &args, 3600), get("/search/movie", &args, 3600));
    if shows.is_err() && movies.is_err() {
        return shows;
    }
    let mut out = Vec::new();
    for (kind, v) in [("show", shows), ("movie", movies)] {
        let Ok(v) = v else { continue };
        out.extend(v.get("results").and_then(Value::as_array).into_iter().flatten().filter(|r| listed(r)).map(|r| item(kind, r)));
    }
    Ok(Value::Array(out))
}

/// what someone typing this likely means. tmdb matches whole words ("bre" finds no breaking bad);
/// cinemeta, stremio's public catalog, is made for typing. tmdb, ranked, only if it can't answer
pub async fn suggest(query: &str) -> Result<Value> {
    let (shows, movies) = tokio::join!(cinemeta_titles("series", query), cinemeta_titles("movie", query));
    let mut out = interleave(shows, movies);
    if out.is_empty() {
        let v = get("/search/multi", &[("query", query.to_owned()), ("include_adult", "false".into())], 3600).await?;
        let list: Vec<(String, f64, u64)> = v
            .get("results")
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
            .filter(|r| matches!(r.get("media_type").and_then(Value::as_str), Some("movie" | "tv")) && listed(r))
            .filter_map(|r| {
                let t = r.get("title").or_else(|| r.get("name")).and_then(Value::as_str)?.to_owned();
                Some((t, r.get("popularity").and_then(Value::as_f64).unwrap_or(0.0), r.get("vote_count").and_then(Value::as_u64).unwrap_or(0)))
            })
            .collect();
        out = rank_suggestions(query, list);
    }
    Ok(json!(out))
}

async fn cinemeta_titles(kind: &str, query: &str) -> Vec<String> {
    let Ok(mut url) = reqwest::Url::parse(&format!("https://v3-cinemeta.strem.io/catalog/{kind}/top/")) else { return Vec::new() };
    if let Ok(mut path) = url.path_segments_mut() {
        path.pop_if_empty().push(&format!("search={query}.json"));
    }
    let Ok(res) = crate::http::CLIENT.get(url).timeout(std::time::Duration::from_secs(3)).send().await else { return Vec::new() };
    let Ok(v) = res.json::<Value>().await else { return Vec::new() };
    v.get("metas")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|m| m.get("name").and_then(Value::as_str).map(str::to_owned))
        .collect()
}

/// each list is already best first: side by side, nothing twice
fn interleave(a: Vec<String>, b: Vec<String>) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    let (mut a, mut b) = (a.into_iter(), b.into_iter());
    loop {
        let (x, y) = (a.next(), b.next());
        if x.is_none() && y.is_none() {
            return out;
        }
        for t in [x, y].into_iter().flatten() {
            if !out.contains(&t) {
                out.push(t);
            }
        }
    }
}

fn rank_suggestions(query: &str, mut list: Vec<(String, f64, u64)>) -> Vec<String> {
    let q = query.trim().to_lowercase();
    // nobody's ever rated it: the kind of entry that made the list look random
    list.retain(|x| x.2 >= 5);
    let starts = |t: &str| {
        let t = t.to_lowercase();
        t.starts_with(&q) || t.split_whitespace().any(|w| w.starts_with(&q))
    };
    list.sort_by(|a, b| starts(&b.0).cmp(&starts(&a.0)).then(b.1.total_cmp(&a.1)));
    let mut out: Vec<String> = Vec::new();
    for (t, ..) in list {
        if !out.contains(&t) {
            out.push(t);
        }
    }
    out
}

fn pick_logo(images: &Value) -> Value {
    let logos = images.get("logos").and_then(Value::as_array);
    let best = logos.and_then(|l| {
        l.iter()
            .filter(|x| matches!(x.get("iso_639_1").and_then(Value::as_str), Some("en")))
            .max_by(|a, b| {
                let va = a.get("vote_average").and_then(Value::as_f64).unwrap_or(0.0);
                let vb = b.get("vote_average").and_then(Value::as_f64).unwrap_or(0.0);
                va.total_cmp(&vb)
            })
            .or_else(|| l.first())
    });
    // svg logos come as .svg; qt renders png better at size
    let path = best.and_then(|b| b.get("file_path")).and_then(Value::as_str).map(|p| p.replace(".svg", ".png"));
    img(path.as_deref(), "w500")
}

/// textless backdrop when there is one (hero art), else the default
fn pick_backdrop(v: &Value) -> Value {
    let textless = v
        .pointer("/images/backdrops")
        .and_then(Value::as_array)
        .and_then(|b| b.iter().find(|x| x.get("iso_639_1").is_some_and(Value::is_null)))
        .and_then(|b| b.get("file_path"))
        .and_then(Value::as_str);
    img(textless.or(v.get("backdrop_path").and_then(Value::as_str)), "original")
}

fn certification(kind: &str, v: &Value) -> Value {
    let pick = |arr: Option<&Vec<Value>>, field: &str| -> Option<String> {
        let arr = arr?;
        for region in [REGION, "US", "GB"] {
            if let Some(r) = arr.iter().find(|r| r.get("iso_3166_1").and_then(Value::as_str) == Some(region)) {
                if kind == "movie" {
                    let c = r
                        .get("release_dates")
                        .and_then(Value::as_array)
                        .and_then(|d| d.iter().filter_map(|x| x.get(field)?.as_str()).find(|c| !c.is_empty()));
                    if let Some(c) = c {
                        return Some(c.to_owned());
                    }
                } else if let Some(c) = r.get(field).and_then(Value::as_str).filter(|c| !c.is_empty()) {
                    return Some(c.to_owned());
                }
            }
        }
        None
    };
    if kind == "movie" {
        pick(v.pointer("/release_dates/results").and_then(Value::as_array), "certification").map_or(Value::Null, Value::from)
    } else {
        pick(v.pointer("/content_ratings/results").and_then(Value::as_array), "rating").map_or(Value::Null, Value::from)
    }
}

pub async fn details(kind: &str, id: i64) -> Result<Value> {
    let append = if kind == "movie" {
        "images,external_ids,credits,release_dates,recommendations,alternative_titles,videos"
    } else {
        "images,external_ids,credits,content_ratings,recommendations,alternative_titles,videos"
    };
    let v = get(
        &format!("/{}/{id}", path_kind(kind)),
        &[
            ("append_to_response", append.into()),
            ("include_image_language", "en,null".into()),
            ("include_video_language", "en,null".into()),
        ],
        TTL_DETAILS,
    )
    .await?;
    let mut out = item(kind, &v);
    let o = out.as_object_mut().unwrap();
    o.insert("logo".into(), pick_logo(v.get("images").unwrap_or(&Value::Null)));
    o.insert("backdrop".into(), pick_backdrop(&v));
    o.insert("imdb".into(), v.pointer("/external_ids/imdb_id").cloned().unwrap_or(Value::Null));
    o.insert("certification".into(), certification(kind, &v));
    o.insert("tagline".into(), v.get("tagline").cloned().unwrap_or(Value::Null));
    // every name a release could carry: the title, the original, the alternatives (for matching files)
    let mut titles: Vec<Value> = ["title", "name", "original_title", "original_name"].iter().filter_map(|k| v.get(*k).cloned()).collect();
    let alt = v.pointer("/alternative_titles/titles").or(v.pointer("/alternative_titles/results"));
    titles.extend(alt.and_then(Value::as_array).into_iter().flatten().filter_map(|t| t.get("title").cloned()));
    titles.dedup();
    o.insert("titles".into(), Value::Array(titles));
    let origin = v.get("origin_country").filter(|a| a.as_array().is_some_and(|a| !a.is_empty())).cloned().unwrap_or_else(|| {
        Value::Array(v.get("production_countries").and_then(Value::as_array).into_iter().flatten().filter_map(|c| c.get("iso_3166_1").cloned()).collect())
    });
    o.insert("countries".into(), origin);
    o.insert("votes".into(), v.get("vote_count").cloned().unwrap_or(Value::Null));
    let cast: Vec<Value> = v
        .pointer("/credits/cast")
        .and_then(Value::as_array)
        .map(|c| {
            c.iter()
                .take(15)
                .map(|p| {
                    json!({
                        "name": p.get("name"),
                        "role": p.get("character"),
                        "photo": img(p.get("profile_path").and_then(Value::as_str), "w185"),
                    })
                })
                .collect()
        })
        .unwrap_or_default();
    o.insert("cast".into(), Value::Array(cast));
    o.insert("more".into(), results(kind, v.get("recommendations").unwrap_or(&Value::Null)));
    more_info(kind, &v, o);
    if kind == "movie" {
        o.insert("runtime".into(), v.get("runtime").cloned().unwrap_or(Value::Null));
    } else {
        let runtime = v
            .get("episode_run_time")
            .and_then(Value::as_array)
            .and_then(|r| r.first())
            .cloned()
            .or_else(|| v.pointer("/last_episode_to_air/runtime").cloned())
            .unwrap_or(Value::Null);
        o.insert("runtime".into(), runtime);
        o.insert("network".into(), v.pointer("/networks/0/name").cloned().unwrap_or(Value::Null));
        o.insert("status".into(), v.get("status").cloned().unwrap_or(Value::Null));
        let seasons: Vec<Value> = v
            .get("seasons")
            .and_then(Value::as_array)
            .map(|s| {
                s.iter()
                    .filter(|x| x.get("season_number").and_then(Value::as_i64).unwrap_or(0) > 0)
                    .map(|x| {
                        json!({
                            "number": x.get("season_number"),
                            "name": x.get("name"),
                            "episodes": x.get("episode_count"),
                            "poster": img(x.get("poster_path").and_then(Value::as_str), "w342"),
                            "airDate": x.get("air_date"),
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();
        o.insert("seasons".into(), Value::Array(seasons));
        o.insert("nextAir".into(), v.get("next_episode_to_air").map(episode_brief).unwrap_or(Value::Null));
        o.insert("lastAir".into(), v.get("last_episode_to_air").map(episode_brief).unwrap_or(Value::Null));
    }
    Ok(out)
}

/// the more info page: the trailer, who made it, where and for how much
fn more_info(kind: &str, v: &Value, o: &mut Map<String, Value>) {
    o.insert("trailer".into(), trailer(v.pointer("/videos/results")));
    let names = |list: Option<&Value>, keep: &dyn Fn(&Value) -> bool, n: usize| -> Value {
        let mut out: Vec<Value> = Vec::new();
        for p in list.and_then(Value::as_array).into_iter().flatten().filter(|p| keep(p)) {
            if let Some(name) = p.get("name").filter(|x| !out.contains(x)) {
                out.push(name.clone());
            }
            if out.len() == n {
                break;
            }
        }
        Value::Array(out)
    };
    let crew = v.pointer("/credits/crew");
    let job = |p: &Value, jobs: &[&str]| p.get("job").and_then(Value::as_str).is_some_and(|j| jobs.contains(&j));
    if kind == "movie" {
        o.insert("directors".into(), names(crew, &|p| job(p, &["Director"]), 3));
        o.insert("budget".into(), v.get("budget").filter(|b| b.as_i64().unwrap_or(0) > 0).cloned().unwrap_or(Value::Null));
        o.insert("revenue".into(), v.get("revenue").filter(|b| b.as_i64().unwrap_or(0) > 0).cloned().unwrap_or(Value::Null));
    } else {
        o.insert("creators".into(), names(v.get("created_by"), &|_| true, 3));
        o.insert("seasonCount".into(), v.get("number_of_seasons").cloned().unwrap_or(Value::Null));
        o.insert("episodeCount".into(), v.get("number_of_episodes").cloned().unwrap_or(Value::Null));
    }
    o.insert("writers".into(), names(crew, &|p| job(p, &["Screenplay", "Writer", "Novel", "Story", "Author"]), 3));
    o.insert("studios".into(), names(v.get("production_companies"), &|_| true, 2));
    o.insert("countries".into(), names(v.get("production_countries"), &|_| true, 3));
    let original = v.get(if kind == "movie" { "original_title" } else { "original_name" }).cloned().unwrap_or(Value::Null);
    o.insert("originalTitle".into(), original);
    o.insert("votes".into(), v.get("vote_count").cloned().unwrap_or(Value::Null));
}

/// the official trailer on youtube or vimeo (a teaser when there's none)
fn trailer(videos: Option<&Value>) -> Value {
    let all = videos.and_then(Value::as_array).cloned().unwrap_or_default();
    let rank = |x: &Value| {
        let kind = x.get("type").and_then(Value::as_str).unwrap_or("");
        let official = x.get("official").and_then(Value::as_bool).unwrap_or(false);
        (if kind == "Trailer" { 0 } else if kind == "Teaser" { 2 } else { 4 }) + if official { 0 } else { 1 }
    };
    let best = all
        .iter()
        .filter(|x| matches!(x.get("site").and_then(Value::as_str), Some("YouTube" | "Vimeo")))
        .filter(|x| matches!(x.get("type").and_then(Value::as_str), Some("Trailer" | "Teaser")))
        .min_by_key(|x| rank(x));
    let Some(t) = best else { return Value::Null };
    let key = t.get("key").and_then(Value::as_str).unwrap_or("");
    let site = t.get("site").and_then(Value::as_str).unwrap_or("");
    let url = if site == "Vimeo" { format!("https://vimeo.com/{key}") } else { format!("https://www.youtube.com/watch?v={key}") };
    json!({ "site": site, "key": key, "name": t.get("name"), "url": url })
}

fn episode_brief(e: &Value) -> Value {
    if e.is_null() {
        return Value::Null;
    }
    json!({
        "season": e.get("season_number"),
        "episode": e.get("episode_number"),
        "title": e.get("name"),
        "airDate": e.get("air_date"),
    })
}

pub fn episode(show: i64, e: &Value) -> Value {
    json!({
        "kind": "episode",
        "show": show,
        "season": e.get("season_number"),
        "episode": e.get("episode_number"),
        "episodeTitle": e.get("name"),
        "overview": e.get("overview"),
        "still": img(e.get("still_path").and_then(Value::as_str), "w780"),
        "airDate": e.get("air_date"),
        "runtime": e.get("runtime"),
        "rating": e.get("vote_average"),
    })
}

pub async fn season(show: i64, number: i64) -> Result<Value> {
    let v = get(&format!("/tv/{show}/season/{number}"), &[], TTL_SEASON).await?;
    let eps: Vec<Value> = v
        .get("episodes")
        .and_then(Value::as_array)
        .map(|a| a.iter().map(|e| episode(show, e)).collect())
        .unwrap_or_default();
    Ok(json!({ "number": number, "name": v.get("name"), "episodes": eps }))
}

pub async fn episode_details(show: i64, s: i64, e: i64) -> Result<Value> {
    let v = get(
        &format!("/tv/{show}/season/{s}/episode/{e}"),
        &[("append_to_response", "external_ids".into())],
        TTL_SEASON,
    )
    .await?;
    let mut ep = episode(show, &v);
    ep.as_object_mut()
        .unwrap()
        .insert("imdb".into(), v.pointer("/external_ids/imdb_id").cloned().unwrap_or(Value::Null));
    Ok(ep)
}

/// tmdb id for an imdb id (trakt usually has both, this is the fallback)
pub async fn find_imdb(imdb: &str) -> Result<Option<(String, i64)>> {
    let v = get(&format!("/find/{imdb}"), &[("external_source", "imdb_id".into())], TTL_DETAILS).await?;
    for (field, kind) in [("movie_results", "movie"), ("tv_results", "show")] {
        if let Some(id) = v.get(field).and_then(|a| a.get(0)).and_then(|r| r.get("id")).and_then(Value::as_i64) {
            return Ok(Some((kind.into(), id)));
        }
    }
    Ok(None)
}

/// light art lookup for cards built from trakt data
pub async fn art(kind: &str, id: i64) -> Result<Map<String, Value>> {
    let v = get(&format!("/{}/{id}", path_kind(kind)), &[], TTL_DETAILS).await?;
    Ok(item(kind, &v).as_object().cloned().unwrap_or_default())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_file_is_matched_by_name_and_year() {
        let r = [
            json!({"id": 1, "title": "Spring Breakers", "release_date": "2012-09-05"}),
            json!({"id": 2, "title": "Spring Forward", "release_date": "2019-01-01"}),
            json!({"id": 3, "title": "Spring", "release_date": "2014-09-05"}),
            json!({"id": 4, "title": "Spring", "release_date": "2019-04-04"}),
        ];
        assert_eq!(closest(&r, "Spring", Some(2019)), Some((4, 0)));
        assert_eq!(closest(&r, "Spring", Some(2020)), Some((4, 0)));
        assert_eq!(closest(&r, "Spring", None), Some((3, 2)));
        // a translated name: the year decides
        assert_eq!(closest(&r, "Prolece", Some(2019)), Some((2, 1)));
        assert_eq!(closest(&r, "Prolece", None), Some((1, 3)));
        assert_eq!(closest(&[], "Spring", None), None);
        let s = [json!({"id": 5, "name": "Dark Matter", "first_air_date": "2015-06-12"}), json!({"id": 6, "name": "Dark Matter", "first_air_date": "2024-05-07"})];
        assert_eq!(closest(&s, "Dark Matter", Some(2024)), Some((6, 0)));
    }

    #[test]
    fn more_info_picks_the_official_trailer_and_the_people() {
        let v = json!({
            "videos": {"results": [
                {"site": "YouTube", "type": "Featurette", "key": "f", "official": true},
                {"site": "YouTube", "type": "Teaser", "key": "t", "official": true},
                {"site": "YouTube", "type": "Trailer", "key": "fan", "official": false},
                {"site": "YouTube", "type": "Trailer", "key": "real", "official": true, "name": "Official Trailer"},
            ]},
            "credits": {"crew": [
                {"name": "Ann", "job": "Director"}, {"name": "Bo", "job": "Screenplay"}, {"name": "Ann", "job": "Writer"},
                {"name": "Cy", "job": "Producer"},
            ]},
            "production_companies": [{"name": "A24"}], "budget": 0, "revenue": 1000, "original_title": "Orig", "vote_count": 12,
        });
        let mut o = Map::new();
        more_info("movie", &v, &mut o);
        assert_eq!(o["trailer"]["url"], "https://www.youtube.com/watch?v=real");
        assert_eq!(o["directors"], json!(["Ann"]));
        assert_eq!(o["writers"], json!(["Bo", "Ann"]));
        assert_eq!(o["studios"], json!(["A24"]));
        assert!(o["budget"].is_null());
        assert_eq!(o["revenue"], 1000);
        assert!(trailer(Some(&json!([{"site": "YouTube", "type": "Clip", "key": "c"}]))).is_null());
    }

    #[test]
    fn suggestions_side_by_side() {
        let (a, b) = (vec!["Breaking Bad".to_owned(), "Breeders".to_owned()], vec!["Brave".to_owned(), "Breeders".to_owned(), "Brazil".to_owned()]);
        assert_eq!(interleave(a, b), ["Breaking Bad", "Brave", "Breeders", "Brazil"]);
    }

    #[test]
    fn suggestions_rank() {
        let l = vec![("Obscure Breaking Point".to_owned(), 1.0, 2), ("A Bad Film".to_owned(), 90.0, 50), ("Bad Boys".to_owned(), 40.0, 500), ("Breaking Bad".to_owned(), 300.0, 9000), ("Bad Boys".to_owned(), 10.0, 40)];
        assert_eq!(rank_suggestions("bad", l), ["Breaking Bad", "A Bad Film", "Bad Boys"]);
    }

    #[test]
    fn normalizes_list_items() {
        let raw = json!({"id": 1399, "name": "Game of Thrones", "first_air_date": "2011-04-17",
            "poster_path": "/p.jpg", "backdrop_path": "/b.jpg", "vote_average": 8.456, "genre_ids": [18, 10765]});
        let it = item("show", &raw);
        assert_eq!(it["title"], "Game of Thrones");
        assert_eq!(it["year"], 2011);
        assert_eq!(it["rating"], 8.5);
        assert_eq!(it["genres"][1], "Sci-Fi & Fantasy");
        assert_eq!(it["poster"], "https://image.tmdb.org/t/p/w500/p.jpg");
    }

    #[test]
    fn logo_and_backdrop_choice() {
        let images = json!({ "logos": [
            { "iso_639_1": "fr", "vote_average": 9.0, "file_path": "/fr.png" },
            { "iso_639_1": "en", "vote_average": 5.2, "file_path": "/en-low.png" },
            { "iso_639_1": "en", "vote_average": 5.6, "file_path": "/en.svg" },
        ] });
        // best english logo, svg asked for as png
        assert_eq!(pick_logo(&images), "https://image.tmdb.org/t/p/w500/en.png");
        // no english one: the first
        assert_eq!(pick_logo(&json!({ "logos": [{ "iso_639_1": "de", "file_path": "/de.png" }] })), "https://image.tmdb.org/t/p/w500/de.png");
        assert!(pick_logo(&json!({})).is_null());

        let v = json!({ "backdrop_path": "/text.jpg", "images": { "backdrops": [
            { "iso_639_1": "en", "file_path": "/en.jpg" }, { "iso_639_1": null, "file_path": "/clean.jpg" } ] } });
        assert_eq!(pick_backdrop(&v), "https://image.tmdb.org/t/p/original/clean.jpg");
        assert_eq!(pick_backdrop(&json!({ "backdrop_path": "/text.jpg" })), "https://image.tmdb.org/t/p/original/text.jpg");
        assert!(img(Some(""), "w500").is_null());
    }
}
