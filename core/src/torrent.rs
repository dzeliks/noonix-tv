// torrent sources (only once the user allowed them): a p2p stream plays through a small torrent
// client inside the app, handed to the player over loopback http (range requests, so seeking
// works). it only downloads, never uploads. one torrent at a time; what it downloaded is deleted
// when playback stops, and leftovers on the next start
use crate::config::PATHS;
use crate::loopback::Loopback;
use anyhow::{bail, Context, Result};
use librqbit::{AddTorrent, AddTorrentOptions, ManagedTorrent, Session, SessionOptions};
use once_cell::sync::Lazy;
use serde_json::{json, Value};
use std::collections::HashSet;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::sync::{Mutex, Notify};

static CLIENT: Lazy<Mutex<Option<Arc<Session>>>> = Lazy::new(|| Mutex::new(None));
/// the loopback server the player reaches it through
static HTTP: Loopback = Loopback::closed();

struct Playing {
    hash: String,
    handle: Arc<ManagedTorrent>,
    file: usize,
}
static CURRENT: Lazy<Mutex<Option<Playing>>> = Lazy::new(|| Mutex::new(None));

/// each start or stop is a new one: a search still running for the one before gives up at once
static ASK: AtomicU64 = AtomicU64::new(0);
static ASKED: Notify = Notify::const_new();
/// searches in a row that found nobody
static ALONE: AtomicU32 = AtomicU32::new(0);

/// how long people are looked for, and how long nothing may arrive once they're there
pub(crate) const FIND: Duration = Duration::from_secs(30);
const QUIET: Duration = Duration::from_secs(30);
/// a start that keeps getting data has this long
const START: Duration = Duration::from_secs(180);

/// the start the player waits for: since when, the bytes so far and when the last ones came
struct Wait {
    since: Instant,
    bytes: u64,
    moved: Instant,
}
static WAIT: std::sync::Mutex<Option<Wait>> = std::sync::Mutex::new(None);

fn dir() -> std::path::PathBuf {
    PATHS.cache.join("torrents")
}

pub(crate) async fn session() -> Result<Arc<Session>> {
    let mut c = CLIENT.lock().await;
    if let Some(s) = c.as_ref() {
        return Ok(s.clone());
    }
    let _ = std::fs::remove_dir_all(dir());
    let s = fresh().await?;
    *c = Some(s.clone());
    Ok(s)
}

async fn fresh() -> Result<Arc<Session>> {
    let d = dir();
    std::fs::create_dir_all(&d)?;
    // no listening port, no upnp, no uploading: only outgoing connections that download
    let opts = SessionOptions { disable_local_service_discovery: true, disable_upload: true, ..Default::default() };
    Session::new_with_opts(d, opts).await.context("couldn't start the torrent client")
}

/// ios takes a suspended app's sockets away, and neither the server nor the client's dht opens its own
/// again: every torrent after that hung until the app was restarted. the client starts over then, and
/// after two searches in a row that found nobody (its sockets can be gone while the server's is fine)
async fn renew() {
    let lost = HTTP.lost().await;
    if !lost && ALONE.load(Ordering::Relaxed) < 2 {
        return;
    }
    let Some(old) = CLIENT.lock().await.take() else { return };
    tracing::info!("the torrent client starts again ({})", if lost { "its connections are gone" } else { "it found nobody twice" });
    ALONE.store(0, Ordering::Relaxed);
    crate::tvserver::clear();
    old.stop().await;
}

/// the app is back in front. what was playing goes on: the same torrent in a new client over the files it
/// has, behind the same address. requests wait meanwhile (they need CURRENT)
pub async fn awake() {
    if !HTTP.lost().await {
        return;
    }
    let mut cur = CURRENT.lock().await;
    let Some(old) = CLIENT.lock().await.take() else {
        HTTP.port(serve).await.ok();
        return;
    };
    tracing::info!("the torrent client lost its connections: starting it again");
    crate::tvserver::clear();
    old.stop().await;
    if let Some(p) = cur.take() {
        match again(&p).await {
            Ok(handle) => *cur = Some(Playing { handle, ..p }),
            Err(e) => tracing::warn!("torrent {}: {e:#}", p.hash),
        }
    }
    HTTP.port(serve).await.ok();
}

