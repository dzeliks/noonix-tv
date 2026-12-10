//! usenet and archive streams (stremio's nzbUrl + servers, and rarUrls / zipUrls / tarUrls): the video
//! inside is read on demand and served to the player over loopback http with ranges, like torrents.
//! nzb: articles from the user's own news servers (nntp / nntps), yEnc decoded. rar sets are read
//! through when stored (usenet video releases are), zip only when stored, tar always. compressed or
//! password-protected archives and par2 repair: not playable (as in stremio's own server)

use anyhow::{anyhow, bail, Context, Result};
use futures::StreamExt;
use once_cell::sync::Lazy;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::{HashMap, VecDeque};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt, BufReader};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::{OnceCell, Semaphore};

/// what a stream points at when it has no plain url or torrent: an nzb or an archive's volumes
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Packed {
    /// "nzb", "rar", "zip" or "tar"
    pub kind: String,
    /// the nzb's address, or the archive's volumes in order
    pub urls: Vec<String>,
    /// the volumes' sizes when the addon gave them
    #[serde(default)]
    pub sizes: Vec<Option<u64>>,
    /// nntp(s)://user:pass@host:port/connections (secret: never logged)
    #[serde(default)]
    pub servers: Vec<String>,
}

/// stremio's fields on a stream object -> what noonix tv can play of them (7z and tgz compress: not)
pub fn from_stream(s: &Value) -> Option<Packed> {
    if let Some(nzb) = s.get("nzbUrl").and_then(Value::as_str).filter(|u| u.starts_with("http")) {
        let servers: Vec<String> = s.get("servers").and_then(Value::as_array)?.iter().filter_map(|v| v.as_str().map(str::to_owned)).collect();
        if servers.iter().any(|v| server(v).is_ok()) {
            return Some(Packed { kind: "nzb".into(), urls: vec![nzb.to_owned()], sizes: vec![None], servers });
        }
        return None;
    }
    for (field, kind) in [("rarUrls", "rar"), ("zipUrls", "zip"), ("tarUrls", "tar")] {
        let Some(parts) = s.get(field).and_then(Value::as_array).filter(|a| !a.is_empty()) else { continue };
        let mut p = Packed { kind: kind.into(), ..Default::default() };
        for v in parts {
            let url = v.get("url").and_then(Value::as_str).or(v.as_str()).filter(|u| u.starts_with("http"))?;
            p.urls.push(url.to_owned());
            p.sizes.push(v.get("bytes").and_then(Value::as_u64));
        }
        return Some(p);
    }
    None
}

// ---- news servers

#[derive(Debug, Clone, PartialEq)]
struct Server {
    host: String,
    port: u16,
    tls: bool,
    user: String,
    pass: String,
    conns: usize,
}

fn server(s: &str) -> Result<Server> {
    let u = url::Url::parse(s.trim()).context("not a news server address")?;
    let tls = match u.scheme() {
        "nntps" | "snews" => true,
        "nntp" | "news" => false,
        _ => bail!("not a news server address"),
    };
    let dec = |t: &str| urlencoding::decode(t).map(|c| c.into_owned()).unwrap_or_else(|_| t.to_owned());
    Ok(Server {
        host: u.host_str().filter(|h| !h.is_empty()).context("no host")?.trim_matches(['[', ']']).to_owned(),
        port: u.port().unwrap_or(if tls { 563 } else { 119 }),
        tls,
        user: dec(u.username()),
        pass: u.password().map(dec).unwrap_or_default(),
        conns: u.path().trim_matches('/').parse::<usize>().unwrap_or(4).clamp(1, 20),
    })
}

trait Io: AsyncRead + AsyncWrite + Unpin + Send {}
impl<T: AsyncRead + AsyncWrite + Unpin + Send> Io for T {}

static TLS: Lazy<Result<Arc<rustls::ClientConfig>, String>> = Lazy::new(|| {
    use rustls_platform_verifier::BuilderVerifierExt;
    let cfg = rustls::ClientConfig::builder_with_provider(Arc::new(rustls::crypto::aws_lc_rs::default_provider()))
        .with_safe_default_protocol_versions()
        .map_err(|e| e.to_string())?
        .with_platform_verifier()
        .map_err(|e| e.to_string())?
        .with_no_client_auth();
    Ok(Arc::new(cfg))
});

struct Conn {
    io: BufReader<Box<dyn Io>>,
}

/// what a server said, short (never the command: AUTHINFO carries the password)
fn said(line: &str) -> String {
    line.chars().take(80).collect()
}

impl Conn {
    async fn open(s: &Server) -> Result<Conn> {
        let tcp = tokio::time::timeout(Duration::from_secs(15), TcpStream::connect((s.host.as_str(), s.port)))
            .await
            .map_err(|_| anyhow!("{} didn't answer", s.host))??;
        tcp.set_nodelay(true).ok();
        let io: Box<dyn Io> = if s.tls {
            let cfg = TLS.as_ref().map_err(|e| anyhow!("tls: {e}"))?.clone();
            let name = rustls::pki_types::ServerName::try_from(s.host.clone())?;
            Box::new(tokio::time::timeout(Duration::from_secs(15), tokio_rustls::TlsConnector::from(cfg).connect(name, tcp)).await??)
        } else {
            Box::new(tcp)
        };
        let mut c = Conn { io: BufReader::with_capacity(256 * 1024, io) };
        let hello = c.line().await?;
        if !hello.starts_with("200") && !hello.starts_with("201") {
            bail!("{} said {}", s.host, said(&hello));
        }
        if !s.user.is_empty() {
            let r = c.cmd(&format!("AUTHINFO USER {}", s.user)).await?;
            let r = if r.starts_with("381") { c.cmd(&format!("AUTHINFO PASS {}", s.pass)).await? } else { r };
            if !r.starts_with("281") {
                bail!("{} didn't take the login ({})", s.host, said(&r));
            }
        }
        Ok(c)
    }

    async fn line(&mut self) -> Result<String> {
        let mut b = Vec::new();
        let n = tokio::time::timeout(Duration::from_secs(30), self.io.read_until(b'\n', &mut b)).await??;
        if n == 0 {
            bail!("the news server closed the connection");
        }
        Ok(String::from_utf8_lossy(&b).trim_end().to_owned())
    }

    async fn cmd(&mut self, c: &str) -> Result<String> {
        let w = self.io.get_mut();
        w.write_all(c.as_bytes()).await?;
        w.write_all(b"\r\n").await?;
        w.flush().await?;
        self.line().await
    }

    /// an article's body, dot-unstuffed; None: this server doesn't have it
    async fn body(&mut self, id: &str) -> Result<Option<Vec<u8>>> {
        let id = if id.starts_with('<') { id.to_owned() } else { format!("<{id}>") };
        let r = self.cmd(&format!("BODY {id}")).await?;
        if r.starts_with("430") || r.starts_with("423") {
            return Ok(None);
        }
        if !r.starts_with("222") {
            bail!("the news server said {}", said(&r));
        }
        let mut out = Vec::with_capacity(800 * 1024);
        let mut line = Vec::with_capacity(256);
        loop {
            line.clear();
            let n = tokio::time::timeout(Duration::from_secs(30), self.io.read_until(b'\n', &mut line)).await??;
            if n == 0 {
                bail!("the news server closed the connection");
            }
            if line == b".\r\n" || line == b".\n" {
                return Ok(Some(out));
            }
            out.extend_from_slice(if line.starts_with(b"..") { &line[1..] } else { &line });
            if out.len() > 16 << 20 {
                bail!("an article bigger than any part should be");
            }
        }
    }
}

/// the user's servers in their order (a later one is a backup for what an earlier one lacks), each with
/// as many connections as its address allows
struct Pool {
    servers: Vec<Server>,
    idle: Vec<Mutex<Vec<Conn>>>,
    slots: Vec<Semaphore>,
}

impl Pool {
    fn new(addrs: &[String]) -> Result<Pool> {
        let servers: Vec<Server> = addrs.iter().filter_map(|a| server(a).ok()).collect();
        if servers.is_empty() {
            bail!("This usenet source has no news server");
        }
        Ok(Pool {
            idle: servers.iter().map(|_| Mutex::new(Vec::new())).collect(),
            slots: servers.iter().map(|s| Semaphore::new(s.conns)).collect(),
            servers,
        })
    }

