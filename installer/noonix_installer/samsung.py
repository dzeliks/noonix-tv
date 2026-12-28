"""samsung tvs (tizen): certificates, signing, installing"""
import io, json, os, pkgutil, re, secrets, time, urllib.error, urllib.parse, zipfile
from . import crypto as c, wgt
from .base import Fail, http, load, multipart, save, version
from .sdb import Sdb

PACKAGE, APP = "NoonixTVap", "NoonixTVap.NoonixTV"
TOOLS = "/home/owner/share/tmp/sdk_tools"
CA = "https://svdca.samsungqbe.com/apis/"
CALLBACK = 4794
SIGN_IN = ("https://account.samsung.com/mobile/account/check.do?serviceID=v285zxnl3h&actionID=StartOAuth2&accessToken=Y"
           "&tokenType=TOKEN&redirect_uri=http://localhost:%d/signin/callback&state=%%s" % CALLBACK)
SIGN_IN_PASTE = "https://account.samsung.com/accounts/TDC/signInGate?clientId=v285zxnl3h&tokenType=TOKEN"
SDK = "https://download.tizen.org/sdk/tizenstudio/official/binary/certificate-generator_%s_ubuntu-64.zip"


# ---- what the tv says about itself ----

def info(ip, timeout=3):
    """none if there is no samsung tv. works without developer mode"""
    try:
        d = json.loads(http("http://%s:8001/api/v2/" % ip, timeout=timeout, local=True, limit=1 << 20))
        dev = d.get("device") or {}
    except (OSError, ValueError, AttributeError):
        return None
    if "Samsung" not in str(dev.get("type", "")) and not dev.get("modelName"):
        return None
    name = re.sub(r"^\[TV\]\s*", "", str(dev.get("name") or d.get("name") or "")).strip()
    return {"brand": "samsung", "ip": ip, "name": name or "Samsung TV", "model": str(dev.get("modelName") or ""),
            "dev": str(dev.get("developerMode", "")) == "1", "dev_ip": str(dev.get("developerIP") or "")}


def duid_of(text):
    for line in reversed(text.replace("\0", "").split("\n")):
        if re.match(r"^[A-Za-z0-9]{10,64}$", line.strip()):
            return line.strip()
    raise Fail("sam_no_duid")


def connect(ip, port=None):
    """an open sdb link and what we need to know about the tv"""
    d = Sdb(ip, *([port] if port else []))
    try:
        caps = d.capabilities()
        tv = {"tizen": caps.get("platform_version", ""), "tools": caps.get("sdk_toolpath") or TOOLS, "duid": duid_of(d.run("shell:0 getduid"))}
        return d, tv
    except BaseException:
        d.close()
        raise


def needs_account(tizen):
    """tizen 5 to 6.5 takes the sdk's own test certificate, everything else wants one from samsung"""
    v = version(tizen)
    return not v or v >= (7, 0, 0) or v <= (4, 0, 99)


# ---- identities. the author key must outlive every update, so it is made once and kept ----

def _key(name):
    text = load(name)
    if text:
        return c.RSA.from_pem(text)
    k = c.RSA.generate()
    save(name, k.to_pem())
    return k


def _cert(name):
    text = load(name)
    found = c.unpem(text, "CERTIFICATE") if text else []
    if not found:
        return None
    _, start, end = c.cert_parts(found[0][2])
    now = time.strftime("%Y%m%d%H%M%SZ", time.gmtime(time.time() + 86400))
    return found[0][2] if now < end else None


def _bundled(name):
    return c.unpem(pkgutil.get_data(__package__, "certs/" + name).decode())[0][2]


