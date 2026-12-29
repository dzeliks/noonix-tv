# Noonix TV for LG and Samsung TVs (preview)

The web app that runs on LG webOS and Samsung Tizen TVs. It is its own client, written in TypeScript
without a framework, because the oldest supported TVs (webOS 4, Tizen 4, both from 2018) run
Chromium 53 and 56: no WebAssembly, so the Rust core can't run there. The parts of the core a TV
needs are ported to TypeScript in `src/data`.

What it does:

- Home, Movies, Shows and Library pages, details with seasons and episodes, search with an on-screen
  keyboard, a first-run setup (language, terms, an addon, Trakt) and profiles.
- Sources from Stremio addons, ranked for the TV: what it can't play well (above the picture
  quality, AV1 on older TVs, Dolby Vision only, DTS on Samsung) goes last and is marked. Direct
  links (a debrid addon) play best; torrents play through the engine below once allowed.
- The player: the TV's own `<video>`, or Samsung AVPlay on Tizen (MKV, 4K HDR). Resume, Continue
  Watching, Up Next, Skip Intro (IntroDB), audio and subtitle tracks, subtitles found online
  (OpenSubtitles and subtitle addons), a source that won't start hands over to the next one.
- Trakt: sign-in by code, scrobbles, paused playbacks from other devices, the watchlist.
- Settings: language, subtitle language, picture quality (Auto follows the TV, its memory and a speed
  check of its internet), preferred and hidden release patterns
  (as on the desktop: whole words or `/regex/`), low memory mode, addons, profiles, your own TMDB
  key. A newer release on GitHub is announced once (a TV can't install it itself).

Debrid services come in through addons, as on the other builds (a debrid addon set up with your
key). On LG, 4K and HDR10 come from the file itself (the TV's player reads them; webOS has no hint
for a plain file), not yet seen on a real LG TV.

## Torrents

Torrent sources stay hidden until they're allowed in Settings (a prompt says what they are). Then
they play through a streaming server at `http://127.0.0.1:11470` on the TV itself that speaks the
same public HTTP API as Stremio's streaming server (`/<info hash>/<file index>`, ranges), so a
Stremio Service on a computer works too. Noonix TV isn't affiliated with Stremio.
`engine/` is that server, our own: [torrent-stream](https://github.com/mafintosh/torrent-stream)
(MIT) and a small HTTP front. It runs beside the app as a webOS JS service
(`io.github.dzeliks.noonixtv.engine`) or a Tizen web service (`<package>.Engine`), started when a
torrent plays or a network share is opened, and gone after 10 idle minutes. It only downloads (it never uploads or tells peers
what it has), keeps the video in memory only (220 MB, 96 MB in low memory mode, mostly ahead of
where you are) and writes nothing to disk: seeking back further fetches those pieces again. One
torrent at a time.

Settings › Streaming server can point the TV at a computer instead (Noonix TV with Stream torrents
to TVs on, or Stremio Service), which has more memory and a disk. Noonix TV on the computer asks
there before a new TV can use it (Allow / Cancel), and keeps the TVs you allowed by address.

## Network shares

As on the desktop, Settings › Library takes folders on a NAS or another computer: SMB (2.0 to 3.1.1,
with signing and encryption, as on Windows, macOS and Samba), WebDAV (http or https) and FTP. The
videos in them are read from their names (`Show/Season 1/Show S01E02.mkv`, `Movie (2010).mkv`),
matched on TMDB, shown in an On Your Network row, and come first among a title's sources. The TV's
browser can't open a share itself, so the engine above does: it lists the folders and serves a file
to the player with ranges (`engine/smb.js`, `dav.js`, `ftp.js`, plain Node.js, nothing bundled from
npm). The shares and their passwords stay on the TV, in the app's storage.

`engine/NOTICES.txt` in each package holds the licenses of everything the engine bundles; the build
stops if one isn't MIT or ISC.

## In a browser

The same app runs in a desktop or phone browser, with a mouse, touch or a keyboard. With Node.js 18 or newer:

```
cd tv
npm run web
```

The first run fetches the build tools. Then it builds the app and opens it at `http://localhost:8080`. `npm run web -- --lan`
also lets the other devices on your network open it, and `npm run web -- --port 9000` picks another port.

Each release also has `Noonix-TV-<version>-web.zip`: the built page. Unzip it onto any static host with https (or
localhost): the offline start and installing as an app need https.

- **Mouse:** click to open or press, right-click a poster for its options, the wheel moves between rows (with Shift
  for sideways), the round button top left (or the browser's back) goes back. In the player, click the picture to
  pause, double-click or press F for full screen, and drag on the seek bar.
- **Touch:** tap, swipe between rows and posters.
- **Keyboard:** the arrows, Enter, Esc or Backspace to go back, Space to pause. Type straight into search and the
  other fields, or paste.
- **Kept in the browser:** settings, profiles, logins and progress stay in its storage (it asks the browser to keep
  it). Installed as an app (Chrome, Edge, Safari's Add to Home Screen), it starts without the network too.
- **What plays:** links your browser can decode: H.264, VP9 and AV1 or HEVC where the browser and GPU support them,
  with AAC, Opus or MP3 sound. Sources with Dolby or DTS sound, or a codec this browser lacks, are listed last with
  the reason. Torrents need a streaming server (Settings), and network shares need the TV apps.
- **Hosting it:** `npm run web:build` leaves a static site in `dist/web`. Any web server serves it; installing as an
  app and starting offline need https (or localhost).

A build without the `NOONIX_TMDB_*` keys asks for your own TMDB key in Settings › TMDB key.

## Build

```sh
cd tv
npm ci
npm run check            # type check
npm run build            # dist/app: the app folder
npm ci --prefix engine   # the torrent engine's packages
npm run package          # + dist/Noonix-TV-<version>-webos-preview.ipk and -tizen-unsigned-preview.wgt
```

`NOONIX_TMDB_API_KEY` (or `NOONIX_TMDB_READ_TOKEN`), `NOONIX_TRAKT_CLIENT_ID` and
`NOONIX_TRAKT_CLIENT_SECRET` in the environment become the built-in keys, as in the other builds. `node tools/build.mjs --dev` keeps
the script readable.

The bundle is ES5: esbuild joins the modules, TypeScript 5.9 lowers them (TypeScript 7 can't emit
ES5), esbuild minifies the result. The `.ipk` and `.wgt` are written by `tools/build.mjs` itself,
so no LG or Samsung SDK is needed to build them. The engine is bundled by `tools/engine.mjs` the same
way, for the TVs' Node.js (as old as 4.4 on Samsung, 8 on LG), with a few patches to torrent-stream
it applies at bundle time (the comments there say why); it fails loudly if they no longer fit.

Releases get both packages from the `tv` job in `.github/workflows/release.yml`.

## Install

The easy way is the [Noonix TV Installer](../DOWNLOAD.md#lg-and-samsung-tvs-preview) (`installer/`): Windows, macOS,
Linux, or a phone's terminal.

### Step by step

The phone or computer and the TV have to be on the same network. The TV part is needed once per TV, and the installer
shows it too ("Get the TV ready").

**1. Get the TV ready**

LG:

1. Open the LG app store (Apps) on the TV, search for **Developer Mode** and install it.
2. Open it and sign in with a free LG developer account (make one at [webostv.developer.lge.com](https://webostv.developer.lge.com)).
3. Turn **Dev Mode Status** on. The TV restarts by itself.
4. Open the Developer Mode app again, turn **Key Server** on and leave the app open. Note the 6-character
   passphrase at the bottom left.

Samsung:

1. Open **Apps** from Home, scroll all the way down and open **App Settings**.
2. Press **1 2 3 4 5** on the remote. No number keys: press the 123 button (on newer remotes it has a gear too) until a
   number pad shows on the TV.
3. Turn developer mode **On**, type the address of your phone or computer as **Host PC IP** (the installer shows it), and
   press OK.
4. Hold the power button until the TV turns off and starts again (a short press only puts it to sleep). When Apps says
   **Develop Mode** at the top, it worked.

<img src="../docs/screenshots/installer-tv-steps.png" width="640" alt="The installer showing two of the steps, for LG and for Samsung">

**2. Start the installer**

On a computer, [download it and open it](../DOWNLOAD.md#lg-and-samsung-tvs-preview).

On a phone, install [a-Shell mini](https://apps.apple.com/app/a-shell-mini/id1543537943) (iPhone, iPad) or
[Termux](https://termux.dev) (Android), paste this line there and press Enter:

```sh
curl -fsSL https://raw.githubusercontent.com/dzeliks/noonix-tv/main/installer/phone.sh | sh
```

The installer opens as a page: inside a-Shell on an iPhone, in the browser on Android. If the iPhone asks to let a-Shell
find devices on your local network, allow it and tap **Search again**. Next time, type `noonix-tv` in the same app.
`noonix-tv --text` is a plain menu in the terminal instead.

**3. Install**

1. Pick your TV. If it isn't in the list, choose **Type the TV's address** (it's in the TV's network settings).
2. Choose **Install or update**.
3. LG asks for the passphrase from the Developer Mode app: big and small letters matter. Samsung TVs from about 2023 on
   (Tizen 7+) and from 2018 (Tizen 4) ask you to sign in with a free Samsung account, on Samsung's own page.
4. Wait for **Noonix TV is on your TV**. It opens by itself, and stays with your other apps.

<img src="../docs/screenshots/installer-phone.png" width="840" alt="The installer on a phone: picking the TV, the passphrase, done">

**Later:** run it again to update. LG removes the app when developer mode ends (about 41 days): choose
**Restart the 1000-hour timer** before that. To take it off, choose **Remove Noonix TV**.

### Other ways

**LG, a rooted TV:** in Homebrew Channel, Settings › Add repository, type

```
https://raw.githubusercontent.com/dzeliks/noonix-tv/main/tv/hb.json
```

Noonix TV is then in its list, updates too. An app installed this way stays when developer mode ends.

**LG, not rooted:** turn on Developer Mode (the Developer Mode app from LG's store, signed in with a free LG developer
account), then install the `.ipk` with [webOS Dev Manager](https://github.com/webosbrew/dev-manager-desktop) or the webOS
CLI (`ares-setup-device`, `ares-install`). Developer mode lasts 1000 hours (about 41 days; some TVs showed 50 before):
restart the timer in the Developer Mode app or the installer, or the TV removes the apps installed this way.

**Samsung:** an app has to be signed for the TV it goes on, so the `.wgt` can't be copied as it is. These sign it for you,
with the TV in developer mode:

- [Apps2Samsung](https://github.com/Apps2Samsung/Apps2Samsung): your own sources › add
  `https://github.com/dzeliks/noonix-tv`
- [TizenBrew Installer](https://github.com/reisxd/TizenBrewInstaller): install from GitHub,
  `dzeliks/noonix-tv`
- Tizen Studio: `tizen package -t wgt -s <profile>` on `dist/app` with your own Samsung certificate, then `tizen install`

A Samsung TV that has the app from one tool only takes updates from the same tool: remove the app to switch.

## Develop

- `node tools/cdp.mjs <port> shot|key|eval|reload` drives a page over the DevTools protocol: the
  webOS TV simulators (start them with `--remote-debugging-port`) and old Chromium builds.
- The Samsung TV web simulator (Tizen Studio, `tools/sec-tv-simulator`) takes its arguments as
  `--key=value`: `nwjs --file=<dist/app/index.html> --platform=tizentv --resolution=1920x1080
  --remote-debugging-port=<port> --disableInspector`. It runs a copy it makes at launch, so start
  it again after a build. Focus the app's frame (`document.getElementById("document")`) before
  sending keys.
- Keys: arrows, OK (held: options), Back (held: leave), the media and colour keys. In a desktop
  browser: Escape or Backspace for Back, M for options. In the player, Down with the overlay up
  opens audio and subtitles; the options key opens the sources.
- `node tools/engine.mjs [out.js]` builds the engine to run on a computer
  (`node dist/engine-plain.js`, port 11470; `NOONIX_ENGINE_CAP=<bytes>` sets its memory). The
  Samsung simulator can't run Tizen services, so point it at that one.
- `NOONIX_HIDE=<tmdb ids>` at build time keeps titles out of test runs and screenshots.
