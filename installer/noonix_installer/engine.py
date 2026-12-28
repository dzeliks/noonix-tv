"""the whole job, the same for the window and the terminal.
ui(kind, value): "step" name, "progress" 0..1. missing sign-in or passphrase comes back as Fail need_signin / need_passphrase"""
from . import discover, lg, release, samsung, wgt
from .base import Fail, load_json, my_ip, port_open, save_json


def quiet(kind, value): pass


def _samsung_link(ip):
    """a link, or the most helpful reason why there is none"""
    try:
        return samsung.connect(ip)
    except Fail as e:
        if e.key not in ("sam_closed", "sam_busy", "tv_silent"):
            raise
        tv, own = samsung.info(ip), discover.mine()
        if not tv:
            raise Fail("lg_not_samsung" if discover.lg_info(ip) else "own_ip" if ip in own else "tv_silent", ip=ip)
        if not tv["dev"]:
            raise Fail("sam_dev_off", ip=my_ip(ip))
        if tv["dev_ip"] and own and tv["dev_ip"] not in own:
            raise Fail("sam_dev_ip", ip=my_ip(ip), other=tv["dev_ip"])
        raise Fail("sam_restart" if e.key == "sam_closed" else "sam_busy", ip=my_ip(ip))


def _samsung(ip, ui, token, package, replace):
    ui("step", "connect")
    d, tv = _samsung_link(ip)
    try:
        duid, before = tv["duid"], samsung.installed(d)
        account = samsung.needs_account(tv["tizen"]) or duid in load_json("account.json", [])
        old = (samsung.version(tv["tizen"]) or (9,)) <= (4, 0, 99)
        if account and not token and (not samsung.account_ready(duid) or old and not samsung.profile(duid)):
            raise Fail("need_signin")
        d.close()  # downloads and certificates can take a while, the tv hangs up on idle links
        ui("step", "download")
        ver, raw = package or release.fetch("samsung", lambda p: ui("progress", p))
        ui("step", "sign")
        author, dist = samsung.account_identity(duid, token, old) if account else samsung.sdk_identity()
        signed = wgt.sign(raw, author, dist)
        ui("step", "copy")
        d, tv = _samsung_link(ip)
        if replace and before is not None:
            samsung.remove(d)
        try:
            samsung.install(d, tv, signed, lambda p: ui("progress", p), lambda: ui("step", "install"))
        except Fail as e:
            if e.key != "sam_bad_cert":
                raise
            if before is not None and not replace:
                raise Fail("sam_other_author", **e.kw)
            if not account:  # some firmwares want samsung's certificate earlier than others
                save_json("account.json", sorted(set(load_json("account.json", []) + [duid])))
                raise Fail("need_signin")
            raise
        ui("step", "open")
        try:
            samsung.launch(d)
        except Fail:
            pass
        return {"version": ver, "tv": "Tizen " + tv["tizen"], "updated": before is not None}
    finally:
        d.close()


def _lg_link(ip, passphrase=""):
    try:
        return lg.connect(ip, passphrase)
    except Fail as e:
        if e.key in ("lg_closed", "lg_keyserver"):
            on, _ = lg.ready(ip)
            if not on:
                if ip in discover.mine():
                    raise Fail("own_ip", ip=ip)
                raise Fail("samsung_not_lg" if samsung.info(ip) else "lg_dev_off" if port_open(ip, 3000, 2) else "tv_silent", ip=ip)
        raise


def _lg(ip, ui, passphrase, package):
    ui("step", "connect")
    with _lg_link(ip, passphrase) as t:
        tv, before = lg.details(t), lg.installed(t)
    ui("step", "download")
    ver, raw = package or release.fetch("lg", lambda p: ui("progress", p))
    ui("step", "copy")
    with _lg_link(ip) as t:
        lg.install(t, raw, lambda p: ui("progress", p), lambda: ui("step", "install"))
        ui("step", "open")
        lg.launch(t)
        hours = None
        try:
            tok = lg.token(t)
            if tok:
                lg.remember(ip, token=tok)
                hours = lg.renew(tok)
        except Fail:
            pass
    return {"version": ver, "tv": ("webOS " + tv["webos"]).strip(), "updated": before is not None, "hours": hours}


def install(ip, brand, ui=quiet, token=None, passphrase="", package=None, replace=False):
    """package (version, bytes) installs a file instead of the newest release"""
    if brand == "samsung":
        return _samsung(ip, ui, token, package, replace)
    return _lg(ip, ui, passphrase, package)


def remove(ip, brand, passphrase=""):
    if brand == "samsung":
        d, _ = _samsung_link(ip)
        with d:
            if samsung.installed(d) is None:
                raise Fail("not_installed")
            samsung.remove(d)
    else:
        with _lg_link(ip, passphrase) as t:
            if lg.installed(t) is None:
                raise Fail("not_installed")
            lg.remove(t)


def renew(ip, passphrase=""):
    """lg only. works with the tv off once the token is known"""
    tok = lg.known(ip).get("token")
    if not tok or passphrase:
        with _lg_link(ip, passphrase) as t:
            tok = lg.token(t)
        if not tok:
            raise Fail("lg_session")
        lg.remember(ip, token=tok)
    return lg.renew(tok)
