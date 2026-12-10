// titlovi.com: the region's own subtitle site (serbian, croatian, bosnian, slovenian, macedonian,
// english). its api wants a free account; the user signs in once (settings › accounts) and the
// token lasts a week. same endpoints as titlovi's official kodi addon. downloads come zipped
use crate::config;
use crate::http::{self, Req};
use anyhow::{bail, Context, Result};
use serde_json::{json, Value};

const API: &str = "https://kodi.titlovi.com/api/subtitles";
pub const USERNAME: &str = "TITLOVI_USERNAME";
pub const PASSWORD: &str = "TITLOVI_PASSWORD";

/// (our code, titlovi's name)
const LANGS: &[(&str, &str)] = &[("sr", "Srpski"), ("hr", "Hrvatski"), ("bs", "Bosanski"), ("sl", "Slovenski"), ("mk", "Makedonski"), ("en", "English")];

pub fn on() -> bool {
    config::has_secret(USERNAME) && config::has_secret(PASSWORD)
}

static TOKEN: once_cell::sync::Lazy<tokio::sync::Mutex<Option<(String, i64, i64)>>> = once_cell::sync::Lazy::new(|| tokio::sync::Mutex::new(None));

/// (token, user id): kept for six days (titlovi gives seven)
async fn login(force: bool) -> Result<(String, i64)> {
    let (Some(user), Some(pass)) = (config::secret(USERNAME), config::secret(PASSWORD)) else { bail!("not signed in to titlovi.com") };
    let mut slot = TOKEN.lock().await;
    if let Some((t, id, until)) = slot.as_ref() {
        if !force && *until > crate::store::now() {
            return Ok((t.clone(), *id));
        }
    }
    let url = format!("{API}/gettoken?username={}&password={}&json=true", urlencoding::encode(&user), urlencoding::encode(&pass));
    // its server wants a length on the post: an empty form gives it one (0)
    let post = Req { method: reqwest::Method::POST, form: Some(Vec::new()), retries: 0, ..Req::get(url) }.timeout(10);
    let (status, body) = http::send(&post).await?;
    if status.as_u16() == 401 {
        bail!("titlovi.com didn't accept that name or password");
    }
    http::ensure(status.is_success(), "titlovi.com didn't answer")?;
    let v: Value = serde_json::from_slice(&body).context("titlovi.com answered oddly")?;
    let token = v.get("Token").and_then(Value::as_str).context("titlovi.com didn't sign in")?.to_owned();
    let id = v.get("UserId").and_then(Value::as_i64).unwrap_or(0);
    *slot = Some((token.clone(), id, crate::store::now() + 6 * 86400));
    Ok((token, id))
}

/// for settings: the account works
pub async fn check() -> Result<String> {
    login(true).await?;
    Ok("Signed in to Titlovi.com".into())
}

/// candidates for these languages: (2-letter lang, attributes, (id, type))
pub async fn search(imdb: &str, title: &str, season: Option<i64>, episode: Option<i64>, langs: &[String]) -> Result<Vec<(String, Value, String, i64)>> {
    let names: Vec<&str> = LANGS.iter().filter(|(c, _)| langs.iter().any(|l| l == c)).map(|(_, n)| *n).collect();
    if names.is_empty() || !on() {
        return Ok(Vec::new());
    }
    let ask = |token: &str, uid: i64| {
        let mut q: Vec<(String, String)> = vec![("imdbID".into(), imdb.to_owned()), ("lang".into(), names.join("|")), ("json".into(), "true".into())];
        if !title.is_empty() {
            q.push(("query".into(), title.to_owned()));
        }
        if let (Some(s), Some(e)) = (season, episode) {
            q.push(("season".into(), s.to_string()));
            q.push(("episode".into(), e.to_string()));
        }
        q.push(("token".into(), token.to_owned()));
        q.push(("userid".into(), uid.to_string()));
        let qs: Vec<String> = q.iter().map(|(k, v)| format!("{k}={}", urlencoding::encode(v))).collect();
        Req::get(format!("{API}/search?{}", qs.join("&"))).timeout(8)
    };
    let (token, uid) = login(false).await?;
    let (mut status, mut body) = http::send(&ask(&token, uid)).await?;
    // a token that ran out early: once more with a new one
    if status.as_u16() == 401 {
        let (token, uid) = login(true).await?;
        (status, body) = http::send(&ask(&token, uid)).await?;
    }
    http::ensure(status.is_success(), "titlovi.com search failed")?;
    let v: Value = serde_json::from_slice(&body).context("titlovi.com answered oddly")?;
    Ok(v.get("SubtitleResults")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|r| {
            let lang = r.get("Lang").and_then(Value::as_str)?;
            let code = LANGS.iter().find(|(_, n)| n.eq_ignore_ascii_case(lang))?.0;
            let id = r.get("Id").and_then(|x| x.as_i64().or_else(|| x.as_str()?.parse().ok()))?;
            let kind = r.get("Type").map(|t| t.as_str().map(str::to_owned).unwrap_or_else(|| t.to_string())).unwrap_or_else(|| "1".into());
            // an episode search also answers other episodes of the season
            if let (Some(s), Some(e)) = (season, episode) {
                let n = |k: &str| r.get(k).and_then(Value::as_i64).unwrap_or(-1);
                if (n("Season") > 0 && n("Season") != s) || (n("Episode") > 0 && n("Episode") != e) {
                    return None;
                }
            }
            let release = r.get("Release").and_then(Value::as_str).unwrap_or("").trim().to_owned();
            let attr = json!({
                "release": release,
                "title": release,
                "download_count": r.get("DownloadCount").and_then(Value::as_f64).unwrap_or(0.0),
                "ratings": r.get("Rating").and_then(Value::as_f64).unwrap_or(0.0),
            });
            Some((code.to_owned(), attr, kind, id))
        })
        .collect())
}

