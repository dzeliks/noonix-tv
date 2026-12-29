"""the terminal version: numbered choices, works in termux and a-shell"""
import ipaddress, os, select, shutil, sys, textwrap
from . import VERSION, discover, engine, samsung
from .base import Fail, is_ios, my_ip, open_url
from .signin import Callback
from .strings import error, find_ip, guide, lang, set_lang, t

COLOR = "NO_COLOR" not in os.environ and sys.stdout.isatty()
PINK, SOFT, DIM, BOLD, GOOD, BAD, OFF = ("\033[38;5;205m", "\033[38;5;218m", "\033[2m", "\033[1m", "\033[38;5;120m", "\033[38;5;210m", "\033[0m") if COLOR else ("",) * 7
CAT = ("   o   o", "    \\ /", "   /\\_/\\", "  ( o.o )", "   > w <")


class Quit(Exception): pass


def width(): return max(30, min(shutil.get_terminal_size((60, 20)).columns, 76)) - 2


def say(text="", color="", pad=" "):
    for part in text.split("\n"):
        for x in textwrap.wrap(part, width(), break_long_words=False, break_on_hyphens=False) or [""]:
            print(pad + color + x + (OFF if color else ""))


def head(title="", sub=""):
    if COLOR:
        print("\033[2J\033[H", end="")
    side = ("", BOLD + t("title") + OFF, DIM + "v" + VERSION + OFF, "", "")
    print()
    for a, b in zip(CAT, side):
        print(" " + PINK + a.ljust(13) + OFF + b)
    print(" " + PINK + "─" * width() + OFF)
    if title:
        say(title, BOLD)
    if sub:
        say(sub, DIM)
    print()


def read(prompt):
    try:
        return input(" " + PINK + prompt + " › " + OFF).strip()
    except (EOFError, KeyboardInterrupt):
        print()
        raise Quit


def choose(options):
    """options [(value, label, note)]"""
    for i, (_, label, *note) in enumerate(options, 1):
        print(" %s%2d%s  %s" % (PINK + BOLD, i, OFF, label))
        if note and note[0]:
            say(note[0], DIM, "     ")
    print()
    while True:
        x = read(t("choose"))
        if x.isdigit() and 1 <= int(x) <= len(options):
            return options[int(x) - 1][0]


class Steps:
    """one line per step, the running one carries a bar"""
    def __init__(self): self.name, self.last = None, -1

    def _line(self, mark, color, extra=""):
        text = " %s%s%s %s %s" % (color, mark, OFF, t("s_" + self.name), extra)
        print(("\r\033[K" if COLOR else "") + text, end="" if COLOR else "\n", flush=True)

    def __call__(self, kind, value):
        if kind == "step":
            self.end()
            self.name, self.last = value, -1
            self._line("•", PINK)
        elif COLOR and self.name and int(value * 100) != self.last:
            self.last = int(value * 100)
            n = max(6, min(20, width() - len(t("s_" + self.name)) - 10))
            full = int(value * n)
            self._line("•", PINK, PINK + "━" * full + OFF + DIM + "─" * (n - full) + OFF + " %d%%" % self.last)

    def end(self, ok=True):
        if self.name:
            if COLOR or not ok:
                self._line("✓" if ok else "✗", GOOD if ok else BAD)
                if COLOR:
                    print()
            self.name = None


def show_error(e):
    title, todo, why = error(e)
    print()
    say(title, BAD + BOLD)
    say(todo)
    if why:
        say(t("details") + ": " + why, DIM)
    print()


def sign_in():
    head(t("signin"), t("signin_why"))
    cb = None if is_ios() or os.name != "posix" else Callback()
    try:
        if cb and cb.srv:
            open_url(cb.url)
            say(cb.url, SOFT)
            print()
            say(t("signin_wait") + "…")
            say(t("signin_paste"), DIM)
            say(samsung.SIGN_IN_PASTE, SOFT)
        else:
            say(t("signin_open"))
            print()
            say(samsung.SIGN_IN_PASTE, SOFT)
        print()
        print(" " + PINK + t("paste") + " › " + OFF, end="", flush=True)
        text = ""
        while True:
            if cb and cb.srv:
                while not cb.got.is_set() and not select.select([sys.stdin], [], [], 0.3)[0]:
                    pass
                if cb.got.is_set():
                    print()
                    return cb.token
            line = sys.stdin.readline()
            if not line:
                raise Quit
            text += line
            if not text.strip():
                raise Fail("need_signin")
            try:
                return samsung.read_token(text)
            except Fail:
                if "}" in line or not line.strip():
                    raise
    except KeyboardInterrupt:
        print()
        raise Quit
    finally:
        if cb:
            cb.close()


