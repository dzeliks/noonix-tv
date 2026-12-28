// the speed check: internet speed and how fast this device is. quality.rs picks a level from both
use crate::http::CLIENT;
use anyhow::{Context, Result};
use serde_json::{json, Value};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

mod decoder;
use decoder::{device_fps, Decoder, CPU_FOR};

static SKIP: AtomicBool = AtomicBool::new(false);

/// stops a running internet check (skip, or no connection worth waiting for)
pub fn skip_internet() {
    SKIP.store(true, Ordering::Relaxed);
}

// cloudflare's speed test answers any size from the nearest edge, but turns you away (429) after
// a few runs in a row: then the public test files of two hosters
const DOWNS: &[&str] = &[
    "https://speed.cloudflare.com/__down?bytes=25000000",
    "https://fsn1-speed.hetzner.com/100MB.bin",
    "https://proof.ovh.net/files/100Mb.dat",
];
const NET_FOR: Duration = Duration::from_secs(6);

/// a 4k remux wants ~80 mbit/s: that's 80 points, more is a bonus up to 100
pub fn net_score(mbps: f64) -> u32 {
    mbps.clamp(0.0, 100.0).round() as u32
}

pub async fn internet() -> Result<Value> {
    SKIP.store(false, Ordering::Relaxed);
    let mut last = None;
    for url in DOWNS {
        if SKIP.load(Ordering::Relaxed) {
            anyhow::bail!("skipped");
        }
        match measure(url).await {
            Ok(mbps) => return Ok(json!({ "mbps": mbps.round(), "score": net_score(mbps) })),
            Err(e) => {
                tracing::warn!("bench.internet: {url}: {e:#}");
                last = Some(e);
            }
        }
    }
    Err(last.unwrap_or_else(|| anyhow::anyhow!("no data"))).context("couldn't reach the speed test")
}

async fn measure(url: &'static str) -> Result<f64> {
    // one answer is capped below 100 mb: a few parallel 25 mb downloads, again and again
    let got = Arc::new(AtomicU64::new(0));
    let start = Instant::now();
    let workers: Vec<_> = (0..4)
        .map(|_| {
            let got = got.clone();
            tokio::spawn(async move {
                while start.elapsed() < NET_FOR && !SKIP.load(Ordering::Relaxed) {
                    let mut res = CLIENT.get(url).timeout(NET_FOR + Duration::from_secs(5)).send().await?.error_for_status()?;
                    while let Some(c) = res.chunk().await? {
                        got.fetch_add(c.len() as u64, Ordering::Relaxed);
                        if start.elapsed() >= NET_FOR || SKIP.load(Ordering::Relaxed) {
                            break;
                        }
                    }
                }
                anyhow::Ok(())
            })
        })
        .collect();
    // the first second is tcp warming up: measure after it
    tokio::time::sleep(Duration::from_secs(1)).await;
    let abort = |workers: &[tokio::task::JoinHandle<Result<()>>]| workers.iter().for_each(|w| w.abort());
    if SKIP.load(Ordering::Relaxed) {
        abort(&workers);
        anyhow::bail!("skipped");
    }
    let (from, from_bytes) = (Instant::now(), got.load(Ordering::Relaxed));
    // the gauge follows along
    while !workers.iter().all(|w| w.is_finished()) {
        tokio::time::sleep(Duration::from_millis(250)).await;
        if SKIP.load(Ordering::Relaxed) {
            abort(&workers);
            anyhow::bail!("skipped");
        }
        let bytes = got.load(Ordering::Relaxed) - from_bytes;
        let mbps = bytes as f64 * 8.0 / from.elapsed().as_secs_f64().max(0.001) / 1e6;
        crate::app::emit("bench", json!({ "mbps": mbps.round() }));
    }
    let mut errors = Vec::new();
    for w in workers {
        if let Ok(Err(e)) = w.await {
            errors.push(e);
        }
    }
    let bytes = got.load(Ordering::Relaxed) - from_bytes;
    if bytes == 0 {
        return Err(errors.pop().unwrap_or_else(|| anyhow::anyhow!("no data")));
    }
    Ok(bytes as f64 * 8.0 / from.elapsed().as_secs_f64().max(0.001) / 1e6)
}

