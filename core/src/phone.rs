// type it on your phone: while a key or password card is open on a tv (remote in hand), a page on
// the home network with one field; what's sent there lands in the card. one at a time, a one-time
// code in the address, only while the card is open (10 minutes at most), one answer, a few wrong
// addresses close it, home-network phones only. plain http (the page says so). the value is never
// logged; it goes to the app as the "phone.typed" event and nowhere else
use crate::{app, tvserver};
use anyhow::{anyhow, bail, Result};
use once_cell::sync::Lazy;
use serde_json::{json, Value};
use std::sync::Mutex;
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};
use tokio::task::AbortHandle;

/// open this long at most
const LIFE: Duration = Duration::from_secs(10 * 60);
/// a request has this long to arrive
const READ: Duration = Duration::from_secs(5);
/// wrong addresses before it closes (a code is 6 of 31 letters: guessing isn't a way in)
const TRIES: u32 = 5;
const MAX_REQUEST: usize = 16 * 1024;
/// no 0/o, 1/l/i: easy to read off a tv and type
const LETTERS: &[u8] = b"abcdefghjkmnpqrstuvwxyz23456789";

static OPEN: Lazy<Mutex<Option<AbortHandle>>> = Lazy::new(|| Mutex::new(None));

/// what the page says, in the app's language (the core has no strings of its own)
#[derive(Clone)]
struct Words {
    title: String,
    secret: bool,
    send: String,
    note: String,
    sent: String,
}

/// open the page for one card: its address, the address as a qr code, and the short form to type
pub async fn start(args: &Value) -> Result<Value> {
    stop();
    let s = |k: &str, d: &str| -> String {
        let v = args.get(k).and_then(Value::as_str).unwrap_or(d);
        v.chars().take(200).collect()
    };
    let words = Words {
        title: s("title", "Noonix TV"),
        secret: args.get("secret").and_then(Value::as_bool).unwrap_or(false),
        send: s("send", "Send to the TV"),
        note: s(
            "note",
            "Sent over your home network, not encrypted. This page works once.",
        ),
        sent: s("sent", "Sent. Look at the TV."),
    };
    let ip = tvserver::address()
        .filter(|ip| tvserver::local(*ip))
        .ok_or_else(|| anyhow!("not on a home network"))?;
    let listener = TcpListener::bind((ip, 0)).await?;
    let port = listener.local_addr()?.port();
    let code = code()?;
    let host = match ip {
        std::net::IpAddr::V6(v) => format!("[{v}]:{port}"),
        std::net::IpAddr::V4(v) => format!("{v}:{port}"),
    };
    let address = format!("{host}/{code}");
    let url = format!("http://{address}");
    // the lowest correction: fewer, bigger squares, read from across the room (a screen doesn't get dirty)
    let qr = qrcode::QrCode::with_error_correction_level(url.as_bytes(), qrcode::EcLevel::L)
        .map_err(|e| anyhow!("qr code: {e:?}"))?;
    let svg = qr
        .render::<qrcode::render::svg::Color>()
        .min_dimensions(256, 256)
        .quiet_zone(true)
        .build();
    let task = app::RUNTIME.spawn(async move {
        let why = tokio::time::timeout(LIFE, serve(listener, &code, &words))
            .await
            .unwrap_or("timeout");
        tracing::info!("phone page closed: {why}");
        app::emit("phone.closed", json!({ "why": why }));
    });
    *OPEN.lock().map_err(|_| anyhow!("phone page lock"))? = Some(task.abort_handle());
    tracing::info!("phone page open on {host}");
    Ok(json!({ "url": url, "address": address, "svg": svg }))
}

/// the card closed: the page goes with it
pub fn stop() {
    if let Some(h) = OPEN.lock().ok().and_then(|mut o| o.take()) {
        h.abort();
    }
}

fn code() -> Result<String> {
    let mut b = [0u8; 6];
    getrandom::fill(&mut b).map_err(|e| anyhow!("{e}"))?;
    // 256 % 31 leaves a slight lean to the first letters: fine for a code that lives minutes
    Ok(b.iter()
        .map(|x| LETTERS[*x as usize % LETTERS.len()] as char)
        .collect())
}