def _sdk_files():
    if not load("sdk/p12", True):
        raw = None
        for v in ("0.1.6", "0.1.5", "0.1.4"):
            try:
                raw = http(SDK % v, timeout=60)
                break
            except urllib.error.HTTPError:
                continue
        if raw is None:
            raise Fail("no_sdk")
        z, base = zipfile.ZipFile(io.BytesIO(raw)), "data/tools/certificate-generator/certificates/"
        for n, src in (("ca.pem", "developer/tizen-developer-ca.cer"), ("ca-key.pem", "developer/tizen-developer-ca-privatekey.pem"), ("conf", "developer/conf.ini"),
                       ("signer.pem", "distributor/tizen-distributor-signer.cer"), ("signer-ca.pem", "distributor/tizen-distributor-ca.cer"), ("p12", "distributor/tizen-distributor-signer.p12")):
            save("sdk/" + n, z.read(base + src))
    der = lambda n: c.unpem(load("sdk/" + n), "CERTIFICATE")[0][2]
    return der


def sdk_identity():
    """samsung publishes these keys with its sdk, no account needed"""
    der = _sdk_files()
    key, cert = _key("sdk/author.key"), _cert("sdk/author.pem")
    if not cert:
        password = re.search(r"DEV=(\S+)", load("sdk/conf")).group(1)
        issuer = c.RSA.from_pem(load("sdk/ca-key.pem"), password)
        day = lambda s: c.der(0x18 if s[:4] >= "2050" else 0x17, (s if s[:4] >= "2050" else s[2:]).encode())
        now = time.time()
        ext = lambda o, v, crit=b"\1\1\xff": c.seq(c.oid(o), crit, c.octets(v))
        body = c.seq(c.der(0xA0, c.integer(2)), c.integer(secrets.randbits(63)), c.SHA512_RSA, c.cert_parts(der("ca.pem"))[0],
                     c.seq(day(time.strftime("%Y%m%d%H%M%SZ", time.gmtime(now - 30 * 86400))), day(time.strftime("%Y%m%d%H%M%SZ", time.gmtime(now + 3650 * 86400)))),
                     c.name(("CN", "Noonix TV")), key.spki(),
                     c.der(0xA3, c.seq(ext("2.5.29.19", c.seq(b"\1\1\xff")), ext("2.5.29.15", b"\3\2\2\xf4"), ext("2.5.29.37", c.seq(c.oid("1.3.6.1.5.5.7.3.3")), b""))))
        cert = c.signed(body, issuer)
        save("sdk/author.pem", c.pem("CERTIFICATE", cert))
    return (key, [cert, der("ca.pem")]), (c.p12_key(load("sdk/p12", True), "tizenpkcs12passfordsigner"), [der("signer.pem"), der("signer-ca.pem")])


def account_ready(duid):
    return bool(_cert("samsung/author.pem") and _cert("samsung/%s.pem" % duid))


def profile(duid):
    return load("samsung/%s.xml" % duid, True)


def read_token(text):
    """what samsung hands over after the sign-in: json, or a form or query holding it"""
    text = str(text).strip()
    tries = [text] + re.findall(r"\{.*\}", text, re.S)
    q = urllib.parse.parse_qs(text[text.find("?") + 1:])
    tries += q.get("code", [])
    for t in tries + [{k: v[0] for k, v in q.items()}]:
        try:
            d = t if isinstance(t, dict) else json.loads(t)
            token, user = d.get("access_token") or d.get("accessToken"), d.get("userId") or d.get("user_id")
            if token and user:
                return {"token": token, "user": user, "email": d.get("inputEmailID") or d.get("email") or user}
        except (ValueError, AttributeError):
            continue
    raise Fail("bad_token")


def _ask(path, token, fields, name, request):
    body, head = multipart(dict(access_token=token["token"], user_id=token["user"], **fields), {"csr": (name, request.encode())})
    try:
        return http(CA + path, body, head, timeout=60)
    except urllib.error.HTTPError as e:
        try:
            why = json.loads(e.read())["error"]["description"]
        except (ValueError, KeyError, TypeError, OSError):
            why = "HTTP %d" % e.code
        raise Fail("sam_expired" if e.code == 401 else "sam_cert", why=str(why)[:200])