async fn again(p: &Playing) -> Result<Arc<ManagedTorrent>> {
    let bytes = p.handle.with_metadata(|m| m.torrent_bytes.clone())?;
    let s = fresh().await?;
    *CLIENT.lock().await = Some(s.clone());
    let opts = AddTorrentOptions { paused: true, overwrite: true, ..Default::default() };
    let handle = s.add_torrent(AddTorrent::from_bytes(bytes), Some(opts)).await?.into_handle().context("torrent wasn't added")?;
    tokio::time::timeout(Duration::from_secs(60), handle.wait_until_initialized()).await.context("the torrent didn't start")??;
    s.update_only_files(&handle, &HashSet::from([p.file])).await?;
    s.unpause(&handle).await?;
    Ok(handle)
}

pub(crate) const VIDEO: &[&str] = &["mkv", "mp4", "m4v", "avi", "ts", "m2ts", "webm", "mov", "wmv"];

/// the player went on to something else while this one was still looking for people
pub const REPLACED: &str = "another source took over";

/// a loopback address the player can open for this torrent's file (the addon's file index, else
/// the biggest video). waits for the torrent's metadata
pub async fn url_for(info_hash: &str, file_idx: Option<i64>, sources: &[String]) -> Result<String> {
    let hash = info_hash.to_lowercase();
    if hash.len() != 40 || !hash.bytes().all(|b| b.is_ascii_hexdigit()) {
        bail!("this torrent has no valid hash");
    }
    stop().await;
    let mine = ASK.load(Ordering::SeqCst);
    *WAIT.lock().unwrap() = Some(Wait { since: Instant::now(), bytes: 0, moved: Instant::now() });
    renew().await;
    let s = session().await?;
    let port = HTTP.port(serve).await?;
    let mut magnet = format!("magnet:?xt=urn:btih:{hash}");
    for t in sources.iter().filter_map(|s| s.strip_prefix("tracker:")) {
        magnet.push_str("&tr=");
        magnet.push_str(&urlencoding::encode(t));
    }
    let opts = AddTorrentOptions { paused: true, overwrite: true, ..Default::default() };
    let added = tokio::select! {
        r = tokio::time::timeout(FIND, s.add_torrent(AddTorrent::from_url(magnet), Some(opts))) => r,
        _ = replaced(mine) => bail!(REPLACED),
    };
    let Ok(added) = added else {
        ALONE.fetch_add(1, Ordering::Relaxed);
        bail!("nobody is sharing this torrent right now");
    };
    ALONE.store(0, Ordering::Relaxed);
    let handle = added?.into_handle().context("torrent wasn't added")?;
    let started = start(&s, &handle, file_idx).await;
    let mut cur = CURRENT.lock().await;
    // left, or replaced, while it started
    if started.is_err() || ASK.load(Ordering::SeqCst) != mine {
        drop(cur);
        remove(&hash, &handle).await;
        started?;
        bail!(REPLACED);
    }
    let file = started?;
    *cur = Some(Playing { hash: hash.clone(), handle, file });
    if let Some(w) = WAIT.lock().unwrap().as_mut() {
        w.moved = Instant::now();
    }
    tracing::info!("torrent {hash} file {file}");
    Ok(format!("http://127.0.0.1:{port}/{hash}/{file}"))
}

async fn replaced(mine: u64) {
    loop {
        let next = ASKED.notified();
        tokio::pin!(next);
        next.as_mut().enable();
        if ASK.load(Ordering::SeqCst) != mine {
            return;
        }
        next.await;
    }
}

