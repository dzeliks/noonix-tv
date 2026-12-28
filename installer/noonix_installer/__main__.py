import argparse, sys


def main():
    from . import VERSION
    from .base import Fail, is_phone
    p = argparse.ArgumentParser(prog="noonix-tv-installer", description="Puts Noonix TV on an LG or Samsung TV.")
    p.add_argument("--text", action="store_true", help="stay in this terminal")
    p.add_argument("--window", action="store_true", help="open the window, also on a phone")
    p.add_argument("--serve", action="store_true", help=argparse.SUPPRESS)  # for the mac app: prints the address, opens nothing
    p.add_argument("--tv", metavar="IP", help="skip the search and install on this tv")
    p.add_argument("--passphrase", default="", help="lg: the six characters from the Developer Mode app")
    p.add_argument("--file", help="install this .ipk or .wgt instead of the newest release")
    p.add_argument("--remove", action="store_true", help="with --tv: remove noonix tv")
    p.add_argument("--renew", action="store_true", help="with --tv: restart lg's developer mode timer")
    p.add_argument("--version", action="version", version=VERSION)
    a = p.parse_args()
    for f in (sys.stdout, sys.stderr):
        if f and hasattr(f, "reconfigure"):
            f.reconfigure(errors="replace")
    if a.tv:
        from . import discover, tui
        try:
            package = None
            if a.file:
                import re
                with open(a.file, "rb") as f:
                    package = ((re.search(r"\d+\.\d+\.\d+", a.file) or ["?"])[0], f.read())
                if package[1][:2] != b"PK" and package[1][:7] != b"!<arch>":
                    raise Fail("bad_file")
            tv = discover.look(a.tv)
            if not tv:
                raise Fail("own_ip" if a.tv in discover.mine() else "tv_silent")
            what = "remove" if a.remove else "renew" if a.renew else "install"
            kw = {"passphrase": a.passphrase}
            if what == "install":
                kw["package"] = package
            return 0 if tui.job(tv, what, **kw) else 1
        except Fail as e:
            tui.show_error(e)
            return 1
        except (tui.Quit, KeyboardInterrupt):
            return 1
    if (a.text or is_phone()) and not a.window and not a.serve:
        from . import tui
        return tui.main()
    from . import web
    return web.main(show=not a.serve)


if __name__ == "__main__":
    sys.exit(main())
