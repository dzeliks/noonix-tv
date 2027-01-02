// how much a stream may ask of this pc and its internet. setup recommends a level from the speed
// check; the ranking puts anything above it at the bottom with a warning (it may stutter here)
use crate::store;
use crate::stremio::Stream;
use serde_json::{json, Value};

pub struct Level {
    pub id: &'static str,
    pub max_res: u32,
    pub remux: bool,
    /// average bitrate cap, mbit/s
    pub max_mbps: Option<f64>,
    /// what the speed check should show for it to play smoothly (peaks run ~2x the average)
    pub net: f64,
    /// software 4k hevc 10-bit fps (bench.rs): a film needs 24, a remux's bits cost more on top
    pub device: u32,
}

pub const LEVELS: &[Level] = &[
    Level { id: "light", max_res: 1080, remux: false, max_mbps: Some(8.0), net: 0.0, device: 0 },
    Level { id: "hd", max_res: 1080, remux: false, max_mbps: Some(20.0), net: 25.0, device: 8 },
    Level { id: "4k", max_res: 2160, remux: false, max_mbps: Some(35.0), net: 50.0, device: 24 },
    Level { id: "max", max_res: 2160, remux: true, max_mbps: None, net: 120.0, device: 36 },
];

/// installs from before the levels keep what they had: everything
pub const DEFAULT: &str = "max";
/// the stored choice that follows the speed check: whatever it recommends at the time
pub const AUTO: &str = "auto";

/// the level a stored choice comes to (auto: the recommendation from the last readings)
fn pick(stored: Option<&str>, mbps: Option<f64>, device: Option<u32>) -> &'static Level {
    match stored {
        Some(AUTO) => level(recommend(mbps, device)),
        s => level(s.unwrap_or(DEFAULT)),
    }
}

fn readings(net: &Option<Value>, dev: &Option<Value>) -> (Option<f64>, Option<u32>) {
    (net.as_ref().and_then(Value::as_f64), dev.as_ref().and_then(Value::as_u64).map(|d| d as u32))
}

pub fn level(id: &str) -> &'static Level {
    LEVELS.iter().find(|l| l.id == id).unwrap_or_else(|| level(DEFAULT))
}

/// the highest level both measurements allow; one not measured doesn't hold it back,
/// except that nothing measured at all stays at 4k (a remux on an unknown line is a gamble)
pub fn recommend(mbps: Option<f64>, device: Option<u32>) -> &'static str {
    let fits = |l: &Level| mbps.is_none_or(|m| m >= l.net) && device.is_none_or(|d| d >= l.device);
    let best = LEVELS.iter().rev().find(|l| fits(l)).map_or("light", |l| l.id);
    if mbps.is_none() && device.is_none() && best == "max" { "4k" } else { best }
}

/// a lower level for this run only: the player kept stalling and the viewer took the suggestion.
/// never stored, so a full quit goes back to the chosen one
static SESSION: std::sync::Mutex<Option<&'static str>> = std::sync::Mutex::new(None);

pub fn session() -> Option<&'static str> {
    *SESSION.lock().unwrap_or_else(|e| e.into_inner())
}

/// lower of the two (a session level above the chosen one changes nothing)
fn held(l: &'static Level) -> &'static Level {
    let rank = |id: &str| LEVELS.iter().position(|x| x.id == id).unwrap_or(LEVELS.len());
    match session() {
        Some(s) if rank(s) < rank(l.id) => level(s),
        _ => l,
    }
}

/// the level one below what this stream is (for the suggestion): 4k -> hd, hd -> light, none under light
pub fn below(resolution: u32, remux: bool, now: &Level) -> Option<&'static Level> {
    let at = if remux { "max" } else if resolution > 1080 { "4k" } else if resolution > 720 { "hd" } else { "light" };
    let at = LEVELS.iter().position(|x| x.id == at)?.min(LEVELS.iter().position(|x| x.id == now.id)?);
    at.checked_sub(1).map(|i| &LEVELS[i])
}