    fn width(&self) -> usize {
        self.servers.iter().map(|s| s.conns).sum::<usize>().clamp(1, 24)
    }

    async fn article(&self, id: &str) -> Result<Vec<u8>> {
        let mut why = anyhow!("This usenet release is missing parts");
        for (i, s) in self.servers.iter().enumerate() {
            let _slot = self.slots[i].acquire().await?;
            // a kept connection may have timed out on the server's side: one fresh try after it
            for fresh in [false, true] {
                let kept = if fresh { None } else { self.idle[i].lock().unwrap().pop() };
                let mut c = match kept {
                    Some(c) => c,
                    None => match Conn::open(s).await {
                        Ok(c) => c,
                        Err(e) => {
                            why = e;
                            break;
                        }
                    },
                };
                match c.body(id).await {
                    Ok(Some(b)) => {
                        self.idle[i].lock().unwrap().push(c);
                        return Ok(b);
                    }
                    Ok(None) => {
                        self.idle[i].lock().unwrap().push(c);
                        break;
                    }
                    Err(e) => why = e,
                }
            }
        }
        Err(why)
    }
}

// ---- yEnc

#[derive(Debug, Default)]
struct Part {
    name: String,
    /// the whole file's size
    size: u64,
    /// where this part starts in the file
    begin: u64,
    data: Vec<u8>,
}

fn kv<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let at = line.find(&format!(" {key}="))? + key.len() + 2;
    let rest = &line[at..];
    // name= runs to the end of the line, the rest end at a space
    Some(if key == "name" { rest } else { rest.split(' ').next().unwrap_or("") })
}

fn ydecode(body: &[u8]) -> Result<Part> {
    let mut p = Part::default();
    let (mut began, mut esc) = (false, false);
    for raw in body.split(|b| *b == b'\n') {
        let line = raw.strip_suffix(b"\r").unwrap_or(raw);
        if line.starts_with(b"=ybegin ") {
            let l = String::from_utf8_lossy(line);
            p.size = kv(&l, "size").and_then(|v| v.parse().ok()).context("a part without its size")?;
            p.name = kv(&l, "name").unwrap_or("").trim().to_owned();
            began = true;
            continue;
        }
        if line.starts_with(b"=ypart ") {
            let l = String::from_utf8_lossy(line);
            p.begin = kv(&l, "begin").and_then(|v| v.parse::<u64>().ok()).context("a part without its place")?.saturating_sub(1);
            continue;
        }
        if line.starts_with(b"=yend") {
            break;
        }
        if !began {
            continue;
        }
        for &b in line {
            if esc {
                p.data.push(b.wrapping_sub(64).wrapping_sub(42));
                esc = false;
            } else if b == b'=' {
                esc = true;
            } else {
                p.data.push(b.wrapping_sub(42));
            }
        }
    }
    if !began {
        bail!("an article that isn't yEnc");
    }
    Ok(p)
}

// ---- nzb

#[derive(Debug, Clone)]
struct NzbFile {
    subject: String,
    /// message ids by part number
    segs: Vec<String>,
}

fn parse_nzb(xml: &str) -> Result<Vec<NzbFile>> {
    use quick_xml::events::Event;
    let mut r = quick_xml::Reader::from_str(xml);
    let mut files = Vec::new();
    let (mut cur, mut segs): (Option<String>, Vec<(u32, String)>) = (None, Vec::new());
    let mut num: Option<u32> = None;
    loop {
        match r.read_event()? {
            Event::Start(e) if e.local_name().as_ref() == "file" => {
                let subject = e.attributes().flatten().find(|a| a.key.local_name().as_ref() == "subject").map(|a| a.normalized_value(quick_xml::XmlVersion::default()).map(|v| v.into_owned()).unwrap_or_default());
                cur = Some(subject.unwrap_or_default());
                segs.clear();
            }
            Event::Start(e) if e.local_name().as_ref() == "segment" => {
                num = e.attributes().flatten().find(|a| a.key.local_name().as_ref() == "number").and_then(|a| a.value.parse().ok());
            }
            Event::Text(t) => {
                if let Some(n) = num.take() {
                    let id = t.as_ref().trim().to_owned();
                    if !id.is_empty() {
                        segs.push((n, id));
                    }
                }
            }
            Event::End(e) if e.local_name().as_ref() == "file" => {
                if let Some(subject) = cur.take() {
                    segs.sort_by_key(|s| s.0);
                    segs.dedup_by_key(|s| s.0);
                    if !segs.is_empty() {
                        files.push(NzbFile { subject, segs: segs.drain(..).map(|s| s.1).collect() });
                    }
                }
            }
            Event::Eof => break,
            _ => {}
        }
    }
    if files.is_empty() {
        bail!("That isn't an nzb");
    }
    Ok(files)
}

/// the file name a subject carries ("[01/40] - "x.part01.rar" yEnc (1/80)")
fn subject_name(s: &str) -> String {
    let q: Vec<&str> = s.split('"').collect();
    if q.len() >= 3 && !q[1].trim().is_empty() {
        return q[1].trim().to_owned();
    }
    s.split_whitespace().find(|w| w.contains('.') && w.len() > 3).unwrap_or(s).to_owned()
}

const VIDEO: &[&str] = &["mkv", "mp4", "m4v", "avi", "mov", "wmv", "ts", "m2ts", "webm", "mpg", "mpeg"];
const JUNK: &[&str] = &["par2", "nfo", "sfv", "srr", "nzb", "jpg", "jpeg", "png", "txt", "url", "db", "exe", "srt", "sub", "idx"];

fn ext(name: &str) -> String {
    name.rsplit_once('.').map(|(_, e)| e.to_ascii_lowercase()).unwrap_or_default()
}

fn is_video(name: &str) -> bool {
    VIDEO.contains(&ext(name).as_str()) && !name.to_ascii_lowercase().contains("sample")
}

// ---- what's read: news articles of one file, or one file over http

type Slot = Arc<OnceCell<Arc<Part>>>;
type Key = (usize, usize);

/// decoded parts kept for a while (the player re-reads, and reads ahead); a part is ~0.7 mb
struct Parts {
    map: Mutex<(HashMap<Key, Slot>, VecDeque<Key>)>,
}

const KEEP: usize = 48;

impl Parts {
    fn cell(&self, key: (usize, usize)) -> Slot {
        let mut m = self.map.lock().unwrap();
        if let Some(c) = m.0.get(&key) {
            return c.clone();
        }
        let c = Arc::new(OnceCell::new());
        m.0.insert(key, c.clone());
        m.1.push_back(key);
        while m.1.len() > KEEP {
            if let Some(old) = m.1.pop_front() {
                m.0.remove(&old);
            }
        }
        c
    }
}

enum Piece {
    News {
        index: usize,
        name: String,
        segs: Vec<String>,
        /// decoded bytes per part (every part but the last)
        part: u64,
        size: u64,
    },
    Http {
        url: String,
        size: u64,
    },
}

impl Piece {
    fn len(&self) -> u64 {
        match self {
            Piece::News { size, .. } | Piece::Http { size, .. } => *size,
        }
    }
}

struct Store {
    pool: Option<Pool>,
    parts: Parts,
}

impl Store {
    async fn news(&self, file: usize, seg: usize, id: &str) -> Result<Arc<Part>> {
        let pool = self.pool.as_ref().context("no news server")?;
        let cell = self.parts.cell((file, seg));
        cell.get_or_try_init(|| async { Ok::<_, anyhow::Error>(Arc::new(ydecode(&pool.article(id).await?)?)) }).await.cloned()
    }

