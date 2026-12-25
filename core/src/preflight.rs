// a look at a link while the player opens it: a small range request says whether a video answers.
// links the addon says aren't cached are left alone (asking one may start a download there)
use crate::stremio::Stream;
use futures::StreamExt;
use reqwest::header::{CONTENT_LENGTH, CONTENT_RANGE, CONTENT_TYPE, RANGE};
use std::time::Duration;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Look {
    Good,
    /// it answered, and not with the video
    Bad,
    /// no clear answer: the player finds out
    Unclear,
}

/// a clip that says "not ready" or "limit reached" is a few mb where the release has hundreds
const CLIP: u64 = 25_000_000;

fn judge(status: u16, ctype: &str, head: &[u8], total: Option<u64>, claimed: Option<u64>) -> Look {
    match status {
        200..=299 => {}
        404 | 410 | 451 | 500..=599 => return Look::Bad,
        // a login, a limit, a player it doesn't know: the player's own request may still pass
        _ => return Look::Unclear,
    }
    let first = head.iter().copied().find(|b| !b.is_ascii_whitespace());
    if (ctype.contains("html") || ctype.contains("json")) && matches!(first, Some(b'<' | b'{' | b'[')) {
        return Look::Bad;
    }
    match (total, claimed) {
        (Some(t), Some(c)) if t > 0 && t < CLIP && c / 8 > t && !head.starts_with(b"#EXTM3U") => Look::Bad,
        _ => Look::Good,
    }
}

async fn once(s: &Stream, url: &str) -> Option<Look> {
    let mut rb = crate::http::CLIENT.get(url).timeout(Duration::from_secs(12));
    for (k, v) in &s.headers {
        rb = rb.header(k.as_str(), v.as_str());
    }
    let r = rb.header(RANGE, "bytes=0-1023").send().await.ok()?;
    let status = r.status().as_u16();
    let get = |k| r.headers().get(k).and_then(|v| v.to_str().ok()).unwrap_or("").to_lowercase();
    let ctype = get(CONTENT_TYPE);
    let total = match status {
        206 => get(CONTENT_RANGE).rsplit('/').next().and_then(|n| n.parse().ok()),
        _ => get(CONTENT_LENGTH).parse().ok(),
    };
    let head = r.bytes_stream().next().await.and_then(Result::ok).unwrap_or_default();
    Some(judge(status, &ctype, &head, total, s.size))
}

pub async fn look(s: &Stream) -> Look {
    let Some(url) = s.url.as_deref().filter(|u| u.starts_with("http") && !s.local && s.cached != Some(false)) else { return Look::Unclear };
    match once(s, url).await {
        // a server that stumbled once gets a second try
        Some(Look::Bad) => {
            tokio::time::sleep(Duration::from_millis(1200)).await;
            once(s, url).await.unwrap_or(Look::Unclear)
        }
        Some(l) => l,
        None => Look::Unclear,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_answers() {
        let mkv = [0x1a, 0x45, 0xdf, 0xa3];
        assert_eq!(judge(206, "video/x-matroska", &mkv, Some(900_000_000), Some(900_000_000)), Look::Good);
        assert_eq!(judge(404, "", b"", None, None), Look::Bad);
        assert_eq!(judge(503, "", b"", None, None), Look::Bad);
        assert_eq!(judge(429, "", b"", None, None), Look::Unclear);
        assert_eq!(judge(403, "text/html", b"<html>", None, None), Look::Unclear);
        assert_eq!(judge(200, "text/html", b"\n<!doctype html>", Some(4000), None), Look::Bad);
        // the type is wrong, the bytes are a video
        assert_eq!(judge(200, "text/html", &mkv, Some(900_000_000), None), Look::Good);
        // "not cached yet" as a clip
        assert_eq!(judge(206, "video/mp4", b"....ftyp", Some(3_000_000), Some(1_200_000_000)), Look::Bad);
        // a short cartoon in a season pack's size
        assert_eq!(judge(206, "video/mp4", b"....ftyp", Some(60_000_000), Some(8_000_000_000)), Look::Good);
        assert_eq!(judge(200, "application/vnd.apple.mpegurl", b"#EXTM3U\n", Some(3_000), Some(1_200_000_000)), Look::Good);
    }
}