/// requests one by one (a phone sends a few); returns why it closed
async fn serve(listener: TcpListener, code: &str, words: &Words) -> &'static str {
    let mut wrong = 0;
    loop {
        let Ok((mut sock, from)) = listener.accept().await else {
            return "error";
        };
        // phones at home only
        if !tvserver::local(from.ip()) {
            continue;
        }
        let req = match tokio::time::timeout(READ, read(&mut sock)).await {
            Ok(Ok(r)) => r,
            _ => continue,
        };
        match answer(&req, code, words) {
            Outcome::Reply(status, body) => {
                let _ = reply(&mut sock, status, &body).await;
            }
            Outcome::Wrong => {
                let _ = reply(&mut sock, "404 Not Found", "").await;
                wrong += 1;
                if wrong >= TRIES {
                    return "wrong addresses";
                }
            }
            Outcome::Typed(v, body) => {
                let _ = reply(&mut sock, "200 OK", &body).await;
                app::emit("phone.typed", json!({ "text": v }));
                return "answered";
            }
        }
    }
}

#[derive(Debug, PartialEq)]
enum Outcome {
    Reply(&'static str, String),
    Wrong,
    Typed(String, String),
}

struct Request {
    method: String,
    path: String,
    body: String,
}

async fn read(sock: &mut TcpStream) -> Result<Request> {
    let mut buf = Vec::new();
    let mut chunk = [0u8; 4096];
    let head_end = loop {
        let n = sock.read(&mut chunk).await?;
        if n == 0 {
            bail!("closed");
        }
        buf.extend_from_slice(&chunk[..n]);
        if let Some(i) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
            break i + 4;
        }
        if buf.len() > MAX_REQUEST {
            bail!("too big");
        }
    };
    let head = String::from_utf8_lossy(&buf[..head_end]).into_owned();
    let mut first = head.lines().next().unwrap_or("").split(' ');
    let method = first.next().unwrap_or("").to_owned();
    let path = first.next().unwrap_or("").to_owned();
    let len: usize = head
        .lines()
        .skip(1)
        .filter_map(|l| l.split_once(':'))
        .find(|(k, _)| k.trim().eq_ignore_ascii_case("content-length"))
        .and_then(|(_, v)| v.trim().parse().ok())
        .unwrap_or(0);
    if len > MAX_REQUEST {
        bail!("too big");
    }
    while buf.len() < head_end + len {
        let n = sock.read(&mut chunk).await?;
        if n == 0 {
            break;
        }
        buf.extend_from_slice(&chunk[..n]);
    }
    let end = buf.len().min(head_end + len);
    let body = String::from_utf8_lossy(&buf[head_end..end]).into_owned();
    Ok(Request { method, path, body })
}

fn answer(req: &Request, code: &str, w: &Words) -> Outcome {
    let path = req.path.split('?').next().unwrap_or("");
    // what a phone's browser asks for by itself isn't a guess
    if path.starts_with("/favicon") || path.starts_with("/apple-touch-icon") {
        return Outcome::Reply("404 Not Found", String::new());
    }
    if path.strip_prefix('/') != Some(code) {
        return Outcome::Wrong;
    }
    match req.method.as_str() {
        "GET" | "HEAD" => Outcome::Reply("200 OK", page(code, w, false)),
        "POST" => {
            let v = form_value(&req.body, "v").unwrap_or_default();
            let v = v.trim();
            if v.is_empty() {
                return Outcome::Reply("200 OK", page(code, w, false));
            }
            Outcome::Typed(v.chars().take(4096).collect(), page(code, w, true))
        }
        _ => Outcome::Reply("405 Method Not Allowed", String::new()),
    }
}

/// application/x-www-form-urlencoded
fn form_value(body: &str, name: &str) -> Option<String> {
    body.split('&').find_map(|kv| {
        let (k, v) = kv.split_once('=')?;
        (k == name).then(|| {
            urlencoding::decode(&v.replace('+', " "))
                .map(|s| s.into_owned())
                .unwrap_or_default()
        })
    })
}