    /// up to `len` bytes at `off` of a piece (fewer at its end)
    async fn read(&self, p: &Piece, off: u64, len: usize) -> Result<Vec<u8>> {
        let end = (off + len as u64).min(p.len());
        if off >= end {
            return Ok(Vec::new());
        }
        match p {
            Piece::News { index, segs, part, .. } => {
                let mut out = Vec::with_capacity((end - off) as usize);
                let mut at = off;
                while at < end {
                    let i = (at / part) as usize;
                    let got = self.news(*index, i, segs.get(i).context("past the last part")?).await?;
                    if got.begin != i as u64 * part {
                        bail!("This usenet release is split in a way Noonix TV can't read");
                    }
                    let from = (at - got.begin) as usize;
                    let to = ((end - got.begin) as usize).min(got.data.len());
                    if from >= to {
                        bail!("This usenet release has a short part");
                    }
                    out.extend_from_slice(&got.data[from..to]);
                    at += (to - from) as u64;
                }
                Ok(out)
            }
            Piece::Http { url, .. } => {
                let r = crate::http::CLIENT
                    .get(url)
                    .header(reqwest::header::RANGE, format!("bytes={off}-{}", end - 1))
                    .timeout(Duration::from_secs(60))
                    .send()
                    .await
                    .map_err(|e| anyhow!("{}", e.without_url()))?;
                if r.status().as_u16() != 206 {
                    bail!("the archive's server doesn't send parts of files ({})", r.status());
                }
                let b = r.bytes().await.map_err(|e| anyhow!("{}", e.without_url()))?;
                Ok(b.to_vec())
            }
        }
    }

    /// the next parts fetched before the player asks (one per connection)
    fn ahead(self: &Arc<Self>, p: &Piece, off: u64) {
        let Piece::News { index, segs, part, .. } = p else { return };
        let Some(pool) = &self.pool else { return };
        let first = (off / part) as usize;
        for (i, seg) in segs.iter().enumerate().skip(first).take(pool.width()) {
            let cell = self.parts.cell((*index, i));
            if cell.initialized() {
                continue;
            }
            let (me, id, file) = (self.clone(), seg.clone(), *index);
            tokio::spawn(async move {
                let _ = me.news(file, i, &id).await;
            });
        }
    }
}

// ---- the video inside: spans of pieces

#[derive(Debug, Clone, Copy, PartialEq)]
struct Span {
    piece: usize,
    at: u64,
    len: u64,
}

pub struct Video {
    store: Arc<Store>,
    pieces: Vec<Piece>,
    spans: Vec<Span>,
    pub name: String,
    pub size: u64,
}

impl Video {
    fn locate(&self, off: u64) -> Option<(usize, u64)> {
        let mut base = 0;
        for (i, s) in self.spans.iter().enumerate() {
            if off < base + s.len {
                return Some((i, off - base));
            }
            base += s.len;
        }
        None
    }

    /// up to `len` bytes at `off` (fewer where a span ends)
    async fn read(&self, off: u64, len: usize) -> Result<Vec<u8>> {
        let (i, inside) = self.locate(off).context("past the end")?;
        let s = self.spans[i];
        let n = (len as u64).min(s.len - inside) as usize;
        let p = &self.pieces[s.piece];
        let out = self.store.read(p, s.at + inside, n).await?;
        self.store.ahead(p, s.at + inside + out.len() as u64);
        Ok(out)
    }
}

async fn at(store: &Store, p: &Piece, off: u64, n: usize) -> Result<Vec<u8>> {
    let mut out = Vec::with_capacity(n);
    while out.len() < n {
        let got = store.read(p, off + out.len() as u64, n - out.len()).await?;
        if got.is_empty() {
            break;
        }
        out.extend_from_slice(&got);
    }
    Ok(out)
}

// ---- rar (4 and 5): stored files, across volumes

#[derive(Debug, Clone, PartialEq)]
struct RarEntry {
    name: String,
    stored: bool,
    locked: bool,
    dir: bool,
    size: u64,
    data_at: u64,
    data_len: u64,
}

const RAR4: &[u8] = b"Rar!\x1a\x07\x00";
const RAR5: &[u8] = b"Rar!\x1a\x07\x01\x00";

fn vint(b: &[u8], pos: &mut usize) -> Result<u64> {
    let mut v = 0u64;
    for shift in (0..64).step_by(7) {
        let x = *b.get(*pos).context("a cut rar header")?;
        *pos += 1;
        v |= u64::from(x & 0x7f) << shift;
        if x & 0x80 == 0 {
            return Ok(v);
        }
    }
    bail!("a broken rar header")
}

fn le(b: &[u8], at: usize, n: usize) -> Result<u64> {
    let s = b.get(at..at + n).context("a cut header")?;
    Ok(s.iter().rev().fold(0u64, |v, x| (v << 8) | u64::from(*x)))
}

/// from the volume's first bytes when they hold it, else fetched
async fn head(first: &[u8], store: &Store, p: &Piece, off: u64, n: usize) -> Result<Vec<u8>> {
    match first.get(off as usize..off as usize + n) {
        Some(b) => Ok(b.to_vec()),
        None => at(store, p, off, n).await,
    }
}

/// the entries of one volume, read header by header (only headers are fetched, never the data)
async fn rar_volume(store: &Store, p: &Piece) -> Result<Vec<RarEntry>> {
    let len = p.len();
    // the headers mostly sit in the first 64 kb: one read for them (a request each over http)
    let first = at(store, p, 0, len.min(64 * 1024) as usize).await?;
    let sig = head(&first, store, p, 0, 8).await?;
    let mut out = Vec::new();
    if sig.starts_with(RAR5) {
        let mut pos = 8u64;
        while pos + 7 < len && out.len() < 10_000 {
            let top = head(&first, store, p, pos, 4 + 3).await?;
            let mut k = 4;
            let hsize = vint(&top, &mut k)?;
            if hsize == 0 || hsize > 2 << 20 {
                bail!("a broken rar header");
            }
            let h = head(&first, store, p, pos + k as u64, hsize as usize).await?;
            let mut i = 0;
            let kind = vint(&h, &mut i)?;
            let flags = vint(&h, &mut i)?;
            let extra = if flags & 1 != 0 { vint(&h, &mut i)? } else { 0 };
            let data = if flags & 2 != 0 { vint(&h, &mut i)? } else { 0 };
            let data_at = pos + k as u64 + hsize;
            match kind {
                4 => bail!("This archive has a password"),
                5 => break,
                2 => {
                    let fflags = vint(&h, &mut i)?;
                    let size = vint(&h, &mut i)?;
                    let _attrs = vint(&h, &mut i)?;
                    if fflags & 2 != 0 {
                        i += 4;
                    }
                    if fflags & 4 != 0 {
                        i += 4;
                    }
                    let comp = vint(&h, &mut i)?;
                    let _os = vint(&h, &mut i)?;
                    let nlen = vint(&h, &mut i)? as usize;
                    let name = String::from_utf8_lossy(h.get(i..i + nlen).context("a cut rar name")?).into_owned();
                    // extra records at the header's end: type 1 = encryption
                    let mut locked = false;
                    if extra > 0 && extra <= hsize {
                        let mut e = (hsize - extra) as usize;
                        while e < h.len() {
                            let rsize = vint(&h, &mut e)? as usize;
                            let start = e;
                            if vint(&h, &mut e)? == 1 {
                                locked = true;
                            }
                            e = start + rsize;
                        }
                    }
                    out.push(RarEntry { name, stored: (comp >> 7) & 7 == 0, locked, dir: fflags & 1 != 0, size, data_at, data_len: data });
                }
                _ => {}
            }
            pos = data_at + data;
        }
    } else if sig.starts_with(RAR4) {
        let mut pos = 7u64;
        while pos + 7 <= len && out.len() < 10_000 {
            let b = head(&first, store, p, pos, 7).await?;
            let (kind, flags, hsize) = (b[2], le(&b, 3, 2)?, le(&b, 5, 2)?);
            if hsize < 7 {
                bail!("a broken rar header");
            }
            let h = head(&first, store, p, pos, hsize as usize).await?;
            let add = if flags & 0x8000 != 0 { le(&h, 7, 4)? } else { 0 };
            match kind {
                0x73 if flags & 0x80 != 0 => bail!("This archive has a password"),
                0x7b => break,
                0x74 => {
                    let big = flags & 0x100 != 0;
                    let pack = le(&h, 7, 4)? | if big { le(&h, 32, 4)? << 32 } else { 0 };
                    let size = le(&h, 11, 4)? | if big { le(&h, 36, 4)? << 32 } else { 0 };
                    let nlen = le(&h, 26, 2)? as usize;
                    let at_name = if big { 40 } else { 32 };
                    let raw = h.get(at_name..at_name + nlen).context("a cut rar name")?;
                    // a unicode name follows the ascii one after a zero
                    let raw = raw.split(|c| *c == 0).next().unwrap_or(raw);
                    out.push(RarEntry {
                        name: String::from_utf8_lossy(raw).replace('\\', "/"),
                        stored: h[25] == 0x30,
                        locked: flags & 0x04 != 0,
                        dir: flags & 0xe0 == 0xe0,
                        size,
                        data_at: pos + hsize,
                        data_len: pack,
                    });
                    pos += hsize + pack;
                    continue;
                }
                _ => {}
            }
            pos += hsize + add;
        }
    } else {
        bail!("not a rar archive");
    }
    Ok(out)
}

