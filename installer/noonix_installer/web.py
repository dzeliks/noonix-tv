"""the window: a page served to this computer only, opened in an app window or the browser"""
import http.server, ipaddress, json, mimetypes, os, pkgutil, secrets, shutil, subprocess, sys, threading, time, traceback, webbrowser
from . import VERSION, discover, engine, samsung, strings
from .base import Fail, home, my_ip
from .signin import Callback


class App:
    def __init__(self):
        self.key, self.lock, self.seen, self.grace = secrets.token_urlsafe(18), threading.Lock(), time.time(), 90
        self.tvs, self.scanning, self.job, self.callback, self.done = [], False, None, None, threading.Event()

    # what the page asks for
    def state(self, _):
        cb = self.callback
        if cb and cb.got.is_set():
            token, self.callback = cb.token, None
            threading.Thread(target=cb.close, daemon=True).start()
            self._again(token=token)
        return {"lang": strings.lang(), "tvs": self.tvs, "scanning": self.scanning, "job": self.job and {k: v for k, v in self.job.items() if k != "args"}}

    def texts(self, _):
        i = strings.lang() == "sr"
        return {"t": {k: v[i] for k, v in strings.T.items()}, "guide": {b: strings.guide(b, my_ip()) for b in strings.GUIDE}, "ip": my_ip(), "version": VERSION, "lang": strings.lang()}

    def lang(self, a):
        strings.set_lang(a.get("lang"))
        return self.texts(a)

    def scan(self, _):
        if not self.scanning:
            self.scanning, self.tvs = True, []

            def work():
                try:
                    discover.scan(self.tvs.append)
                finally:
                    self.scanning = False
            threading.Thread(target=work, daemon=True).start()
        return {}

    def look(self, a):
        try:
            ip = str(ipaddress.IPv4Address(str(a.get("ip", "")).strip()))
        except ValueError:
            raise Fail("bad_ip")
        if ip in discover.mine():
            raise Fail("own_ip")
        tv = discover.look(ip)
        if not tv and a.get("brand") in ("samsung", "lg"):
            tv = {"brand": a["brand"], "ip": ip, "name": "Samsung TV" if a["brand"] == "samsung" else "LG TV", "model": "", "dev": False, "dev_ip": ""}
        if not tv:
            raise Fail("tv_silent")
        with self.lock:
            self.tvs = [x for x in self.tvs if x["ip"] != ip] + [tv]
        return {"tv": tv}

    def start(self, a):
        """what: install, remove or renew"""
        with self.lock:
            if self.job and self.job["state"] == "running":
                return {}
            ip = str(ipaddress.IPv4Address(a["ip"]))
            brand = "lg" if a.get("brand") == "lg" else "samsung"
            what = a.get("what") if a.get("what") in ("remove", "renew") else "install"
            args = {"passphrase": str(a.get("passphrase") or "")}
            if what == "install":
                args.update(token=a.get("token"), replace=bool(a.get("replace")))
            self.job = {"id": secrets.token_hex(4), "what": what, "ip": ip, "brand": brand, "state": "running", "step": "connect", "progress": None, "args": args}
            threading.Thread(target=self._work, args=(self.job,), daemon=True).start()
        return {}

    def _work(self, j):
        def ui(kind, value):
            if kind == "step":
                j.update(step=value, progress=None)
            else:
                j["progress"] = value
        try:
            if j["what"] == "install":
                r = engine.install(j["ip"], j["brand"], ui, **j["args"])
            elif j["what"] == "remove":
                r = engine.remove(j["ip"], j["brand"], j["args"]["passphrase"])
            else:
                r = {"hours": engine.renew(j["ip"], j["args"]["passphrase"])}
            j.update(state="done", result=r or {})
        except Exception as e:
            if not isinstance(e, Fail):
                e = Fail("crash", why=traceback.format_exc().strip().split("\n")[-1][:300])
            title, todo, why = strings.error(e)
            j.update(state="error", error={"key": e.key, "title": title, "todo": todo, "why": why})

    def _again(self, **args):
        j = self.job
        if j and j["state"] == "error":
            self.start(dict(j["args"], ip=j["ip"], brand=j["brand"], what=j["what"], **args))

    def signin(self, a):
        """opens samsung's page in the normal browser, where people have their passwords"""
        if a.get("paste"):
            webbrowser.open(samsung.SIGN_IN_PASTE)
        else:
            self.stop_signin({})
            self.callback = Callback()
            webbrowser.open(self.callback.url)
        return {}

    def stop_signin(self, _):
        cb, self.callback = self.callback, None
        if cb:
            threading.Thread(target=cb.close, daemon=True).start()
        return {}

    def token(self, a):
        token = samsung.read_token(a.get("text", ""))
        self.stop_signin({})
        self._again(token=token)
        return {}

    def clear(self, _):
        if self.job and self.job["state"] != "running":
            self.job = None
        return self.stop_signin({})

    def open(self, a):
        if a.get("url") in ("https://webostv.developer.lge.com", "https://github.com/dzeliks/noonix-tv/issues"):
            webbrowser.open(a["url"])
        return {}

    def bye(self, _):  # also sent by a reload, so wait a moment for the page to come back
        self.grace = 4
        return {}

    CALLS = ("state", "texts", "lang", "scan", "look", "start", "signin", "token", "clear", "open", "bye")

    def alive(self):
        return time.time() - self.seen < self.grace or self.job and self.job["state"] == "running"


