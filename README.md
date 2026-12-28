<p align="center">
  <img src="dist/noonix-tv.svg" width="160" alt="Noonix TV">
</p>

<h1 align="center">Noonix TV</h1>

<p align="center">
  A cross-platform media player for the living room and out of it: browse and play your own movies and shows, and the
  sources you connect, with a remote, a controller, a mouse or a touch screen.
</p>

<p align="center">
  <a href="https://github.com/dzeliks/noonix-tv/actions/workflows/ci.yml"><img src="https://github.com/dzeliks/noonix-tv/actions/workflows/ci.yml/badge.svg" alt="ci"></a>
  <a href="https://github.com/dzeliks/noonix-tv/releases/latest"><img src="https://img.shields.io/badge/download-latest-F0559F" alt="download"></a>
</p>

<p align="center">
  <img src="docs/screenshots/home.jpg" alt="Home">
</p>

<table>
  <tr>
    <td><img src="docs/screenshots/player.jpg" alt="The player"></td>
    <td><img src="docs/screenshots/details.jpg" alt="A title's page"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/subtitles.jpg" alt="Picking subtitles while watching"></td>
    <td><img src="docs/screenshots/timing.jpg" alt="Moving the subtitles earlier or later"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/match.jpg" alt="Fixing a source or subtitles while watching"></td>
    <td><img src="docs/screenshots/library.jpg" alt="The videos on this computer"></td>
  </tr>
</table>

<p align="center">
  <img src="docs/screenshots/iphone/upright-1-home.png" width="19%" alt="Home on an iPhone held upright">
  <img src="docs/screenshots/iphone/upright-2-title.png" width="19%" alt="A title's page on an iPhone">
  <img src="docs/screenshots/iphone/upright-3-library.png" width="19%" alt="The library on an iPhone">
  <img src="docs/screenshots/iphone/upright-4-search.png" width="19%" alt="Search on an iPhone">
  <img src="docs/screenshots/iphone/upright-5-list.png" width="19%" alt="A row opened as a list on an iPhone">
</p>

## Download

