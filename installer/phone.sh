#!/bin/sh
# the noonix tv installer on a phone: a-shell and a-shell mini (iphone), termux (android). any other terminal works too
#   curl -fsSL https://raw.githubusercontent.com/dzeliks/noonix-tv/main/installer/phone.sh | sh
# a-shell's sh: no exit, no cd, and `python3 -c` loses its quotes. python starts on the last line, once all of this is read
URL="${NOONIX_PYZ:-https://github.com/dzeliks/noonix-tv/releases/latest/download/noonix-tv-installer.pyz}"
PY="/usr/bin/env python3"
if [ "$TERM_PROGRAM" = "a-Shell" ]; then
  DIR="$HOME/Documents/.noonix-tv"; BIN="$HOME/Documents/bin"; IN=""
elif [ "${PREFIX#*com.termux}" != "$PREFIX" ]; then
  DIR="$HOME/.noonix-tv"; BIN="$PREFIX/bin"; IN=/dev/tty; PY="$PREFIX/bin/python3"
  command -v python3 > /dev/null 2>&1 || pkg install -y --no-install-recommends python < /dev/null
else
  DIR="$HOME/.noonix-tv-installer"; BIN="$DIR"; IN=/dev/tty
fi
mkdir -p "$DIR" "$BIN"
echo "Getting the Noonix TV Installer..."
# a failed download keeps the copy from last time. the file says whether it worked, a-shell's exit codes may not
rm -f "$DIR/new.pyz"
curl -fsSL --retry 2 --connect-timeout 20 -o "$DIR/new.pyz" "$URL"
if [ -s "$DIR/new.pyz" ]; then mv -f "$DIR/new.pyz" "$DIR/n.pyz"; fi
# a-shell's python keeps modules and zip listings between runs
printf '%s\n' "#!$PY" 'import sys, zipimport' \
  "path = '$DIR/n.pyz'" \
  'for m in [m for m in sys.modules if m.split(".")[0] == "noonix_installer"]: del sys.modules[m]' \
  'sys.path_importer_cache.pop(path, None)' \
  'getattr(zipimport, "_zip_directory_cache", {}).pop(path, None)' \
  'sys.path.insert(0, path)' \
  'from noonix_installer.__main__ import main' \
  'sys.exit(main())' > "$BIN/noonix-tv"
chmod 755 "$BIN/noonix-tv" 2> /dev/null
if [ ! -s "$DIR/n.pyz" ]; then
  echo "The download didn't work. Check the internet connection and paste the line again."
elif [ -n "$IN" ] && [ -r "$IN" ] && (: < "$IN") 2> /dev/null; then
  python3 "$BIN/noonix-tv" < "$IN"
else
  python3 "$BIN/noonix-tv"
fi