def handler(app, port):
    class H(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, *a): pass

        def reply(self, code, body, kind="application/json"):
            body = body if isinstance(body, bytes) else json.dumps(body).encode()
            self.send_response(code)
            for k, v in (("Content-Type", kind), ("Content-Length", str(len(body))), ("Cache-Control", "no-store"), ("X-Frame-Options", "DENY"), ("Referrer-Policy", "no-referrer"),
                         ("Content-Security-Policy", "default-src 'none'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; script-src 'self'; font-src 'self'; connect-src 'self'; base-uri 'none'")):
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(body)

        def ok_host(self):  # keeps other web pages out, also ones that point their own name at us
            return self.headers.get("Host") in ("127.0.0.1:%d" % port[0], "localhost:%d" % port[0])

        def do_GET(self):
            path = self.path.split("?")[0].lstrip("/") or "index.html"
            if not self.ok_host() or ".." in path or not path.replace("-", "").replace(".", "").replace("/", "").replace("_", "").isalnum():
                return self.reply(403, {})
            try:
                data = pkgutil.get_data(__package__, "page/" + path)
            except OSError:
                return self.reply(404, {})
            kind = {"js": "text/javascript", "woff2": "font/woff2"}.get(path.rsplit(".", 1)[-1]) or mimetypes.guess_type(path)[0] or "application/octet-stream"
            self.reply(200, data, kind + ("; charset=utf-8" if kind.startswith("text/") else ""))

        def do_POST(self):
            n = int(self.headers.get("Content-Length") or 0)
            body = self.rfile.read(min(n, 1 << 18))
            name = self.path.rsplit("/", 1)[-1]
            key = self.headers.get("X-Key") or (body.decode("utf-8", "replace") if name == "bye" else "")
            if not self.ok_host() or not secrets.compare_digest(key.encode(), app.key.encode()) or name not in app.CALLS:
                return self.reply(403, {})
            if name != "bye":
                app.seen, app.grace = time.time(), 90
            try:
                self.reply(200, getattr(app, name)(json.loads(body or b"{}") if name != "bye" else {}))
            except Fail as e:
                title, todo, why = strings.error(e)
                self.reply(200, {"error": {"key": e.key, "title": title, "todo": todo, "why": why}})
            except (ValueError, KeyError, TypeError):
                self.reply(400, {})
    return H


def app_browser():
    """a browser that can show a page as a plain window"""
    if os.name == "nt":
        roots = [os.environ.get(x, "") for x in ("ProgramFiles(x86)", "ProgramFiles", "LOCALAPPDATA")]
        tries = [os.path.join(r, p) for p in (r"Microsoft\Edge\Application\msedge.exe", r"Google\Chrome\Application\chrome.exe", r"BraveSoftware\Brave-Browser\Application\brave.exe") for r in roots if r]
    elif sys.platform == "darwin":
        tries = ["/Applications/%s.app/Contents/MacOS/%s" % (x, x) for x in ("Google Chrome", "Microsoft Edge", "Brave Browser", "Chromium")]
    else:
        tries = [shutil.which(x) or "" for x in ("google-chrome-stable", "google-chrome", "chromium", "chromium-browser", "microsoft-edge-stable", "brave", "brave-browser", "vivaldi-stable", "thorium-browser")]
    return next((x for x in tries if x and os.path.isfile(x)), None)


def show(url):
    exe = app_browser()
    if exe:
        try:
            subprocess.Popen([exe, "--app=" + url, "--user-data-dir=" + os.path.join(home(), "window"), "--window-size=1040,700", "--no-first-run", "--no-default-browser-check",
                              "--disable-extensions", "--disable-sync", "--disable-background-mode", "--class=noonix-tv-installer"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return
        except OSError:
            pass
    webbrowser.open(url)


def main(show=True):
    app, port = App(), [0]
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler(app, port))
    srv.daemon_threads = True
    port[0] = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    url = "http://127.0.0.1:%d/#%s" % (port[0], app.key)
    if sys.stdout:
        print(url, flush=True)
    if show:
        globals()["show"](url)
    try:
        while app.alive():
            time.sleep(0.5)
    except KeyboardInterrupt:
        pass
    app.stop_signin({})
    return 0
