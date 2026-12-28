"""catches samsung's answer after the sign-in. samsung only sends it to localhost:4794"""
import html, http.server, secrets, threading, urllib.parse
from . import samsung
from .base import Fail
from .strings import t


class Callback:
    def __init__(self):
        self.token, self.state, self.got = None, secrets.token_hex(8), threading.Event()
        me = self

        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass

            def take(self, raw):
                q = urllib.parse.parse_qs(raw)
                ok = False
                if q.get("state", [me.state])[0] == me.state:
                    try:
                        me.token = samsung.read_token("?" + raw)
                        ok = True
                    except Fail:
                        pass
                page = ("<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'><title>Noonix TV</title>"
                        "<body style='margin:0;display:grid;place-items:center;height:100vh;background:linear-gradient(150deg,#d9488f,#3d0f2e);color:#fff;font:600 22px system-ui;text-align:center;padding:24px;box-sizing:border-box'>"
                        "<p>%s</p>" % html.escape(t("signin_ok") if ok else t("signin_paste"))).encode()
                self.send_response(200 if ok else 400)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(page)))
                self.end_headers()
                self.wfile.write(page)
                if ok:
                    me.got.set()

            def do_GET(self): self.take(urllib.parse.urlsplit(self.path).query)

            def do_POST(self):
                n = min(int(self.headers.get("Content-Length") or 0), 1 << 17)
                self.take(self.rfile.read(n).decode("utf-8", "replace"))
        try:
            self.srv = http.server.ThreadingHTTPServer(("127.0.0.1", samsung.CALLBACK), H)
        except OSError:
            self.srv = None
            return
        self.srv.daemon_threads = True
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()

    @property
    def url(self):
        return samsung.SIGN_IN % self.state if self.srv else samsung.SIGN_IN_PASTE

    def close(self):
        if self.srv:
            self.srv.shutdown()
            self.srv.server_close()
            self.srv = None