/// volumes in order: x.part01.rar.., or x.rar then x.r00, x.r01.. (x.s00 after x.r99)
fn volume_order(name: &str) -> (String, i64) {
    let n = name.to_ascii_lowercase();
    if let Some(c) = Lazy::force(&PART_RE).captures(&n) {
        return (c[1].to_owned(), c[2].parse().unwrap_or(0));
    }
    if let Some(base) = n.strip_suffix(".rar") {
        return (base.to_owned(), -1);
    }
    if let Some((base, e)) = n.rsplit_once('.') {
        let b = e.as_bytes();
        if b.len() == 3 && (b'r'..=b'z').contains(&b[0]) && b[1].is_ascii_digit() && b[2].is_ascii_digit() {
            return (base.to_owned(), i64::from(b[0] - b'r') * 100 + e[1..].parse::<i64>().unwrap_or(0));
        }
    }
    (n, i64::MAX)
}

static PART_RE: Lazy<regex::Regex> = Lazy::new(|| regex::Regex::new(r"^(.*)\.part0*(\d+)\.rar$").unwrap());

/// the largest video in the set, as spans over its volumes
async fn rar_layout(store: &Store, pieces: &[Piece], vols: &[usize]) -> Result<(String, Vec<Span>, u64)> {
    let mut entries: Vec<Vec<RarEntry>> = Vec::new();
    for group in vols.chunks(8) {
        entries.extend(futures::future::try_join_all(group.iter().map(|v| rar_volume(store, &pieces[*v]))).await?);
    }
    let best = entries.iter().flatten().filter(|e| !e.dir && is_video(&e.name)).max_by_key(|e| e.size).cloned();
    let Some(best) = best else {
        let any = entries.iter().flatten().find(|e| !e.dir);
        bail!(if any.is_some_and(|e| e.locked) { "This archive has a password" } else { "No video in this archive" });
    };
    if best.locked {
        bail!("This archive has a password");
    }
    if !best.stored {
        bail!("This archive is compressed: only stored ones play");
    }
    let mut spans = Vec::new();
    for (k, list) in entries.iter().enumerate() {
        for e in list.iter().filter(|e| e.name == best.name && e.data_len > 0) {
            spans.push(Span { piece: vols[k], at: e.data_at, len: e.data_len });
        }
    }
    let total: u64 = spans.iter().map(|s| s.len).sum();
    if total != best.size {
        bail!("This archive is missing volumes");
    }
    Ok((best.name, spans, best.size))
}

// ---- zip (stored entries, one volume) and tar

async fn zip_layout(store: &Store, p: &Piece) -> Result<(String, Vec<Span>, u64)> {
    let len = p.len();
    let tail_at = len.saturating_sub(66 * 1024);
    let tail = at(store, p, tail_at, (len - tail_at) as usize).await?;
    let eocd = tail.windows(4).rposition(|w| w == b"PK\x05\x06").context("not a zip archive")?;
    let (mut cd_at, mut cd_len, mut count) = (le(&tail, eocd + 16, 4)?, le(&tail, eocd + 12, 4)?, le(&tail, eocd + 10, 2)?);
    if cd_at == 0xffff_ffff || count == 0xffff {
        // zip64: its locator sits right before
        let loc = tail.windows(4).rposition(|w| w == b"PK\x06\x07").context("a broken zip")?;
        let z64 = le(&tail, loc + 8, 8)?;
        let r = at(store, p, z64, 56).await?;
        if !r.starts_with(b"PK\x06\x06") {
            bail!("a broken zip");
        }
        (count, cd_len, cd_at) = (le(&r, 32, 8)?, le(&r, 40, 8)?, le(&r, 48, 8)?);
    }
    if cd_len > 64 << 20 || count > 100_000 {
        bail!("a broken zip");
    }
    let cd = at(store, p, cd_at, cd_len as usize).await?;
    let mut i = 0;
    let mut best: Option<(String, u16, bool, u64, u64, u64)> = None;
    while i + 46 <= cd.len() && cd[i..].starts_with(b"PK\x01\x02") {
        let flags = le(&cd, i + 8, 2)?;
        let method = le(&cd, i + 10, 2)? as u16;
        let (mut csize, mut usize_, mut local) = (le(&cd, i + 20, 4)?, le(&cd, i + 24, 4)?, le(&cd, i + 42, 4)?);
        let (nlen, elen, clen) = (le(&cd, i + 28, 2)? as usize, le(&cd, i + 30, 2)? as usize, le(&cd, i + 32, 2)? as usize);
        let name = String::from_utf8_lossy(cd.get(i + 46..i + 46 + nlen).context("a cut zip")?).into_owned();
        // zip64 sizes and offset in the extra field, in this order, only where the plain ones are full
        let mut e = i + 46 + nlen;
        let end = e + elen;
        while e + 4 <= end.min(cd.len()) {
            let (id, sz) = (le(&cd, e, 2)?, le(&cd, e + 2, 2)? as usize);
            if id == 1 {
                let mut f = e + 4;
                for v in [&mut usize_, &mut csize, &mut local] {
                    if *v == 0xffff_ffff {
                        *v = le(&cd, f, 8)?;
                        f += 8;
                    }
                }
            }
            e += 4 + sz;
        }
        if is_video(&name) && best.as_ref().is_none_or(|b| usize_ > b.3) {
            best = Some((name, method, flags & 1 != 0, usize_, csize, local));
        }
        i += 46 + nlen + elen + clen;
    }
    let (name, method, locked, size, csize, local) = best.context("No video in this archive")?;
    if locked {
        bail!("This archive has a password");
    }
    if method != 0 || csize != size {
        bail!("This archive is compressed: only stored ones play");
    }
    let h = at(store, p, local, 30).await?;
    if !h.starts_with(b"PK\x03\x04") {
        bail!("a broken zip");
    }
    let data_at = local + 30 + le(&h, 26, 2)? + le(&h, 28, 2)?;
    Ok((name, vec![Span { piece: 0, at: data_at, len: size }], size))
}

async fn tar_layout(store: &Store, p: &Piece) -> Result<(String, Vec<Span>, u64)> {
    let len = p.len();
    let mut pos = 0u64;
    let mut long: Option<String> = None;
    let mut best: Option<(String, u64, u64)> = None;
    let cstr = |b: &[u8]| String::from_utf8_lossy(b.split(|c| *c == 0).next().unwrap_or(b)).into_owned();
    for _ in 0..100_000 {
        if pos + 512 > len {
            break;
        }
        let h = at(store, p, pos, 512).await?;
        if h.iter().all(|b| *b == 0) {
            break;
        }
        // octal, or base-256 when the top bit is set (files over 8 gb)
        let size = if h[124] & 0x80 != 0 {
            h[125..136].iter().fold(0u64, |v, b| (v << 8) | u64::from(*b))
        } else {
            u64::from_str_radix(cstr(&h[124..136]).trim(), 8).unwrap_or(0)
        };
        let kind = h[156];
        let data = pos + 512;
        if kind == b'L' {
            long = Some(cstr(&at(store, p, data, size.min(4096) as usize).await?));
        } else {
            let mut name = cstr(&h[0..100]);
            if &h[257..262] == b"ustar" && h[345] != 0 {
                name = format!("{}/{name}", cstr(&h[345..500]));
            }
            let name = long.take().unwrap_or(name);
            if (kind == b'0' || kind == 0) && is_video(&name) && best.as_ref().is_none_or(|b| size > b.2) {
                best = Some((name, data, size));
            }
        }
        pos = data + size.div_ceil(512) * 512;
    }
    let (name, data, size) = best.context("No video in this archive")?;
    Ok((name, vec![Span { piece: 0, at: data, len: size }], size))
}