def prepare(tv):
    ip = my_ip(tv["ip"]) if tv["ip"] else my_ip()
    head(t("prep"), tv["name"])
    for i, (a, b) in enumerate(guide(tv["brand"], ip), 1):
        print(" %s%d%s %s%s%s" % (PINK + BOLD, i, OFF, BOLD, a, OFF))
        say(b, "", "   ")
        print()
    if tv["brand"] == "samsung":
        print(" %s: %s%s%s\n" % (t("your_ip"), SOFT + BOLD, ip or "?", OFF))
    read(t("enter"))


def job(tv, what, **kw):
    """runs one action and asks for whatever turns out to be missing. true when it worked"""
    while True:
        steps = Steps()
        try:
            head(tv["name"])
            if what == "install":
                r = engine.install(tv["ip"], tv["brand"], steps, **kw)
                steps.end()
                print()
                say(t("done", version=r["version"]), GOOD + BOLD)
                say(t("done_sub"))
                say(t("done_sam") if tv["brand"] == "samsung" else t("done_hours", hours=r["hours"]) if r.get("hours") else t("done_lg"), DIM)
            elif what == "remove":
                engine.remove(tv["ip"], tv["brand"], kw.get("passphrase", ""))
                say(t("removed"), GOOD + BOLD)
            else:
                hours = engine.renew(tv["ip"], kw.get("passphrase", ""))
                say(t("renewed"), GOOD + BOLD)
                if hours:
                    say(t("renewed_hours", hours=hours))
            print()
            return True
        except Fail as e:
            steps.end(False)
            if e.key == "need_signin":
                try:
                    kw["token"] = sign_in()
                except Fail as e2:
                    show_error(e2)
                    read(t("enter"))
                continue
            if e.key == "sam_expired":
                kw.pop("token", None)
            show_error(e)
            if e.key in ("need_passphrase", "lg_passphrase"):
                say(t("pass_help"), DIM)
                kw["passphrase"] = read(t("pass"))
                continue
            opts = [("again", t("retry")), ("back", t("back"))]
            if e.key == "sam_other_author":
                opts.insert(0, ("replace", t("replace")))
            elif e.key in ("sam_dev_off", "sam_dev_ip", "sam_closed", "sam_restart", "lg_dev_off", "lg_closed", "lg_keyserver"):
                opts.insert(0, ("prep", t("prep")))
            x = choose(opts)
            if x == "back":
                return False
            if x == "prep":
                prepare(tv)
            kw["replace"] = x == "replace"
            if what != "install" or not kw["replace"]:
                kw.pop("replace")


def brand():
    return choose([("samsung", "Samsung"), ("lg", "LG"), ("", t("back"))])


def by_ip():
    for x in find_ip().values():
        say(x, DIM)
    print()
    while True:
        x = read(t("ip"))
        if not x:
            return None
        try:
            ip = str(ipaddress.IPv4Address(x))
        except ValueError:
            show_error(Fail("bad_ip"))
            continue
        tv = discover.look(ip)
        if tv:
            return tv
        if ip in discover.mine():
            show_error(Fail("own_ip"))
            continue
        show_error(Fail("tv_silent"))
        print()
        make = brand()
        if make:
            return {"brand": make, "ip": ip, "name": "Samsung TV" if make == "samsung" else "LG TV", "model": "", "dev": False, "dev_ip": ""}


def device(tv):
    if not tv["dev"]:
        prepare(tv)
    while True:
        head(tv["name"], ("%s  %s" % (tv["model"], tv["ip"])).strip())
        opts = [("install", t("install"))]
        if tv["brand"] == "lg":
            opts.append(("renew", t("renew")))
        opts += [("prep", t("prep")), ("remove", t("remove")), ("back", t("back"))]
        x = choose(opts)
        if x == "back":
            return
        if x == "prep":
            prepare(tv)
        elif job(tv, x):
            read("Enter")
            if x == "install":
                return


def main():
    try:
        while True:
            head(t("tagline"), t("preview"))
            print(" " + PINK + "•" + OFF + " " + t("searching") + "…")
            if is_ios():
                say(t("ios_net"), DIM)
            tvs = discover.scan()
            head(t("pick") if tvs else t("none"))
            x = choose([(tv, "%s %s(%s)%s" % (tv["name"], DIM, tv["ip"], OFF), t("dev_on") if tv["dev"] else t("dev_off")) for tv in tvs]
                       + [("scan", t("again")), ("ip", t("by_ip"))] + ([] if tvs else [("prep", t("prep"))]) + [("lang", t("lang")), ("quit", t("quit"))])
            if x == "quit":
                return 0
            if x == "lang":
                set_lang("en" if lang() == "sr" else "sr")
            elif x == "ip":
                tv = by_ip()
                if tv:
                    device(tv)
            elif x == "prep":
                say(t("none_prep"))
                print()
                make = brand()
                if make:
                    prepare({"brand": make, "ip": "", "name": "Samsung TV" if make == "samsung" else "LG TV"})
            elif x != "scan":
                device(x)
    except (Quit, KeyboardInterrupt):
        print()
        return 0