/// one subtitle: its zip, and the largest subtitle file in it (the cd1 / cd2 kind are rare now)
pub async fn download(kind: &str, id: i64) -> Result<Vec<u8>> {
    let url = format!("https://titlovi.com/download/?type={kind}&mediaid={id}");
    let (status, body) = http::send(&Req::get(url).header("Referer", "https://titlovi.com/").timeout(10)).await?;
    http::ensure(status.is_success() && body.len() > 22, "titlovi.com download failed")?;
    unzip_largest(&body).context("titlovi.com sent something other than a subtitle")
}

/// the largest .srt / .sub / .ass / .vtt in a zip (stored or deflated entries)
fn unzip_largest(zip: &[u8]) -> Result<Vec<u8>> {
    use std::io::Read;
    let u16_at = |i: usize| zip.get(i..i + 2).map(|b| u16::from_le_bytes([b[0], b[1]]) as usize);
    let u32_at = |i: usize| zip.get(i..i + 4).map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]]) as usize);
    // the central directory has the true sizes (local headers may defer them to a trailer)
    let end = (0..zip.len().saturating_sub(21)).rev().find(|&i| zip[i..].starts_with(b"PK\x05\x06")).context("not a zip")?;
    let count = u16_at(end + 10).context("bad zip")?;
    let mut at = u32_at(end + 16).context("bad zip")?;
    let mut best: Option<(usize, usize, usize, u16)> = None; // (size, local offset, compressed, method)
    for _ in 0..count {
        anyhow::ensure!(zip.get(at..at + 4) == Some(b"PK\x01\x02"), "bad zip");
        let method = u16_at(at + 10).context("bad zip")? as u16;
        let comp = u32_at(at + 20).context("bad zip")?;
        let size = u32_at(at + 24).context("bad zip")?;
        let (nl, xl, cl) = (u16_at(at + 28).context("bad zip")?, u16_at(at + 30).context("bad zip")?, u16_at(at + 32).context("bad zip")?);
        let local = u32_at(at + 42).context("bad zip")?;
        let name = String::from_utf8_lossy(zip.get(at + 46..at + 46 + nl).context("bad zip")?).to_lowercase();
        if [".srt", ".sub", ".ass", ".ssa", ".vtt"].iter().any(|e| name.ends_with(e)) && best.is_none_or(|b| size > b.0) {
            best = Some((size, local, comp, method));
        }
        at += 46 + nl + xl + cl;
    }
    let (size, local, comp, method) = best.context("no subtitle in the zip")?;
    anyhow::ensure!(size <= 8 << 20, "too large for a subtitle");
    anyhow::ensure!(zip.get(local..local + 4) == Some(b"PK\x03\x04"), "bad zip");
    let start = local + 30 + u16_at(local + 26).context("bad zip")? + u16_at(local + 28).context("bad zip")?;
    let data = zip.get(start..start + comp).context("bad zip")?;
    match method {
        0 => Ok(data.to_vec()),
        8 => {
            let mut out = Vec::with_capacity(size);
            flate2::read::DeflateDecoder::new(data).take(8 << 20).read_to_end(&mut out)?;
            Ok(out)
        }
        m => bail!("zip method {m}"),
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn reads_a_zip() {
        // a zip with a stored readme and a deflated subtitle, made by python's zipfile
        let zip = std::process::Command::new("python3")
            .args(["-I", "-c", "import io,zipfile,sys\nb=io.BytesIO()\nz=zipfile.ZipFile(b,'w')\nz.writestr('readme.txt','x'*900)\nz.writestr(zipfile.ZipInfo('Film.sr.srt'),'1\\n00:00:01,000 --> 00:00:02,000\\nzdravo\\n'*50,compress_type=zipfile.ZIP_DEFLATED)\nz.close()\nsys.stdout.buffer.write(b.getvalue())"])
            .output();
        let Ok(out) = zip else { return };
        if !out.status.success() {
            return;
        }
        let got = super::unzip_largest(&out.stdout).unwrap();
        assert!(String::from_utf8(got).unwrap().starts_with("1\n00:00:01,000 --> 00:00:02,000\nzdravo"));
        assert!(super::unzip_largest(b"not a zip at all, just some text here").is_err());
    }
}