/// the file that plays, coming down
async fn start(s: &Arc<Session>, handle: &Arc<ManagedTorrent>, file_idx: Option<i64>) -> Result<usize> {
    let file = handle.with_metadata(|m| {
        let files = &m.file_infos;
        let video = |i: usize| {
            let name = files[i].relative_filename.to_string_lossy().to_lowercase();
            VIDEO.iter().any(|e| name.ends_with(&format!(".{e}")))
        };
        match file_idx.map(|i| i as usize).filter(|i| *i < files.len()) {
            Some(i) => Some(i),
            None => (0..files.len()).filter(|i| video(*i)).max_by_key(|i| files[*i].len),
        }
    })?;
    let file = file.context("this torrent has no video")?;
    tokio::time::timeout(Duration::from_secs(60), handle.wait_until_initialized())
        .await
        .map_err(|_| anyhow::anyhow!("the torrent didn't start"))??;
    // only the one file comes down, the rest of a season pack stays where it is
    s.update_only_files(handle, &HashSet::from([file])).await?;
    s.unpause(handle).await?;
    Ok(file)
}

/// how the torrent that starts (or buffers) is doing, for the screen that waits for it; null when none is:
/// looking (nobody yet), loading (data comes) or stalled (it stopped), the speed in bytes a second, the
/// people it's connected to. giveUp: the next source has a better chance (only a start asks for that)
pub async fn waiting() -> Value {
    let stats = CURRENT.lock().await.as_ref().map(|p| p.handle.stats());
    let mut wait = WAIT.lock().unwrap();
    let Some(w) = wait.as_mut() else { return Value::Null };
    let Some(stats) = stats else { return json!({ "phase": "looking", "speed": 0, "people": 0, "giveUp": false }) };
    let (bytes, people, speed) = match &stats.live {
        Some(l) => (l.snapshot.fetched_bytes, l.snapshot.peer_stats.live, l.download_speed.as_bytes()),
        None => (w.bytes, 0, 0),
    };
    if bytes > w.bytes {
        w.bytes = bytes;
        w.moved = Instant::now();
    }
    let (quiet, all) = (w.moved.elapsed(), w.since.elapsed());
    json!({ "phase": phase(w.bytes, people, quiet), "speed": speed, "people": people, "giveUp": quiet >= QUIET || all >= START })
}

fn phase(bytes: u64, people: u32, quiet: Duration) -> &'static str {
    match (bytes, people) {
        (0, 0) => "looking",
        _ if quiet >= Duration::from_secs(8) => "stalled",
        _ => "loading",
    }
}

/// the info hash playing in the app now
pub(crate) async fn playing() -> Option<String> {
    CURRENT.lock().await.as_ref().map(|p| p.hash.clone())
}

/// the torrent stops and its files go (unless a tv streams it through this computer too)
pub async fn stop() {
    ASK.fetch_add(1, Ordering::SeqCst);
    ASKED.notify_waiters();
    *WAIT.lock().unwrap() = None;
    let Some(p) = CURRENT.lock().await.take() else { return };
    remove(&p.hash, &p.handle).await;
}

async fn remove(hash: &str, handle: &Arc<ManagedTorrent>) {
    if crate::tvserver::holds(hash) {
        return;
    }
    if let Some(s) = CLIENT.lock().await.as_ref() {
        if let Err(e) = s.delete(handle.id().into(), true).await {
            tracing::warn!("torrent {hash}: {e:#}");
        }
    }
}

