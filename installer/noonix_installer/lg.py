"""lg tvs (webos): developer mode key, upload, install, session timer"""
import hashlib, json, re, shlex, urllib.parse
from . import crypto as c
from .base import Fail, http, load, load_json, my_ip, port_open, save, save_json
from .ssh import Ssh

APP = "io.github.dzeliks.noonixtv"
KEY_PORT, SSH_PORT = 9991, 9922
TEMP = "/media/developer/temp"
SESSION = "https://developer.lge.com/secure/%sDevModeSession.dev?sessionToken=%s"


def ready(ip):
    """(developer mode on, key server on)"""
    return port_open(ip, SSH_PORT, 2), port_open(ip, KEY_PORT, 2)


def fetch_key(ip):
    try:
        text = http("http://%s:%d/webos_rsa" % (ip, KEY_PORT), timeout=10, local=True, limit=65536).decode("ascii", "replace")
    except OSError:
        raise Fail("lg_keyserver", ip=ip)
    if "PRIVATE KEY" not in text:
        raise Fail("lg_keyserver", ip=ip)
    return text


def known(ip): return load_json("lg.json").get(ip) or {}


def remember(ip, **kw):
    d = load_json("lg.json")
    d.setdefault(ip, {}).update(kw)
    save_json("lg.json", d)


def unlock(ip, passphrase):
    """fetches the tv's key, opens it with the six characters shown on the tv and keeps it"""
    text = fetch_key(ip)
    for p in dict.fromkeys((passphrase.strip(), passphrase.strip().upper())):
        try:
            key = c.RSA.from_pem(text, p)
        except (ValueError, KeyError, IndexError):
            continue
        save("lg/%s.key" % ip, key.to_pem())
        return key
    raise Fail("lg_passphrase")


def connect(ip, passphrase="", port=SSH_PORT):
    key = unlock(ip, passphrase) if passphrase else None
    if not key:
        saved = load("lg/%s.key" % ip)
        if not saved:
            raise Fail("need_passphrase")
        key = c.RSA.from_pem(saved)
    try:
        return Ssh(ip, port, "prisoner", key)
    except Fail as e:
        if e.key == "lg_login" and not passphrase:  # developer mode was switched off and on: new key
            raise Fail("need_passphrase")
        raise


def luna(t, uri, args, timeout=20):
    # without /dev/null the tool prints nothing
    code, out = t.run("luna-send-pub -n 1 %s %s </dev/null" % (shlex.quote("luna://" + uri), shlex.quote(json.dumps(args))), timeout=timeout)
    for x in reversed(out.split("\n")):
        if x.strip().startswith("{"):
            try:
                return json.loads(x)
            except ValueError:
                pass
    return {}


def details(t):
    r = luna(t, "com.webos.service.tv.systemproperty/getSystemInfo", {"keys": ["modelName", "sdkVersion", "firmwareVersion"]})
    return {"model": str(r.get("modelName") or ""), "webos": str(r.get("sdkVersion") or "")}


def installed(t):
    for a in luna(t, "com.webos.applicationManager/dev/listApps", {}).get("apps") or []:
        if a.get("id") == APP:
            return str(a.get("version") or "")
    return None


def _subscribe(t, uri, args, good, timeout, progress=None):
    """luna calls that answer in steps; returns once the tv said done or failed"""
    end = {}

    def line(text):
        try:
            m = json.loads(text)
        except ValueError:
            return False
        if not isinstance(m, dict):
            return False
        d = m.get("details") or {}
        state = str(d.get("state") or m.get("statusText") or "")
        if m.get("returnValue") is False or re.search("fail", state, re.I) or d.get("errorCode"):
            end["bad"] = str(d.get("reason") or m.get("errorText") or state or "unknown")
        elif re.search(good, state, re.I):
            end["ok"] = True
        elif progress and state:
            progress(state)
        return bool(end)
    _, out = t.run("luna-send-pub -i %s %s </dev/null" % (shlex.quote("luna://" + uri), shlex.quote(json.dumps(args))), timeout=timeout, line=line)
    if "bad" in end:
        low = end["bad"].lower()
        raise Fail("no_space" if "space" in low or "storage" in low else "tv_install", why=end["bad"][:300])
    if not end:
        raise Fail("tv_install", why=out.strip()[-200:] or "no answer")


def install(t, ipk, progress=None, stage=None):
    digest = hashlib.sha256(ipk).hexdigest()
    path = "%s/noonix_%s.ipk" % (TEMP, digest[:10])
    t.run("mkdir -p %s" % TEMP)
    code, out = t.run("cat > %s" % path, stdin=ipk, timeout=120, progress=progress)
    if code:
        raise Fail("no_space" if "space" in out.lower() else "copy_failed", why=out.strip()[-200:])
    try:
        code, out = t.run("sha256sum %s" % path)
        if code == 0 and re.match(r"[0-9a-f]{64}", out) and not out.startswith(digest):
            raise Fail("copy_failed", why="checksum")
        if stage:
            stage()
        _subscribe(t, "com.webos.appInstallService/dev/install", {"id": "com.ares.defaultName", "ipkUrl": path, "subscribe": True}, r"^success|\binstalled", 180)
    finally:
        try:
            t.run("rm -f %s" % path)
        except Fail:
            pass


def remove(t):
    _subscribe(t, "com.webos.appInstallService/dev/remove", {"id": APP, "subscribe": True}, r"^success|removed", 90)


def launch(t):
    luna(t, "com.webos.applicationManager/launch", {"id": APP, "subscribe": False, "params": {}})


# ---- developer mode ends after a while and takes the app with it; lg lets anyone restart the timer ----

def token(t):
    code, out = t.run("cat /var/luna/preferences/devmode_enabled")
    out = out.strip()
    return out if code == 0 and re.match(r"^[0-9a-zA-Z]{20,}$", out) else None


def _session(what, tok):
    try:
        return json.loads(http(SESSION % (what, urllib.parse.quote(tok)), timeout=15))
    except (OSError, ValueError):
        return {}


def renew(tok):
    """restarts the timer. hours left, or none if lg did not say"""
    if _session("Reset", tok).get("result") != "success":
        raise Fail("lg_session")
    return left(tok)


def left(tok):
    r = _session("Check", tok)
    m = re.match(r"(\d+):", str(r.get("errorMsg") or "")) if r.get("result") == "success" else None
    return int(m.group(1)) if m else None
