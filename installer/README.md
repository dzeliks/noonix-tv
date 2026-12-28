# Noonix TV Installer

Puts Noonix TV on LG (webOS 4+) and Samsung (Tizen 4+) TVs, without a store. One engine in plain Python (3.8+, no
packages, no tools from LG or Samsung), with a window on computers and the same page on phones (`phone.sh` puts it in a-Shell
or Termux). `--text` is a plain menu in the terminal.

- `noonix_installer/`: `lg.py` + `ssh.py` (developer mode key, upload, install, the 1000-hour timer), `samsung.py` + `sdb.py`
  + `wgt.py` (developer mode, certificates, signing, install), `discover.py` (finds TVs), `release.py` (the newest TV files),
  `web.py` + `page/` (the window), `tui.py` (terminals), `strings.py` (every text, English and Serbian)
- `python3 -m noonix_installer` runs it from here. `--help` has the options for doing it without questions
- `python3 build.py pyz|linux|windows|macos` packs it into `dist/`
- `python3 -m unittest discover -s tests` checks the cryptography and Samsung's certificate steps; `tests/fake-lg` is a
  container that behaves like an LG TV in developer mode
- `homebrew.py` writes `tv/hb.json` for LG's Homebrew Channel (`release.yml` runs it)

Certificates: Tizen 5 to 6.5 take Samsung's public SDK certificate. Tizen 4 and 7+ need one from a free Samsung account:
you sign in on Samsung's page, the installer gets a token for the certificate, never the password. The author key is made
once and kept in the installer's data folder: a TV only takes updates signed with the same one.