/// one request per connection: GET or HEAD /<hash>/<file>, with or without a range
async fn serve(mut sock: TcpStream) -> Result<()> {
    let mut head = Vec::new();
    let mut buf = [0u8; 2048];
    while !head.windows(4).any(|w| w == b"\r\n\r\n") {
        let n = sock.read(&mut buf).await?;
        if n == 0 || head.len() > 16384 {
            return Ok(());
        }
        head.extend_from_slice(&buf[..n]);
    }
    let text = String::from_utf8_lossy(&head);
    let mut lines = text.lines();
    let mut first = lines.next().unwrap_or("").split(' ');
    let (method, path) = (first.next().unwrap_or(""), first.next().unwrap_or(""));
    let range = lines
        .filter_map(|l| l.split_once(':'))
        .find(|(k, _)| k.trim().eq_ignore_ascii_case("range"))
        .map(|(_, v)| v.trim().to_owned());

    let found = {
        let cur = CURRENT.lock().await;
        cur.as_ref().filter(|p| path == format!("/{}/{}", p.hash, p.file)).map(|p| (p.handle.clone(), p.file))
    };
    let Some((handle, file)) = found else {
        sock.write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").await?;
        return Ok(());
    };
    let len = handle.with_metadata(|m| m.file_infos[file].len)?;
    let (start, end) = parse_range(range.as_deref(), len);
    if start >= len && len > 0 {
        let h = format!("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{len}\r\nConnection: close\r\n\r\n");
        sock.write_all(h.as_bytes()).await?;
        return Ok(());
    }
    let count = end + 1 - start;
    let status = if range.is_some() { "206 Partial Content" } else { "200 OK" };
    let mut h = format!(
        "HTTP/1.1 {status}\r\nContent-Type: application/octet-stream\r\nAccept-Ranges: bytes\r\nContent-Length: {count}\r\nConnection: close\r\n"
    );
    if range.is_some() {
        h.push_str(&format!("Content-Range: bytes {start}-{end}/{len}\r\n"));
    }
    h.push_str("\r\n");
    sock.write_all(h.as_bytes()).await?;
    if method == "HEAD" {
        return Ok(());
    }
    let mut stream = handle.stream(file).await?;
    stream.seek(std::io::SeekFrom::Start(start)).await?;
    tokio::io::copy(&mut stream.take(count), &mut sock).await?;
    Ok(())
}