The buttons download the files of the [latest release](https://github.com/dzeliks/noonix-tv/releases/latest).

### Linux

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-x86_64.AppImage"><img src="docs/badges/linux.svg" height="44" alt="Download the AppImage"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-aarch64.AppImage"><img src="docs/badges/linux-arm.svg" height="44" alt="Download the AppImage for ARM"></a>

For Ubuntu 22.04, Debian 12, Fedora 36 or newer; on ARM, Ubuntu 24.04, Debian 13 or newer. `chmod +x` it and run it.

### Windows

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-windows-x64-setup.exe"><img src="docs/badges/windows.svg" height="44" alt="Download the Windows setup"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-windows-x64.zip"><img src="docs/badges/windows-zip.svg" height="44" alt="Download the portable Windows version"></a>

For Windows 10 and 11. The setup installs per user without admin rights, the portable version runs without installing.

### macOS

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/noonix-tv-1.8.5-macos-arm64.zip"><img src="docs/badges/macos-arm.svg" height="44" alt="Download for a Mac with Apple silicon"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/noonix-tv-1.8.5-macos-x86_64.zip"><img src="docs/badges/macos-intel.svg" height="44" alt="Download for an Intel Mac"></a>

For macOS 14 or newer. Not notarised yet: on the first launch click Done, then System Settings › Privacy & Security ›
Open Anyway.

### iPhone and iPad

<a href="https://altstore.io"><img src="docs/badges/altstore.svg" height="44" alt="Get AltStore"></a>
<a href="https://sidestore.io"><img src="docs/badges/sidestore.svg" height="44" alt="Get SideStore"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-ios.ipa"><img src="docs/badges/ipa.svg" height="44" alt="Download the .ipa for iPhone and iPad"></a>

For iOS and iPadOS 17 or newer. **AltStore** and **SideStore** install the app and offer every new version. Add this
source in either one:

```
https://github.com/dzeliks/noonix-tv/releases/latest/download/altstore-source.json
```

**On its own**, the `.ipa` is unsigned: install it with a sideloading tool such as Sideloadly.

### Apple TV

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-tvos.ipa"><img src="docs/badges/ipa.svg" height="44" alt="Download the .ipa for Apple TV"></a>

For tvOS 26 or newer. Unsigned: install it with a sideloading tool such as Sideloadly.

### Android

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-android-arm64.apk"><img src="docs/badges/android.svg" height="44" alt="Download the .apk for most Android devices"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-android-armv7.apk"><img src="docs/badges/android-32.svg" height="44" alt="Download the .apk for 32-bit TV boxes"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-android-x86_64.apk"><img src="docs/badges/android-x86.svg" height="44" alt="Download the .apk for Chromebooks"></a>

For TVs, tablets and phones with Android 9 or newer.

### LG and Samsung TVs (preview)

The **Noonix TV Installer** finds your TV, walks you through the TV's developer mode with pictures and puts the app on
it. For webOS 4.0 and Tizen 4.0 or newer. Run it on a computer in the same network as the TV:

**[Windows](https://github.com/dzeliks/noonix-tv/releases/latest/download/Noonix-TV-Installer-windows.exe)** ·
**[macOS](https://github.com/dzeliks/noonix-tv/releases/latest/download/Noonix-TV-Installer-macos.zip)** ·
**[Linux](https://github.com/dzeliks/noonix-tv/releases/latest/download/Noonix-TV-Installer-linux-x64.AppImage)** ·
**[Linux on ARM](https://github.com/dzeliks/noonix-tv/releases/latest/download/Noonix-TV-Installer-linux-arm64.AppImage)**

It isn't signed by Microsoft or Apple. Windows: More info › Run anyway. macOS: open it once, then System Settings ›
Privacy & Security › Open Anyway.

**No computer?** A phone does it too. On Android, in [Termux](https://termux.dev):

```sh
pkg install -y --no-install-recommends python && curl -fL https://github.com/dzeliks/noonix-tv/releases/latest/download/noonix-tv-installer.pyz -o n.pyz && python3 n.pyz
```

On an iPhone or iPad, in [a-Shell mini](https://apps.apple.com/app/a-shell-mini/id1543537943), and in any other terminal
with Python 3.8 or newer:

```sh
python3 -c "import urllib.request,runpy; urllib.request.urlretrieve('https://github.com/dzeliks/noonix-tv/releases/latest/download/noonix-tv-installer.pyz','n.pyz'); runpy.run_path('n.pyz',run_name='__main__')"
```

**[Every step with pictures](tv/README.md#step-by-step)**, for the TV and the phone.

**Homebrew and other tools** ([how](tv/README.md#other-ways)): LG's Homebrew Channel, webOS Dev Manager, Apps2Samsung and
TizenBrew Installer take these files:

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-webos-preview.ipk"><img src="docs/badges/lg.svg" height="44" alt="Download for LG TVs"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-tizen-unsigned-preview.wgt"><img src="docs/badges/samsung.svg" height="44" alt="Download for Samsung TVs"></a>

### Browser

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v1.8.5/Noonix-TV-1.8.5-web.zip"><img src="docs/badges/browser.svg" height="44" alt="Download the browser version"></a>

The TV app as a page for any static https host. Or run it with Node.js: `cd tv && npm run web`
([more](tv/README.md#in-a-browser)).

Linux and Windows update themselves from Settings › About and only install updates signed by the project.
Every download is listed in the release's signed `SHA256SUMS` (minisign key
`RWTxrm/6vwTDc8vqK2CrSQ1YXbYOr8hE2Y6LBYJNkqZjWg0X5eC2l+59`).

## Features

- **Your own library first**: point it at your folders, on this device or a network share (SMB,
  WebDAV or FTP). Movies and shows are recognized by name, get posters, seasons and episodes from
  TMDB, and play straight from where they are.
- **A home screen for the couch**: your library, Up Next and Continue Watching (synced with Trakt
  if you like), popular and trending titles, and a full-screen preview of whatever is in focus.
- **Bring your own sources**: none come built in. Add Stremio addons or Noonix TV
  [extensions](docs/extensions.md) from an address or a file; each shows what it adds before you
  confirm. Torrents, direct links and usenet (with your own news server) all play.
- **The best source, picked for you**: your own files first, then releases in your audio and
  subtitle languages. What your setup can't play moves down or is filtered out, and your own
  release patterns sort the rest. The full list is one press away.
- **Quality that fits**: a built-in check of your internet and your device's playback recommends
  Light, Full HD, 4K or Maximum. When a video keeps buffering, Noonix TV says whether it's the
  network or the device and offers a lower quality for now. Low memory mode keeps phones and older
  PCs smooth.
- **Phones both ways**: held upright, iPhone and Android get a layout of their own with tabs at the
  bottom; on its side a phone looks like the TV. Leave the app during a video and it carries on in a
  small window.
- **Easy to set up**: a guided first run that works with just the remote, sensible defaults, and
  every setting open to fine-tuning and searchable.
- **A real player**: mpv with HDR, refresh rate matching, intro and credits skipping and a
  next-episode prompt. With [yt-dlp](https://github.com/yt-dlp/yt-dlp) installed (not included),
  Linux, Windows and macOS play trailers in it too.
- **Fixes in one step**: report a source as out of sync, wrong subtitles or a picture problem and
  Noonix TV finds a better one at the same spot, remembered for the next episodes.
- **Subtitles that just work**: your languages always on top, from the video itself and from
  every source at once (OpenSubtitles, Titlovi.com with your account, subtitle addons, or a file
  of your own). The first good match shows in a moment and a better one replaces it if it turns
  up. Set the size once or per show, fix the timing by ear, and treat Serbian, Croatian and
  Bosnian as one language if you like.
- **Any input**: remotes, PlayStation, Xbox and Nintendo controllers with matching button glyphs,
  mouse and keyboard, and touch, all remappable. Long keys and passwords can be typed on your
  phone instead (not yet on LG and Samsung).
- **For the whole household**: profiles, each with its own Trakt account and history, in English
  and Serbian.

## Platforms

|                                      | Linux | Windows | macOS | iPhone, iPad | Apple TV | Android | LG, Samsung |
|--------------------------------------|:-----:|:-------:|:-----:|:------------:|:--------:|:-------:|:-----------:|
| Videos on the device                 |   ✓   |    ✓    |   ✓   |    ✓ ¹       |    –     |    ✓    |      –      |
| Network shares (SMB, WebDAV, FTP)    |   ✓   |    ✓    |   ✓   |      ✓       |    ✓     |    ✓    |      ✓      |
| Stremio addons                       |   ✓   |    ✓    |   ✓   |      ✓       |    ✓     |    ✓    |      ✓      |
| Extensions (`.noonix`)               |   ✓   |    ✓    |   ✓   |      ✓       |  ✓ ²     |    ✓    |      –      |
| Torrents                             |   ✓   |    ✓    |   ✓   |      ✓       |    ✓     |    ✓    |      ✓      |
| Trakt, profiles, Up Next             |   ✓   |    ✓    |   ✓   |      ✓       |    ✓     |    ✓    |      ✓      |
| Subtitles online, skip intro         |   ✓   |    ✓    |   ✓   |      ✓       |    ✓     |    ✓    |      ✓      |
| "How's this one?" (fix, remember)    |   ✓   |    ✓    |   ✓   |      ✓       |    ✓     |    ✓    |      ✓      |
| HDR                                  |   ✓   |    –    |   ✓   |      ✓       |    ✓     |    –    |      ✓      |
| Refresh rate matching                |   ✓   |    ✓    |   ✓   |      –       |    –     |  TV ³   |      –      |
| Remappable controls                  |   ✓   |    ✓    |   ✓   |      ✓       |    ✓     |    ✓    |      –      |
| Low memory mode                      |   ✓   |    ✓    |   –   |      –       |    –     |    ✓    |      ✓      |
| Updates itself                       |   ✓   |    ✓    |   –   |      –       |    –     |    –    |      –      |

¹ the app's folder in the Files app · ² from an address · ³ on Android TV boxes.
The LG and Samsung app is a preview: it hasn't run on a real TV yet.

## Extensions

An extension is one small `.noonix` file that sets up Stremio addons, torrents and release
patterns in one step, to share a setup or move it to another device. The
[extension guide](docs/extensions.md) has the format, a worked example, how to make any addon rank
well, and how to write your own.

## Build from source

Linux: Qt 6.8+, libmpv, SDL3, wayland-protocols, CMake, Ninja and Rust:

```sh
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$HOME/.local"
cmake --build build && cmake --install build
```

Windows is cross-built on Linux with llvm-mingw in Docker:

```sh
docker build -t noonix-wincross tools/windows
docker run --rm -v "$PWD:/src:ro" -v "$PWD/build-win:/build" noonix-wincross \
    bash -c '/src/tools/windows/deps.sh /build/prefix && /src/tools/windows/build.sh /build/prefix /build/cmake /build/out'
```

macOS: `mac/build.sh` on a Mac with the command line tools and Rust. iPhone and iPad: `mac/ios.sh`
on a Mac with Xcode (`mac/ios.sh ipa` for an unsigned `.ipa`, `mac/ios.sh tv-ipa` for Apple TV, the
header lists the rest).

Android: the SDK and NDK, JDK 17, Rust's `aarch64-linux-android` target and Qt for Android with its
host Qt (`tools/android/qt-fetch.py` fetches both), then `tools/android/build.sh` (its header lists
the variables).

## Your responsibility

Noonix TV is only a player. It comes with no videos and no sources, and it doesn't host, index or
link to any. It plays the files on your computer and whatever addons or extensions you add
yourself; the people who run those answer for what they offer. Only watch, stream or download
videos you have the right to, and follow the law where you live. The app asks you to agree to the
[terms of use](TERMS.md) on its first run.

## License

Free software under the [GNU GPL v3.0 or later](LICENSE). Builds link GPL builds of mpv and
FFmpeg. Every bundled library is listed with its license in the app's `THIRD-PARTY.txt`.

The screenshots show the Blender open movies Sintel, Tears of Steel, Elephants Dream, Big Buck
Bunny, Caminandes, Cosmos Laundromat, Agent 327, Spring, Coffee Run, Sprite Fright, Charge and
Wing It!, © Blender Foundation |
[blender.org](https://www.blender.org), under [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)
or [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

<br>

<img src="qml/assets/credits/tmdb.svg" height="18" alt="TMDB">

This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by
TMDB. Watch history comes from [Trakt](https://trakt.tv), extra subtitles from
[OpenSubtitles.com](https://www.opensubtitles.com) and the OpenSubtitles addon run by Stremio, and
skip times from IntroDB. Addons use Stremio's addon format. Noonix TV isn't affiliated with any of
them or with Stremio. LG, webOS, Samsung, Tizen and the other platform names are trademarks of their
owners; Noonix TV isn't made or endorsed by them. Other names shown in the app, such as streaming
services, belong to their owners and only describe where a title is available.

Made with ❤️ by [aleksa.sh](https://aleksa.sh). Thanks for supporting!