// the speed check decodes this the way playback does (the player's hardware decoding, mpv) and
// counts frames: 1 s of 4k hdr (hevc main10) at 40 mbit/s, a synthetic test pattern, ~5 mb.
// fetched for each check into the temp folder (the cache where that isn't writable, android) and
// deleted again when the device step is over; never shipped with the app
const SAMPLE_URL: &str = "https://github.com/dzeliks/noonix-tv/releases/download/speed-check-sample/4k-hdr-40mbps.mp4";
const SAMPLE_SHA256: &str = "332602dc0f7e05c3326c11f3ca16a35e987948c5ecbc8f505a2afd1605a68297";
static SAMPLE: std::sync::Mutex<Option<std::path::PathBuf>> = std::sync::Mutex::new(None);

/// downloads the clip, answers where it is
pub async fn sample() -> Result<String> {
    use sha2::{Digest, Sha256};
    drop_sample();
    // tests point it at a local copy
    let url = std::env::var("NOONIX_SPEED_SAMPLE_URL").unwrap_or_else(|_| SAMPLE_URL.into());
    let bytes = CLIENT.get(url).timeout(Duration::from_secs(30)).send().await?.error_for_status()?.bytes().await?;
    let hash: String = Sha256::digest(&bytes).iter().map(|b| format!("{b:02x}")).collect();
    anyhow::ensure!(hash == SAMPLE_SHA256, "the speed check clip didn't match");
    let name = format!("noonix-tv-speed-check-{}.mp4", std::process::id());
    for dir in [std::env::temp_dir(), crate::config::PATHS.cache.clone()] {
        let path = dir.join(&name);
        if std::fs::write(&path, &bytes).is_ok() {
            let out = path.to_string_lossy().into_owned();
            *SAMPLE.lock().unwrap_or_else(|e| e.into_inner()) = Some(path);
            return Ok(out);
        }
    }
    anyhow::bail!("nowhere to put the speed check clip")
}

/// the clip is done with (measured, failed or abandoned)
pub fn drop_sample() {
    if let Some(p) = SAMPLE.lock().unwrap_or_else(|e| e.into_inner()).take() {
        let _ = std::fs::remove_file(p);
    }
}

/// without the clip (no internet): software 4k hevc fps from work shaped like a decoder's (serial
/// arithmetic decoding, integer transforms, 8-tap 10-bit filtering), on every core. calibrated
/// against decoding the clip in software, so both read on the same scale. plain scalar rust, the
/// same work on every architecture, no special instructions (hash or crypto units don't help it)
pub async fn device() -> Result<Value> {
    // no core count (a sandbox, an odd kernel): a quad core, what most tv boxes and phones have
    let threads = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(4);
    let rate = tokio::task::spawn_blocking(move || {
        let done = Arc::new(AtomicU64::new(0));
        let start = Instant::now();
        let run = move |t: usize, done: Arc<AtomicU64>| {
            let mut dec = Decoder::new(t as u64 + 1);
            while start.elapsed() < CPU_FOR {
                for _ in 0..64 {
                    dec.block();
                }
                done.fetch_add(64, Ordering::Relaxed);
            }
            std::hint::black_box(dec.out[0]);
        };
        let workers: Vec<_> = (0..threads)
            .filter_map(|t| {
                let done = done.clone();
                std::thread::Builder::new().name("bench".into()).spawn(move || run(t, done)).ok()
            })
            .collect();
        if workers.is_empty() {
            // no threads to be had: this one, a single core's worth
            run(0, done.clone());
        }
        // the gauge follows along here too
        while !workers.iter().all(|w| w.is_finished()) {
            std::thread::sleep(Duration::from_millis(200));
            let fps = device_fps(done.load(Ordering::Relaxed) as f64 / start.elapsed().as_secs_f64().max(0.001));
            crate::app::emit("benchDevice", json!({ "score": fps }));
        }
        for w in workers {
            let _ = w.join();
        }
        done.load(Ordering::Relaxed) as f64 / start.elapsed().as_secs_f64()
    })
    .await?;
    Ok(json!({ "threads": threads, "score": device_fps(rate), "source": "cpu" }))
}

#[cfg(test)]
mod tests {
    #[test]
    fn scores() {
        assert_eq!(super::net_score(0.0), 0);
        assert_eq!(super::net_score(80.4), 80);
        assert_eq!(super::net_score(940.0), 100);
    }
}