// ---- building the video from a stream

async fn size_of(url: &str) -> Result<u64> {
    let r = crate::http::CLIENT
        .get(url)
        .header(reqwest::header::RANGE, "bytes=0-0")
        .timeout(Duration::from_secs(20))
        .send()
        .await
        .map_err(|e| anyhow!("{}", e.without_url()))?;
    r.headers()
        .get(reqwest::header::CONTENT_RANGE)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.rsplit('/').next())
        .and_then(|v| v.parse().ok())
        .context("the archive's server doesn't send parts of files")
}

pub async fn open(p: &Packed) -> Result<Video> {
    if p.kind == "nzb" {
        return open_nzb(p).await;
    }
    let mut pieces = Vec::new();
    for (i, url) in p.urls.iter().enumerate() {
        let size = match p.sizes.get(i).copied().flatten() {
            Some(s) => s,
            None => size_of(url).await?,
        };
        pieces.push(Piece::Http { url: url.clone(), size });
    }
    let store = Arc::new(Store { pool: None, parts: Parts { map: Default::default() } });
    let (name, spans, size) = match p.kind.as_str() {
        "rar" => rar_layout(&store, &pieces, &(0..pieces.len()).collect::<Vec<_>>()).await?,
        "zip" if pieces.len() == 1 => zip_layout(&store, &pieces[0]).await?,
        "tar" if pieces.len() == 1 => tar_layout(&store, &pieces[0]).await?,
        _ => bail!("This kind of archive doesn't play here"),
    };
    Ok(Video { store, pieces, spans, name, size })
}

async fn open_nzb(p: &Packed) -> Result<Video> {
    let url = p.urls.first().context("no nzb")?;
    let r = crate::http::CLIENT.get(url).timeout(Duration::from_secs(30)).send().await.map_err(|e| anyhow!("The nzb didn't come: {}", e.without_url()))?;
    if !r.status().is_success() {
        bail!("The nzb didn't come ({})", r.status());
    }
    let body = r.bytes().await.map_err(|e| anyhow!("{}", e.without_url()))?;
    if body.len() > 32 << 20 {
        bail!("That nzb is too big");
    }
    let files: Vec<NzbFile> = parse_nzb(&String::from_utf8_lossy(&body))?.into_iter().filter(|f| !JUNK.contains(&ext(&subject_name(&f.subject)).as_str())).take(400).collect();
    let store = Arc::new(Store { pool: Some(Pool::new(&p.servers)?), parts: Parts { map: Default::default() } });
    let width = store.pool.as_ref().map_or(4, Pool::width);
    // every file's first part: its real name (obfuscated subjects), size and part length
    let ids: Vec<(usize, String)> = files.iter().enumerate().map(|(i, f)| (i, f.segs[0].clone())).collect();
    let firsts: Vec<(usize, Result<Arc<Part>>)> = futures::stream::iter(ids)
        .map(|(i, id)| {
            let store = store.clone();
            async move { (i, store.news(i, 0, &id).await) }
        })
        .buffer_unordered(width)
        .collect()
        .await;
    let mut pieces: Vec<Option<Piece>> = (0..files.len()).map(|_| None).collect();
    let mut why = None;
    for (i, got) in firsts {
        match got {
            Ok(part) => {
                let name = if part.name.is_empty() { subject_name(&files[i].subject) } else { part.name.clone() };
                let plen = if files[i].segs.len() == 1 { part.size } else { part.data.len() as u64 };
                pieces[i] = Some(Piece::News { index: i, name, segs: files[i].segs.clone(), part: plen.max(1), size: part.size });
            }
            Err(e) => why = Some(e),
        }
    }
    let pieces: Vec<Piece> = pieces.into_iter().map(|p| p.unwrap_or(Piece::Http { url: String::new(), size: 0 })).collect();
    let name_of = |p: &Piece| if let Piece::News { name, .. } = p { name.clone() } else { String::new() };
    if pieces.iter().all(|p| p.len() == 0) {
        return Err(why.unwrap_or_else(|| anyhow!("This usenet release is missing parts")));
    }
    // a plain video file in the post
    let direct = pieces.iter().enumerate().filter(|(_, p)| p.len() > 0 && is_video(&name_of(p))).max_by_key(|(_, p)| p.len()).map(|(i, _)| i);
    let video = if let Some(i) = direct {
        let size = pieces[i].len();
        Video { name: name_of(&pieces[i]), spans: vec![Span { piece: i, at: 0, len: size }], size, store, pieces }
    } else {
        // the biggest rar set
        let mut sets: HashMap<String, Vec<(i64, usize)>> = HashMap::new();
        for (i, p) in pieces.iter().enumerate() {
            let n = name_of(p);
            let first = match &store.parts.cell((i, 0)).get() {
                Some(part) => part.data.starts_with(b"Rar!\x1a\x07"),
                None => false,
            };
            let (base, order) = volume_order(&n);
            if p.len() > 0 && (order != i64::MAX || first) {
                sets.entry(base).or_default().push((order, i));
            }
        }
        let mut set = sets.into_values().max_by_key(|v| v.iter().map(|(_, i)| pieces[*i].len()).sum::<u64>()).context("No video in this usenet release")?;
        set.sort();
        let vols: Vec<usize> = set.into_iter().map(|(_, i)| i).collect();
        let (name, spans, size) = rar_layout(&store, &pieces, &vols).await?;
        Video { name, spans, size, store, pieces }
    };
    // stremio's rule: the video's first and last parts must be there (players read the end first)
    if video.size > 0 {
        video.read(video.size - 1, 1).await.map_err(|_| anyhow!("This usenet release is missing parts"))?;
    }
    Ok(video)
}

// ---- loopback http

static PORT: tokio::sync::OnceCell<u16> = tokio::sync::OnceCell::const_new();
static SERVED: Lazy<Mutex<HashMap<String, Arc<Video>>>> = Lazy::new(|| Mutex::new(HashMap::new()));

/// opens the stream's video and gives the player its loopback address
pub async fn url_for(p: &Packed) -> Result<String> {
    let video = Arc::new(open(p).await?);
    tracing::info!("usenet/archive: playing {} ({} mb, {} part(s))", video.name, video.size >> 20, video.spans.len());
    let port = listen().await?;
    let mut t = [0u8; 16];
    getrandom::fill(&mut t).map_err(|e| anyhow!("{e}"))?;
    let token: String = t.iter().map(|b| format!("{b:02x}")).collect();
    let file = urlencoding::encode(video.name.rsplit('/').next().unwrap_or("video")).into_owned();
    SERVED.lock().unwrap().insert(token.clone(), video);
    Ok(format!("http://127.0.0.1:{port}/{token}/{file}"))
}

/// playback stopped: its address stops answering, its connections close
pub fn clear() {
    SERVED.lock().unwrap().clear();
}

async fn listen() -> Result<u16> {
    PORT.get_or_try_init(|| async {
        crate::app::RUNTIME
            .spawn(async {
                let listener = TcpListener::bind(("127.0.0.1", 0)).await?;
                let port = listener.local_addr()?.port();
                tokio::spawn(async move {
                    while let Ok((sock, _)) = listener.accept().await {
                        tokio::spawn(async move {
                            if let Err(e) = serve(sock).await {
                                tracing::debug!("usenet serve: {e:#}");
                            }
                        });
                    }
                });
                Ok::<u16, anyhow::Error>(port)
            })
            .await?
    })
    .await
    .copied()
}

fn mime(name: &str) -> &'static str {
    match ext(name).as_str() {
        "mp4" | "m4v" => "video/mp4",
        "webm" => "video/webm",
        "avi" => "video/x-msvideo",
        "ts" | "m2ts" => "video/mp2t",
        _ => "video/x-matroska",
    }
}