fn esc(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

fn page(code: &str, w: &Words, sent: bool) -> String {
    let body = if sent {
        format!("<h1>{}</h1>", esc(&w.sent))
    } else {
        format!(
            "<h1>{}</h1><form method=\"post\" action=\"/{code}\"><input name=\"v\" type=\"{}\" autocomplete=\"off\" autocapitalize=\"off\" \
             autocorrect=\"off\" spellcheck=\"false\" autofocus><button>{}</button></form><p>{}</p>",
            esc(&w.title),
            if w.secret { "password" } else { "text" },
            esc(&w.send),
            esc(&w.note)
        )
    };
    format!(
        "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\
         <meta name=\"referrer\" content=\"no-referrer\"><title>Noonix TV</title><style>\
         body{{font:18px system-ui,sans-serif;background:#160513;color:#fff;margin:0;padding:28px 22px}}\
         h1{{font-size:22px;font-weight:600;margin:0 0 18px}}\
         input{{width:100%;box-sizing:border-box;font-size:20px;padding:14px 18px;border-radius:16px;border:1px solid #5b3350;background:#2a1024;color:#fff}}\
         button{{margin-top:14px;width:100%;font-size:19px;font-weight:600;padding:15px;border:0;border-radius:16px;background:#f3b5cf;color:#1c1c1e}}\
         p{{color:#bfa6b6;font-size:14px;line-height:1.4}}</style></head><body>{body}</body></html>"
    )
}

async fn reply(sock: &mut TcpStream, status: &str, body: &str) -> Result<()> {
    let h = format!(
        "HTTP/1.1 {status}\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nCache-Control: no-store\r\n\
         Referrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\n\
         Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'\r\n\
         Connection: close\r\n\r\n",
        body.len()
    );
    sock.write_all(h.as_bytes()).await?;
    sock.write_all(body.as_bytes()).await?;
    let _ = sock.shutdown().await;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn words() -> Words {
        Words {
            title: "Real-Debrid <key>".into(),
            secret: true,
            send: "Send".into(),
            note: "n".into(),
            sent: "Sent".into(),
        }
    }
    fn req(method: &str, path: &str, body: &str) -> Request {
        Request {
            method: method.into(),
            path: path.into(),
            body: body.into(),
        }
    }

    #[test]
    fn only_the_code_opens_it() {
        let w = words();
        assert_eq!(
            answer(&req("GET", "/abc234", ""), "abc234", &w),
            Outcome::Reply("200 OK", page("abc234", &w, false))
        );
        assert_eq!(answer(&req("GET", "/", ""), "abc234", &w), Outcome::Wrong);
        assert_eq!(
            answer(&req("GET", "/abc235", ""), "abc234", &w),
            Outcome::Wrong
        );
        assert_eq!(
            answer(&req("POST", "/x", "v=1"), "abc234", &w),
            Outcome::Wrong
        );
        // a phone's own icon requests don't count as guesses
        assert!(matches!(
            answer(&req("GET", "/favicon.ico", ""), "abc234", &w),
            Outcome::Reply("404 Not Found", _)
        ));
    }

    #[test]
    fn a_post_is_the_answer() {
        let w = words();
        match answer(&req("POST", "/abc234", "v=ab%2Bc+d%26e"), "abc234", &w) {
            Outcome::Typed(v, _) => assert_eq!(v, "ab+c d&e"),
            o => panic!("{o:?}"),
        }
        // empty: the page again
        assert!(matches!(
            answer(&req("POST", "/abc234", "v=+"), "abc234", &w),
            Outcome::Reply("200 OK", _)
        ));
    }

    #[test]
    fn the_page_escapes_and_hides_passwords() {
        let p = page("abc234", &words(), false);
        assert!(p.contains("Real-Debrid &lt;key&gt;"));
        assert!(p.contains("type=\"password\""));
        assert!(p.contains("action=\"/abc234\""));
    }

    #[test]
    fn codes_are_readable() {
        let c = code().unwrap();
        assert_eq!(c.len(), 6);
        assert!(c.bytes().all(|b| LETTERS.contains(&b)));
    }
}