/// rpc quality.session {id | null}: holds playback to that level until the app quits
pub fn set_session(id: Option<&str>) -> Option<&'static str> {
    let l = id.map(|i| level(i).id);
    *SESSION.lock().unwrap_or_else(|e| e.into_inner()) = l;
    l
}

pub async fn current() -> &'static Level {
    let got = store::with(|c| {
        let mode = store::get_setting(c, "app", "low_memory")?;
        let low_ram = store::get_setting(c, "app", "low_ram")?;
        let net = store::get_setting(c, "app", "bench_net")?;
        let dev = store::get_setting(c, "app", "bench_decode")?;
        Ok((store::get_setting(c, "app", "quality")?, low_memory(mode.as_ref().and_then(Value::as_str), low_ram.as_ref().and_then(Value::as_bool)), readings(&net, &dev)))
    })
    .await
    .ok();
    let (v, low, (mbps, dev)) = got.unwrap_or((None, false, (None, None)));
    held(capped(pick(v.as_ref().and_then(Value::as_str), mbps, dev), low))
}

/// low memory mode: "on", "off" or "auto" (the default: on where the client found little ram, low_ram)
pub fn low_memory(mode: Option<&str>, low_ram: Option<bool>) -> bool {
    match mode {
        Some("on") => true,
        Some("off") => false,
        _ => low_ram == Some(true),
    }
}