/// GET or HEAD /<token>/<name>, with or without a range; a connection serves one request after another
async fn serve(mut sock: TcpStream) -> Result<()> {
    loop {
        let mut head = Vec::new();
        let mut buf = [0u8; 2048];
        while !head.windows(4).any(|w| w == b"\r\n\r\n") {
            let n = sock.read(&mut buf).await?;
            if n == 0 || head.len() > 16384 {
                return Ok(());
            }
            head.extend_from_slice(&buf[..n]);
        }
        let text = String::from_utf8_lossy(&head).into_owned();
        let mut lines = text.split("\r\n");
        let first: Vec<&str> = lines.next().unwrap_or("").split(' ').collect();
        let (method, path) = (first.first().copied().unwrap_or(""), first.get(1).copied().unwrap_or(""));
        let token = path.trim_start_matches('/').split('/').next().unwrap_or("");
        let video = SERVED.lock().unwrap().get(token).cloned();
        let Some(video) = video else {
            sock.write_all(b"HTTP/1.1 404 Not Found\r\ncontent-length: 0\r\nconnection: close\r\n\r\n").await?;
            return Ok(());
        };
        let range = lines.find_map(|l| l.to_ascii_lowercase().strip_prefix("range: bytes=").map(str::to_owned));
        let size = video.size;
        let (a, b, partial) = match range.as_deref().and_then(|r| r.split(',').next()).and_then(|r| r.split_once('-')) {
            Some(("", y)) => {
                let n: u64 = y.trim().parse().unwrap_or(0).min(size);
                (size - n, size.saturating_sub(1), true)
            }
            Some((x, y)) => {
                let a: u64 = x.trim().parse().unwrap_or(0);
                let b: u64 = y.trim().parse().unwrap_or(size.saturating_sub(1)).min(size.saturating_sub(1));
                (a, b, true)
            }
            None => (0, size.saturating_sub(1), false),
        };
        if a >= size || a > b {
            sock.write_all(format!("HTTP/1.1 416 Range Not Satisfiable\r\ncontent-range: bytes */{size}\r\ncontent-length: 0\r\n\r\n").as_bytes()).await?;
            continue;
        }
        let status = if partial { "206 Partial Content" } else { "200 OK" };
        let mut h = format!(
            "HTTP/1.1 {status}\r\ncontent-type: {}\r\naccept-ranges: bytes\r\ncontent-length: {}\r\n",
            mime(&video.name),
            b - a + 1
        );
        if partial {
            h += &format!("content-range: bytes {a}-{b}/{size}\r\n");
        }
        h += "\r\n";
        sock.write_all(h.as_bytes()).await?;
        if method == "HEAD" {
            continue;
        }
        let mut off = a;
        while off <= b {
            let chunk = video.read(off, ((b - off + 1).min(1 << 20)) as usize).await?;
            if chunk.is_empty() {
                bail!("nothing read at {off}");
            }
            sock.write_all(&chunk).await?;
            off += chunk.len() as u64;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    pub(super) fn yenc(name: &str, size: u64, begin: u64, data: &[u8], multi: bool) -> Vec<u8> {
        let mut out = if multi {
            format!("=ybegin part=1 line=128 size={size} name={name}\r\n=ypart begin={} end={}\r\n", begin + 1, begin + data.len() as u64).into_bytes()
        } else {
            format!("=ybegin line=128 size={size} name={name}\r\n").into_bytes()
        };
        let mut col = 0;
        for &b in data {
            let c = b.wrapping_add(42);
            if matches!(c, 0 | b'\n' | b'\r' | b'=') || (col == 0 && c == b'.') {
                out.extend_from_slice(&[b'=', c.wrapping_add(64)]);
                col += 2;
            } else {
                out.push(c);
                col += 1;
            }
            if col >= 128 {
                out.extend_from_slice(b"\r\n");
                col = 0;
            }
        }
        out.extend_from_slice(format!("\r\n=yend size={}\r\n", data.len()).as_bytes());
        out
    }

    #[test]
    fn yenc_round_trip() {
        let data: Vec<u8> = (0..5000u32).map(|i| (i * 7 + i / 3) as u8).collect();
        let p = ydecode(&yenc("a b.mkv", 9000, 4000, &data, true)).unwrap();
        assert_eq!((p.name.as_str(), p.size, p.begin), ("a b.mkv", 9000, 4000));
        assert_eq!(p.data, data);
        let p = ydecode(&yenc("x.bin", 5000, 0, &data, false)).unwrap();
        assert_eq!((p.begin, p.data.len()), (0, 5000));
    }

    #[test]
    fn servers_and_streams() {
        let s = server("nntps://me%40mail:p%3Ass@news.example.com:443/8").unwrap();
        assert_eq!((s.host.as_str(), s.port, s.tls, s.user.as_str(), s.pass.as_str(), s.conns), ("news.example.com", 443, true, "me@mail", "p:ss", 8));
        let s = server("nntp://news.example.com").unwrap();
        assert_eq!((s.port, s.tls, s.conns, s.user.as_str()), (119, false, 4, ""));
        assert!(server("https://news.example.com").is_err());
        let v = serde_json::json!({ "nzbUrl": "https://x/a.nzb", "servers": ["nntps://u:p@news.example.com:563/4"] });
        assert_eq!(from_stream(&v).unwrap().kind, "nzb");
        // no server to read it from: not playable
        assert!(from_stream(&serde_json::json!({ "nzbUrl": "https://x/a.nzb", "servers": [] })).is_none());
        let v = serde_json::json!({ "rarUrls": [{ "url": "https://x/a.part1.rar", "bytes": 10 }, { "url": "https://x/a.part2.rar" }] });
        let p = from_stream(&v).unwrap();
        assert_eq!((p.kind.as_str(), p.urls.len(), p.sizes.clone()), ("rar", 2, vec![Some(10), None]));
        assert!(from_stream(&serde_json::json!({ "7zipUrls": [{ "url": "https://x/a.7z" }] })).is_none());
    }

    #[test]
    fn nzb_files_and_names() {
        let xml = r#"<?xml version="1.0"?><nzb xmlns="http://www.newzbin.com/DTD/2003/nzb">
          <file poster="p" date="1" subject="[1/3] - &quot;Movie.2020.part01.rar&quot; yEnc (1/2)"><groups><group>a.b</group></groups>
          <segments><segment bytes="10" number="2">b@x</segment><segment bytes="10" number="1">a@x</segment></segments></file>
          <file subject="x &quot;Movie.2020.par2&quot; yEnc"><segments><segment bytes="1" number="1">c@x</segment></segments></file></nzb>"#;
        let f = parse_nzb(xml).unwrap();
        assert_eq!(f.len(), 2);
        assert_eq!(f[0].segs, vec!["a@x", "b@x"]);
        assert_eq!(subject_name(&f[0].subject), "Movie.2020.part01.rar");
        assert_eq!(volume_order("Movie.2020.part02.rar"), ("movie.2020".into(), 2));
        assert_eq!(volume_order("m.rar"), ("m".into(), -1));
        assert_eq!(volume_order("m.r07"), ("m".into(), 7));
        assert_eq!(volume_order("m.s01"), ("m".into(), 101));
    }

    fn vectors() -> Option<std::path::PathBuf> {
        std::env::var_os("NOONIX_RAR_VECTORS").map(std::path::PathBuf::from)
    }

    /// libarchive's test archives (bsdtar lists them the same): NOONIX_RAR_VECTORS=<dir of .rar>
    #[tokio::test]
    async fn real_rar_headers() {
        let Some(dir) = vectors() else { return };
        let (port, files) = serve_files(&dir).await;
        let store = Store { pool: None, parts: Parts { map: Default::default() } };
        let piece = |n: &str| Piece::Http { url: format!("http://127.0.0.1:{port}/{n}"), size: files[n] };
        let e = rar_volume(&store, &piece("test_read_format_rar5_stored.rar")).await.unwrap();
        assert_eq!(e.iter().map(|e| (e.name.as_str(), e.size, e.stored)).collect::<Vec<_>>(), vec![("helloworld.txt", 29, true)]);
        let body = at(&store, &piece("test_read_format_rar5_stored.rar"), e[0].data_at, 29).await.unwrap();
        assert_eq!(body, std::fs::read(dir.join("helloworld.txt")).unwrap());
        let e = rar_volume(&store, &piece("test_read_format_rar5_stored_manyfiles.rar")).await.unwrap();
        let names: Vec<_> = e.iter().filter(|e| !e.dir).map(|e| (e.name.as_str(), e.size)).collect();
        assert_eq!(names, vec![("make_uue.tcl", 405), ("cebula.txt", 814), ("test.bin", 1200)]);
        let e = rar_volume(&store, &piece("test_read_format_rar.rar")).await.unwrap();
        let first = e.iter().find(|e| e.name == "test.txt").unwrap();
        assert_eq!(first.size, 20);
        if first.stored {
            let body = at(&store, &piece("test_read_format_rar.rar"), first.data_at, 20).await.unwrap();
            assert_eq!(body, std::fs::read(dir.join("test.txt")).unwrap());
        }
        // a compressed set across two volumes: the size is right, and it's turned down
        let e = rar_volume(&store, &piece("test_read_format_rar_multivolume.part0001.rar")).await.unwrap();
        assert_eq!((e[0].name.as_str(), e[0].size, e[0].stored), ("ppmd_lzss_conversion_test.txt", 241647978, false));
    }

    async fn serve_files(dir: &std::path::Path) -> (u16, HashMap<String, u64>) {
        let mut files = HashMap::new();
        for e in std::fs::read_dir(dir).unwrap().flatten() {
            files.insert(e.file_name().to_string_lossy().into_owned(), e.metadata().unwrap().len());
        }
        let root = dir.to_owned();
        (http_files(move |name| std::fs::read(root.join(name)).ok()).await, files)
    }

    /// a tiny range server over whatever `get` returns for a path
    async fn http_files(get: impl Fn(&str) -> Option<Vec<u8>> + Send + Sync + 'static) -> u16 {
        let get = Arc::new(get);
        let l = TcpListener::bind(("127.0.0.1", 0)).await.unwrap();
        let port = l.local_addr().unwrap().port();
        tokio::spawn(async move {
            while let Ok((mut s, _)) = l.accept().await {
                let get = get.clone();
                tokio::spawn(async move {
                    let mut head = Vec::new();
                    let mut buf = [0u8; 4096];
                    while !head.windows(4).any(|w| w == b"\r\n\r\n") {
                        let n = s.read(&mut buf).await.unwrap_or(0);
                        if n == 0 {
                            return;
                        }
                        head.extend_from_slice(&buf[..n]);
                    }
                    let t = String::from_utf8_lossy(&head).into_owned();
                    let path = t.split(' ').nth(1).unwrap_or("/").trim_start_matches('/').to_owned();
                    let Some(data) = get(&path) else {
                        let _ = s.write_all(b"HTTP/1.1 404 x\r\ncontent-length: 0\r\nconnection: close\r\n\r\n").await;
                        return;
                    };
                    let Some(r) = t.lines().find_map(|l| l.to_ascii_lowercase().strip_prefix("range: bytes=").map(str::to_owned)) else {
                        let _ = s.write_all(format!("HTTP/1.1 200 x\r\ncontent-length: {}\r\nconnection: close\r\n\r\n", data.len()).as_bytes()).await;
                        let _ = s.write_all(&data).await;
                        return;
                    };
                    let (a, b) = r.split_once('-').unwrap();
                    let a: usize = a.parse().unwrap();
                    let b: usize = b.trim().parse::<usize>().unwrap_or(data.len() - 1).min(data.len() - 1);
                    let h = format!("HTTP/1.1 206 x\r\ncontent-length: {}\r\ncontent-range: bytes {a}-{b}/{}\r\nconnection: close\r\n\r\n", b - a + 1, data.len());
                    let _ = s.write_all(h.as_bytes()).await;
                    let _ = s.write_all(&data[a..=b]).await;
                });
            }
        });
        port
    }

    // ---- a stored rar5 set made here, split over volumes (the shape usenet releases have)

    fn v(mut x: u64) -> Vec<u8> {
        let mut o = Vec::new();
        loop {
            let b = (x & 0x7f) as u8;
            x >>= 7;
            if x == 0 {
                o.push(b);
                return o;
            }
            o.push(b | 0x80);
        }
    }

    fn rar5_block(kind: u64, flags: u64, body: &[u8], data: &[u8]) -> Vec<u8> {
        let mut h = v(kind);
        let flags = flags | if data.is_empty() { 0 } else { 2 };
        h.extend(v(flags));
        if !data.is_empty() {
            h.extend(v(data.len() as u64));
        }
        h.extend_from_slice(body);
        let mut out = vec![0, 0, 0, 0];
        out.extend(v(h.len() as u64));
        out.extend(h);
        out.extend_from_slice(data);
        out
    }

    pub(super) fn rar5_set(name: &str, video: &[u8], per: usize) -> Vec<Vec<u8>> {
        let chunks: Vec<&[u8]> = video.chunks(per).collect();
        chunks
            .iter()
            .enumerate()
            .map(|(i, c)| {
                let mut vol = RAR5.to_vec();
                vol.extend(rar5_block(1, 0, &v(1), &[]));
                let mut file = v(0);
                file.extend(v(video.len() as u64));
                file.extend(v(0));
                file.extend(v(0)); // stored
                file.extend(v(1));
                file.extend(v(name.len() as u64));
                file.extend_from_slice(name.as_bytes());
                let split = if i > 0 { 8 } else { 0 } | if i + 1 < chunks.len() { 0x10 } else { 0 };
                vol.extend(rar5_block(2, split, &file, c));
                vol.extend(rar5_block(5, 0, &v(0), &[]));
                vol
            })
            .collect()
    }

    #[tokio::test]
    async fn stored_rar_set_over_http() {
        let video: Vec<u8> = (0..300_000u32).map(|i| (i % 251) as u8).collect();
        let vols = rar5_set("Show.S01E01.mkv", &video, 70_000);
        let n = vols.len();
        let vols = Arc::new(vols);
        let port = http_files({
            let vols = vols.clone();
            move |p| p.strip_prefix("v").and_then(|i| i.parse::<usize>().ok()).and_then(|i| vols.get(i).cloned())
        })
        .await;
        let p = Packed { kind: "rar".into(), urls: (0..n).map(|i| format!("http://127.0.0.1:{port}/v{i}")).collect(), sizes: vec![None; n], servers: vec![] };
        let got = open(&p).await.unwrap();
        assert_eq!((got.name.as_str(), got.size, got.spans.len()), ("Show.S01E01.mkv", 300_000, 5));
        let mut all = Vec::new();
        while (all.len() as u64) < got.size {
            all.extend(got.read(all.len() as u64, 50_000).await.unwrap());
        }
        assert_eq!(all, video);
        // a missing volume is said, not played short
        let p = Packed { urls: p.urls[..n - 1].to_vec(), sizes: vec![None; n - 1], ..p };
        assert!(open(&p).await.err().unwrap().to_string().contains("missing volumes"));
    }

    // ---- an nzb over a fake news server

    async fn news_server(articles: Arc<HashMap<String, Vec<u8>>>, login: (&'static str, &'static str)) -> u16 {
        let l = TcpListener::bind(("127.0.0.1", 0)).await.unwrap();
        let port = l.local_addr().unwrap().port();
        tokio::spawn(async move {
            while let Ok((s, _)) = l.accept().await {
                let articles = articles.clone();
                tokio::spawn(async move {
                    let mut s = BufReader::new(s);
                    s.get_mut().write_all(b"200 hello\r\n").await.unwrap();
                    let mut authed = false;
                    loop {
                        let mut line = String::new();
                        if s.read_line(&mut line).await.unwrap_or(0) == 0 {
                            return;
                        }
                        let l = line.trim_end();
                        let out: Vec<u8> = if let Some(u) = l.strip_prefix("AUTHINFO USER ") {
                            if u == login.0 { b"381 more\r\n".to_vec() } else { b"481 no\r\n".to_vec() }
                        } else if let Some(p) = l.strip_prefix("AUTHINFO PASS ") {
                            authed = p == login.1;
                            if authed { b"281 ok\r\n".to_vec() } else { b"481 no\r\n".to_vec() }
                        } else if let Some(id) = l.strip_prefix("BODY ") {
                            match articles.get(id.trim_matches(['<', '>'])) {
                                _ if !authed => b"480 login\r\n".to_vec(),
                                Some(a) => {
                                    let mut o = b"222 0 body\r\n".to_vec();
                                    for line in a.split_inclusive(|b| *b == b'\n') {
                                        if line.starts_with(b".") {
                                            o.push(b'.');
                                        }
                                        o.extend_from_slice(line);
                                    }
                                    o.extend_from_slice(b".\r\n");
                                    o
                                }
                                None => b"430 no such article\r\n".to_vec(),
                            }
                        } else {
                            b"500 what\r\n".to_vec()
                        };
                        if s.get_mut().write_all(&out).await.is_err() {
                            return;
                        }
                    }
                });
            }
        });
        port
    }

    fn post(files: &[(String, Vec<u8>)], part: usize, articles: &mut HashMap<String, Vec<u8>>, obfuscate: bool) -> String {
        let mut xml = String::from("<?xml version=\"1.0\"?><nzb>");
        for (fi, (name, data)) in files.iter().enumerate() {
            let subject = if obfuscate { format!("[{fi}] a8f3e{fi}c0 yEnc") } else { format!("[{fi}] - &quot;{name}&quot; yEnc") };
            xml += &format!("<file subject=\"{subject}\"><segments>");
            for (si, c) in data.chunks(part).enumerate() {
                let id = format!("f{fi}s{si}@test");
                articles.insert(id.clone(), yenc(name, data.len() as u64, (si * part) as u64, c, data.len() > part));
                xml += &format!("<segment bytes=\"{}\" number=\"{}\">{id}</segment>", c.len(), si + 1);
            }
            xml += "</segments></file>";
        }
        xml + "</nzb>"
    }

    #[tokio::test]
    async fn nzb_through_a_news_server() {
        let video: Vec<u8> = (0..400_000u32).map(|i| (i * 31 % 256) as u8).collect();
        let vols = rar5_set("Film.2024.1080p.mkv", &video, 90_000);
        let mut files: Vec<(String, Vec<u8>)> = vols.into_iter().enumerate().map(|(i, v)| (format!("abc.part{:02}.rar", i + 1), v)).collect();
        files.push(("abc.par2".into(), vec![1, 2, 3]));
        let mut articles = HashMap::new();
        let nzb = post(&files, 20_000, &mut articles, true);
        let mut articles2 = articles.clone();
        // the first server lost one article: the backup has it
        articles.remove("f2s1@test");
        articles2.retain(|k, _| k == "f2s1@test");
        let a = news_server(Arc::new(articles), ("me", "pw")).await;
        let b = news_server(Arc::new(articles2), ("me", "pw")).await;
        let web = http_files(move |p| (p == "x.nzb").then(|| nzb.clone().into_bytes())).await;
        let p = Packed {
            kind: "nzb".into(),
            urls: vec![format!("http://127.0.0.1:{web}/x.nzb")],
            sizes: vec![None],
            servers: vec![format!("nntp://me:pw@127.0.0.1:{a}/3"), format!("nntp://me:pw@127.0.0.1:{b}/1")],
        };
        let got = open(&p).await.unwrap();
        assert_eq!((got.name.as_str(), got.size), ("Film.2024.1080p.mkv", 400_000));
        let mut all = Vec::new();
        while (all.len() as u64) < got.size {
            all.extend(got.read(all.len() as u64, 64_000).await.unwrap());
        }
        assert_eq!(all, video);

        // through the loopback server, a range in the middle
        let url = {
            let v = Arc::new(got);
            let port = listen().await.unwrap();
            SERVED.lock().unwrap().insert("t1".into(), v);
            format!("http://127.0.0.1:{port}/t1/x.mkv")
        };
        let r = reqwest::Client::new().get(&url).header("range", "bytes=123456-223455").send().await.unwrap();
        assert_eq!(r.status().as_u16(), 206);
        assert_eq!(r.bytes().await.unwrap().to_vec(), video[123_456..223_456].to_vec());
        clear();

        // a wrong password: said
        let p = Packed { servers: vec![format!("nntp://me:nope@127.0.0.1:{a}/2")], ..p };
        assert!(open(&p).await.err().unwrap().to_string().contains("login"));
    }

    #[tokio::test]
    async fn plain_video_in_an_nzb_and_tar_zip() {
        let video: Vec<u8> = (0..150_000u32).map(|i| (i % 199) as u8).collect();
        let mut articles = HashMap::new();
        let nzb = post(&[("Clip.mp4".into(), video.clone()), ("Clip.nfo".into(), b"hi".to_vec())], 32_768, &mut articles, false);
        let a = news_server(Arc::new(articles), ("u", "p")).await;
        let web = http_files(move |p| (p == "n.nzb").then(|| nzb.clone().into_bytes())).await;
        let got = open(&Packed { kind: "nzb".into(), urls: vec![format!("http://127.0.0.1:{web}/n.nzb")], sizes: vec![None], servers: vec![format!("nntp://u:p@127.0.0.1:{a}/2")] }).await.unwrap();
        assert_eq!((got.name.as_str(), got.size), ("Clip.mp4", 150_000));
        assert_eq!(got.read(100_000, 40_000).await.unwrap(), video[100_000..140_000].to_vec());

        // tar: a header, the file, padding
        let mut tar = vec![0u8; 512];
        tar[..8].copy_from_slice(b"a/v.mkv\0");
        tar[124..136].copy_from_slice(format!("{:011o}\0", video.len()).as_bytes());
        tar[156] = b'0';
        tar.extend_from_slice(&video);
        tar.resize(tar.len().div_ceil(512) * 512 + 1024, 0);
        // zip: one stored entry, then the central directory
        let mut zip = Vec::new();
        let name = b"m/v.mkv";
        zip.extend_from_slice(b"PK\x03\x04\x14\0\0\0\0\0\0\0\0\0\0\0\0\0");
        zip.extend_from_slice(&(video.len() as u32).to_le_bytes());
        zip.extend_from_slice(&(video.len() as u32).to_le_bytes());
        zip.extend_from_slice(&(name.len() as u16).to_le_bytes());
        zip.extend_from_slice(&0u16.to_le_bytes());
        zip.extend_from_slice(name);
        zip.extend_from_slice(&video);
        let cd_at = zip.len();
        zip.extend_from_slice(b"PK\x01\x02\x14\0\x14\0\0\0\0\0\0\0\0\0\0\0\0\0");
        zip.extend_from_slice(&(video.len() as u32).to_le_bytes());
        zip.extend_from_slice(&(video.len() as u32).to_le_bytes());
        zip.extend_from_slice(&(name.len() as u16).to_le_bytes());
        zip.extend_from_slice(&[0u8; 12]);
        zip.extend_from_slice(&0u32.to_le_bytes());
        zip.extend_from_slice(name);
        let cd_len = zip.len() - cd_at;
        zip.extend_from_slice(b"PK\x05\x06\0\0\0\0\x01\0\x01\0");
        zip.extend_from_slice(&(cd_len as u32).to_le_bytes());
        zip.extend_from_slice(&(cd_at as u32).to_le_bytes());
        zip.extend_from_slice(&0u16.to_le_bytes());
        let (tar, zip) = (Arc::new(tar), Arc::new(zip));
        let web = http_files(move |p| match p {
            "a.tar" => Some(tar.to_vec()),
            "a.zip" => Some(zip.to_vec()),
            _ => None,
        })
        .await;
        for (kind, f, name) in [("tar", "a.tar", "a/v.mkv"), ("zip", "a.zip", "m/v.mkv")] {
            let got = open(&Packed { kind: kind.into(), urls: vec![format!("http://127.0.0.1:{web}/{f}")], sizes: vec![None], servers: vec![] }).await.unwrap();
            assert_eq!((got.name.as_str(), got.size), (name, 150_000), "{kind}");
            assert_eq!(got.read(149_990, 100).await.unwrap(), video[149_990..].to_vec(), "{kind}");
        }
    }
}
