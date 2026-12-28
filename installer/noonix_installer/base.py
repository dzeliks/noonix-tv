"""errors, storage, http and the little things every part uses"""
import json, os, platform, shutil, socket, ssl, subprocess, sys, urllib.error, urllib.request

AGENT = "noonix-tv-installer"


class Fail(Exception):
    """key names a text in strings.py, the rest fills its gaps"""
    def __init__(self, key, **kw):
        super().__init__(key, kw)
        self.key, self.kw = key, kw


def is_ios():
    return os.environ.get("TERM_PROGRAM") == "a-Shell" or sys.platform == "ios" or sys.platform == "darwin" and platform.machine().startswith(("iPhone", "iPad", "iPod"))


def is_android():
    return hasattr(sys, "getandroidapilevel") or "ANDROID_ROOT" in os.environ and "ANDROID_DATA" in os.environ


def is_phone():
    return is_ios() or is_android()


def open_url(url, inside=False):
    """opens a page; inside: in a-shell's own browser (safari would put a-shell to sleep). false when nothing took it"""
    try:
        if is_ios():  # a-shell runs its own commands through subprocess
            return subprocess.run(["internalbrowser" if inside else "openurl", url], capture_output=True, timeout=10).returncode == 0
        if is_android():
            return subprocess.run([shutil.which("termux-open-url") or "termux-open-url", url], stdin=subprocess.DEVNULL, capture_output=True, timeout=10).returncode == 0
        import webbrowser
        return webbrowser.open(url)
    except (OSError, subprocess.SubprocessError):
        return False


_home = None


def home():
    """where keys and settings live. a-shell can only write below ~/Documents"""
    global _home
    if _home:
        return _home
    h = os.path.expanduser("~")
    if os.environ.get("NOONIX_INSTALLER_HOME"):
        tries = [os.environ["NOONIX_INSTALLER_HOME"]]
    elif is_ios():
        tries = [os.path.join(h, "Documents", "noonix-tv-installer")]
    elif os.name == "nt":
        tries = [os.path.join(os.environ.get("APPDATA", h), "Noonix TV Installer")]
    elif sys.platform == "darwin":
        tries = [os.path.join(h, "Library", "Application Support", "Noonix TV Installer")]
    else:
        tries = [os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.join(h, ".local", "share"), "noonix-tv-installer")]
    for d in tries + [os.path.join(h, "Documents", "noonix-tv-installer"), os.path.abspath("noonix-tv-installer")]:
        try:
            os.makedirs(d, mode=0o700, exist_ok=True)
            probe = os.path.join(d, ".probe")
            open(probe, "w").close()
            os.remove(probe)
            _home = d
            return d
        except OSError:
            continue
    raise Fail("no_storage")


def save(name, data):
    path = os.path.join(home(), name)
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    raw = data if isinstance(data, bytes) else data.encode()
    fd = os.open(path + ".new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC | getattr(os, "O_BINARY", 0), 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(raw)
    os.replace(path + ".new", path)
    return path


def load(name, binary=False):
    try:
        with open(os.path.join(home(), name), "rb") as f:
            return f.read() if binary else f.read().decode()
    except OSError:
        return None


def load_json(name, default=None):
    try:
        return json.loads(load(name) or "")
    except ValueError:
        return {} if default is None else default


def save_json(name, value):
    save(name, json.dumps(value, indent=1, ensure_ascii=False))


_ctx = None


def tls():
    global _ctx
    if _ctx is None:
        _ctx = ssl.create_default_context()
        # bundled pythons look for certificates in a folder of the build machine
        if not _ctx.cert_store_stats().get("x509_ca"):
            pre = os.environ.get("PREFIX", "")
            tries = [pre + "/etc/tls/cert.pem", "/etc/ssl/cert.pem", "/etc/ssl/certs/ca-certificates.crt", "/etc/pki/tls/certs/ca-bundle.crt", "/etc/ssl/ca-bundle.pem"]
            try:
                import certifi
                tries.append(certifi.where())
            except ImportError:
                pass
            for p in tries:
                if os.path.isfile(p):
                    try:
                        _ctx.load_verify_locations(p)
                        break
                    except (ssl.SSLError, OSError):
                        pass
    return _ctx


# the tv is on the same network, a proxy would only get in the way
_local = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def http(url, data=None, headers=None, timeout=20, progress=None, local=False, limit=64 << 20):
    req = urllib.request.Request(url, data=data, headers=dict({"User-Agent": AGENT}, **(headers or {})))
    try:
        r = _local.open(req, timeout=timeout) if local else urllib.request.urlopen(req, timeout=timeout, context=tls())
        with r:
            total, out = int(r.headers.get("Content-Length") or 0), bytearray()
            while True:
                b = r.read(65536)
                if not b:
                    break
                out += b
                if len(out) > limit:
                    raise OSError("too big")
                if progress and total:
                    progress(len(out) / total)
            if total and len(out) < total:
                raise OSError("cut short")
            return bytes(out)
    except urllib.error.HTTPError:
        raise
    except (OSError, ValueError) as e:
        if local:
            raise
        raise Fail("no_internet", why=str(getattr(e, "reason", e))[:160])


def multipart(fields, files):
    """fields {name: value}, files {name: (filename, bytes)}"""
    b = "----noonix" + os.urandom(12).hex()
    out = []
    for k, v in fields.items():
        out.append(('--%s\r\nContent-Disposition: form-data; name="%s"\r\n\r\n%s\r\n' % (b, k, v)).encode())
    for k, (fn, v) in files.items():
        out.append(('--%s\r\nContent-Disposition: form-data; name="%s"; filename="%s"\r\nContent-Type: application/octet-stream\r\n\r\n' % (b, k, fn)).encode() + v + b"\r\n")
    out.append(("--%s--\r\n" % b).encode())
    return b"".join(out), {"Content-Type": "multipart/form-data; boundary=" + b}


def my_ip(tv="192.168.1.1"):
    """the address of this device the tv sees; sends nothing"""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect((tv, 9))
        ip = s.getsockname()[0]
        return "" if ip.startswith("127.") or ip == "0.0.0.0" else ip
    except OSError:
        return ""
    finally:
        s.close()


def port_open(ip, port, timeout=0.6):
    try:
        socket.create_connection((ip, port), timeout).close()
        return True
    except OSError:
        return False


def version(s):
    out = []
    for x in str(s or "").strip().lstrip("v").split(".")[:3]:
        n = "".join(c for c in x if c.isdigit())
        if not n:
            break
        out.append(int(n))
    return tuple(out + [0] * (3 - len(out))) if out else None