/// low memory keeps to 1080p (a 4k picture alone is four times the frames)
pub fn capped(l: &'static Level, low: bool) -> &'static Level {
    if low && l.max_res > 1080 { level("hd") } else { l }
}

/// above the level: too sharp, a remux it leaves out, or more bits per second than it allows
pub fn over(s: &Stream, l: &Level, runtime_min: Option<f64>) -> bool {
    if s.resolution > l.max_res {
        return true;
    }
    if !l.remux && s.source.as_deref() == Some("Remux") {
        return true;
    }
    l.max_mbps.is_some_and(|cap| mbps(s, runtime_min).is_some_and(|m| m > cap))
}

/// its average bitrate, from the size and how long the title runs (None: no size said)
pub fn mbps(s: &Stream, runtime_min: Option<f64>) -> Option<f64> {
    let mins = runtime_min.unwrap_or(if s.resolution >= 2160 { 120.0 } else { 50.0 });
    s.size.map(|size| size as f64 * 8.0 / (mins * 60.0) / 1e6)
}

/// what setup and settings show: the choice, the recommendation and why the ones above it may not play well
/// a new internet reading and when it was taken (settings shows "checked <when>")
pub async fn keep_reading(mbps: Value) -> anyhow::Result<()> {
    let at = json!(store::now());
    store::with(move |c| {
        store::set_setting(c, "app", "bench_net", &mbps)?;
        store::set_setting(c, "app", "bench_at", &at)
    })
    .await
}

pub async fn options() -> Value {
    let (net, dev, cur, low, on_open, at) = store::with(|c| {
        // bench_decode: 4k hdr fps. the old bench_device (sha-256 points) is left alone
        let mode = store::get_setting(c, "app", "low_memory")?;
        let low_ram = store::get_setting(c, "app", "low_ram")?;
        let low = low_memory(mode.as_ref().and_then(Value::as_str), low_ram.as_ref().and_then(Value::as_bool));
        let on_open = store::get_setting(c, "app", "bench_on_open")?.and_then(|v| v.as_bool()).unwrap_or(false);
        let at = store::get_setting(c, "app", "bench_at")?.and_then(|v| v.as_i64());
        Ok((store::get_setting(c, "app", "bench_net")?, store::get_setting(c, "app", "bench_decode")?, store::get_setting(c, "app", "quality")?, low, on_open, at))
    })
    .await
    .unwrap_or((None, None, None, false, false, None));
    let (mbps, device) = readings(&net, &dev);
    let stored = cur.as_ref().and_then(Value::as_str);
    let rec = recommend(mbps, device);
    let levels: Vec<Value> = LEVELS
        .iter()
        .map(|l| {
            json!({
                "id": l.id,
                "needMbps": l.net,
                "needDevice": l.device,
                "netOk": mbps.is_none_or(|m| m >= l.net),
                "deviceOk": device.is_none_or(|d| d >= l.device),
            })
        })
        .collect();
    json!({
        // what plays: with auto, the recommendation
        "current": pick(stored, mbps, device).id,
        "chosen": cur.is_some(),
        "auto": stored == Some(AUTO),
        // auto only: the internet is measured again each time the app opens (quality.opened)
        "checkOnOpen": on_open,
        // unix seconds of the last internet reading (none before this was kept)
        "checkedAt": if net.as_ref().is_some_and(|v| !v.is_null()) { at } else { None },
        "recommended": rec,
        // low memory mode holds playback to this level whatever is chosen
        "lowMemory": low,
        // this run only (the player's stall suggestion), gone on a full quit
        "session": session(),
        "mbps": mbps,
        "device": device,
        "levels": levels,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn auto_follows_the_readings() {
        assert_eq!(pick(Some(AUTO), Some(30.0), Some(10)).id, "hd");
        assert_eq!(pick(Some(AUTO), Some(200.0), Some(60)).id, "max");
        // nothing measured: 4k, never a remux gamble
        assert_eq!(pick(Some(AUTO), None, None).id, "4k");
        assert_eq!(pick(Some("light"), Some(200.0), Some(60)).id, "light");
        assert_eq!(pick(None, None, None).id, DEFAULT);
    }

    #[test]
    fn one_below_what_plays() {
        let max = level("max");
        assert_eq!(below(2160, true, max).map(|l| l.id), Some("4k"));
        assert_eq!(below(2160, false, max).map(|l| l.id), Some("hd"));
        assert_eq!(below(1080, false, max).map(|l| l.id), Some("light"));
        assert!(below(720, false, max).is_none());
        // a 4k stream on an hd setting (a local file): one below the setting
        assert_eq!(below(2160, false, level("hd")).map(|l| l.id), Some("light"));
    }

    #[test]
    fn low_memory_keeps_to_1080p() {
        assert!(low_memory(None, Some(true)));
        assert!(!low_memory(Some("auto"), None));
        assert!(low_memory(Some("on"), Some(false)));
        assert!(!low_memory(Some("off"), Some(true)));
        assert_eq!(capped(level("max"), true).id, "hd");
        assert_eq!(capped(level("4k"), true).id, "hd");
        assert_eq!(capped(level("light"), true).id, "light");
        assert_eq!(capped(level("max"), false).id, "max");
    }

    #[test]
    fn recommendation() {
        assert_eq!(recommend(Some(300.0), Some(100)), "max");
        assert_eq!(recommend(Some(300.0), Some(30)), "4k");
        assert_eq!(recommend(Some(300.0), Some(62)), "max");
        assert_eq!(recommend(Some(300.0), Some(20)), "hd");
        assert_eq!(recommend(Some(60.0), Some(100)), "4k");
        assert_eq!(recommend(Some(30.0), None), "hd");
        assert_eq!(recommend(Some(10.0), Some(100)), "light");
        assert_eq!(recommend(None, Some(5)), "light");
        assert_eq!(recommend(None, None), "4k");
        assert_eq!(recommend(None, Some(100)), "max");
    }

    #[test]
    fn above_the_level() {
        let mut s = crate::stremio::parse_release("Movie.2024.2160p.UHD.BluRay.REMUX.DV.HDR10.HEVC.TrueHD.Atmos.7.1-GRP");
        s.size = Some(70_000_000_000);
        assert!(over(&s, level("hd"), Some(120.0)));
        assert!(over(&s, level("4k"), Some(120.0)));
        assert!(!over(&s, level("max"), Some(120.0)));
        let mut web = crate::stremio::parse_release("Show.S01E01.2160p.WEB-DL.DDP5.1.HDR.HEVC-GRP");
        web.size = Some(8_000_000_000);
        assert!(!over(&web, level("4k"), Some(55.0)));
        assert!(over(&web, level("light"), Some(55.0)));
        // a level never filters what it can't measure
        web.size = None;
        web.resolution = 1080;
        assert!(!over(&web, level("light"), None));
    }
}