def account_identity(duid, token=None, old=False):
    """certificates from samsung for this tv. they stay valid for years, so the sign-in is needed once"""
    key, author = _key("samsung/author.key"), _cert("samsung/author.pem")
    mine, dist = "samsung/%s" % duid, _cert("samsung/%s.pem" % duid)
    if (not author or not dist or old and not profile(duid)) and not token:
        raise Fail("need_signin")
    if not author:
        r = _ask("v3/authors", token, {"platform": "VD"}, "author.csr", c.csr(key, [("CN", "Noonix TV")]))
        author = _take("samsung/author.pem", r)
    if not dist or old and not profile(duid):
        dkey = _key(mine + ".key")
        req = c.csr(dkey, [("CN", "TizenSDK"), ("E", token["email"])], ["URN:tizen:packageid=", "URN:tizen:deviceid=" + duid])
        f = {"platform": "VD", "privilege_level": "public", "developer_type": "Individual"}
        dist = _take(mine + ".pem", _ask("v3/distributors", token, f, "distributor.csr", req))
        if old:
            xml = _ask("v1/distributors", token, f, "distributor.csr", req)
            if not xml.lstrip().startswith(b"<"):
                raise Fail("sam_cert", why="no device profile")
            save(mine + ".xml", xml)
    return (key, [author, _bundled("samsung-author-ca.pem")]), (_key(mine + ".key"), [dist, _bundled("samsung-public-ca.pem")])


def _take(name, reply):
    found = c.unpem(reply.decode("utf-8", "replace"), "CERTIFICATE")
    if not found:
        raise Fail("sam_cert", why="no certificate in the answer")
    save(name, c.pem("CERTIFICATE", found[0][2]))
    return found[0][2]


# ---- on the tv ----

REASONS = ((r"\[?118,? ?-?0?1[12]\]?|Check certificate error|11801[12]", "sam_bad_cert"), (r"118,? ?-?0?22|118022", "sam_blocked"), (r"118,? ?-?0?19|118019|118,? ?-4\b", "sam_too_old"),
           (r"\[116|no space|not enough space", "no_space"))


def check_result(text):
    low = text.lower()
    if "install failed" in low or "val[fail]" in low or "uninstall failed" in low or not ("spend time" in low or "completed" in low or "val[ok]" in low):
        for pattern, key in REASONS:
            if re.search(pattern, text, re.I):
                raise Fail(key, why=_why(text))
        raise Fail("tv_install", why=_why(text))


def _why(text):
    lines = [x.strip() for x in text.split("\n") if x.strip()]
    hits = [x for x in lines if re.search("fail|error|reason", x, re.I)]
    return " / ".join((hits or lines)[-3:])[:300]


def installed(d):
    """version number on the tv, "" if the app is there but silent about it, none if not"""
    for block in re.split(r"^-*app_id\b", d.run("shell:0 vd_applist"), flags=re.M)[1:]:
        if PACKAGE in block:
            m = re.search(r"app_version\s*=\s*([0-9][0-9.]*)", block)
            return m.group(1) if m else ""
    return None


def install(d, tv, signed, progress=None, stage=None):
    path = "%s/%s.wgt" % (tv["tools"].rstrip("/"), PACKAGE)
    xml = profile(tv["duid"])
    if xml and version(tv["tizen"]) and version(tv["tizen"]) <= (4, 0, 99):
        d.push(xml, TOOLS + "/device-profile.xml")
    d.push(signed, path, progress)
    if stage:
        stage()

    def line(t):
        m = re.search(r"installing\[(\d+)\]", t)
        if m and progress:
            progress(min(int(m.group(1)), 100) / 100)
    check_result(d.run("shell:0 vd_appinstall %s %s" % (PACKAGE, path), 240, line))


def remove(d):
    check_result(d.run("shell:0 vd_appuninstall " + PACKAGE, 120))


def launch(d):
    return d.run("shell:0 was_execute " + APP, 20)