/// "bytes=a-b" / "bytes=a-" / "bytes=-n" -> inclusive (start, end) inside len
pub(crate) fn parse_range(range: Option<&str>, len: u64) -> (u64, u64) {
    let last = len.saturating_sub(1);
    let Some(spec) = range.and_then(|r| r.strip_prefix("bytes=")).and_then(|r| r.split(',').next()) else { return (0, last) };
    let (a, b) = spec.split_once('-').unwrap_or((spec, ""));
    match (a.trim().parse::<u64>().ok(), b.trim().parse::<u64>().ok()) {
        (Some(a), Some(b)) => (a, b.min(last)),
        (Some(a), None) => (a, last),
        (None, Some(n)) => (len.saturating_sub(n), last),
        (None, None) => (0, last),
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn what_the_wait_says() {
        use super::phase;
        use std::time::Duration;
        let s = Duration::from_secs;
        assert_eq!(phase(0, 0, s(20)), "looking");
        assert_eq!(phase(0, 2, s(3)), "loading");
        assert_eq!(phase(9, 0, s(3)), "loading");
        assert_eq!(phase(9, 2, s(12)), "stalled");
    }

    #[test]
    fn ranges() {
        use super::parse_range;
        assert_eq!(parse_range(None, 100), (0, 99));
        assert_eq!(parse_range(Some("bytes=10-"), 100), (10, 99));
        assert_eq!(parse_range(Some("bytes=10-19"), 100), (10, 19));
        assert_eq!(parse_range(Some("bytes=-10"), 100), (90, 99));
        assert_eq!(parse_range(Some("bytes=50-500"), 100), (50, 99));
    }
}

#[cfg(test)]
mod live {
    // a real torrent (sintel, cc-by, webtorrent's test file): cargo test torrent::live -- --ignored
    #[tokio::test(flavor = "multi_thread")]
    #[ignore]
    async fn streams_sintel() {
        let url = super::url_for("08ada5a7a6183aae1e09d831df6748d566095a10", None, &["tracker:wss://tracker.webtorrent.dev".into(), "tracker:udp://tracker.opentrackr.org:1337/announce".into(), "tracker:udp://tracker.openbittorrent.com:6969/announce".into()]).await.unwrap();
        let c = reqwest::Client::new();
        let r = c.get(&url).header("range", "bytes=1000000-1065535").send().await.unwrap();
        assert_eq!(r.status().as_u16(), 206);
        assert_eq!(r.bytes().await.unwrap().len(), 65536);
        println!("{url}");
        super::stop().await;
    }

    // ios took the sockets while it played: the same address goes on in a new client
    #[tokio::test(flavor = "multi_thread")]
    #[ignore]
    async fn goes_on_after_the_background() {
        let url = super::url_for("08ada5a7a6183aae1e09d831df6748d566095a10", None, &["tracker:wss://tracker.webtorrent.dev".into(), "tracker:udp://tracker.opentrackr.org:1337/announce".into()]).await.unwrap();
        println!("{}", super::waiting().await);
        let c = reqwest::Client::builder().pool_max_idle_per_host(0).build().unwrap();
        let get = |from: u64| c.get(&url).header("range", format!("bytes={from}-{}", from + 65535)).send();
        assert_eq!(get(1000000).await.unwrap().bytes().await.unwrap().len(), 65536);
        super::HTTP.cut().await;
        assert!(get(1000000).await.is_err());
        let t = std::time::Instant::now();
        super::awake().await;
        assert_eq!(get(1000000).await.unwrap().bytes().await.unwrap().len(), 65536);
        println!("back in {:.1} s", t.elapsed().as_secs_f64());
        assert_eq!(get(40000000).await.unwrap().bytes().await.unwrap().len(), 65536);
        println!("further on in {:.1} s, {}", t.elapsed().as_secs_f64(), super::waiting().await);
        super::stop().await;
        assert!(super::waiting().await.is_null());
    }

    // nobody shares these: it's said after half a minute, and a second start doesn't wait for the first
    #[tokio::test(flavor = "multi_thread")]
    #[ignore]
    async fn gives_up_on_nobody() {
        let t = std::time::Instant::now();
        let first = tokio::spawn(async { super::url_for("00000000000000000000000000000000000000aa", None, &[]).await });
        tokio::time::sleep(std::time::Duration::from_secs(2)).await;
        println!("{}", super::waiting().await);
        let second = tokio::spawn(async { super::url_for("00000000000000000000000000000000000000ab", None, &[]).await });
        assert_eq!(first.await.unwrap().unwrap_err().to_string(), super::REPLACED);
        assert!(t.elapsed().as_secs() < 5);
        assert!(second.await.unwrap().unwrap_err().to_string().contains("nobody"));
        assert!(t.elapsed().as_secs() < 40);
    }

    // speed from a cold start: BENCH_HASH, BENCH_IDX, BENCH_TR (trackers, comma), BENCH_SECS (60)
    // cargo test --release torrent::live::speed -- --ignored --nocapture
    #[tokio::test(flavor = "multi_thread")]
    #[ignore]
    async fn speed() {
        let env = |k: &str| std::env::var(k).unwrap_or_default();
        let secs: u64 = env("BENCH_SECS").parse().unwrap_or(60);
        let tr: Vec<String> = env("BENCH_TR").split(',').filter(|t| !t.is_empty()).map(|t| format!("tracker:{t}")).collect();
        let t0 = std::time::Instant::now();
        let url = super::url_for(&env("BENCH_HASH"), env("BENCH_IDX").parse().ok(), &tr).await.unwrap();
        let mut r = reqwest::Client::new().get(&url).send().await.unwrap();
        let (mut got, mut first, mut next) = (0u64, None, 5u64);
        while let Ok(Ok(Some(b))) = tokio::time::timeout(std::time::Duration::from_secs(secs), r.chunk()).await {
            got += b.len() as u64;
            first.get_or_insert(t0.elapsed());
            let e = t0.elapsed().as_secs();
            if e >= next {
                println!("{e:>3} s {:>8.1} MB", got as f64 / 1e6);
                next += 5;
            }
            if e >= secs {
                break;
            }
        }
        let first = first.unwrap_or_default();
        let after = (t0.elapsed() - first).as_secs_f64();
        println!("first byte {:.1} s, {:.1} MB in {:.0} s after it = {:.2} MB/s", first.as_secs_f64(), got as f64 / 1e6, after, got as f64 / 1e6 / after);
        super::stop().await;
    }
}
