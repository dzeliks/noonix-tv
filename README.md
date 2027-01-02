<p align="center">
  <img src="dist/noonix-tv.svg" width="160" alt="Noonix TV">
</p>

<h1 align="center">Noonix TV</h1>

<p align="center">
  A media player for TVs, computers and phones. Play your own movies and shows and the sources you add, with a remote,
  a controller, a mouse or a touch screen.
</p>

<p align="center">
  <a href="https://github.com/dzeliks/noonix-tv/actions/workflows/ci.yml"><img src="https://github.com/dzeliks/noonix-tv/actions/workflows/ci.yml/badge.svg" alt="ci"></a>
  <a href="DOWNLOAD.md"><img src="https://img.shields.io/badge/download-latest-F0559F" alt="download"></a>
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

**[Get Noonix TV for your device](DOWNLOAD.md)**: Linux, Windows, macOS, iPhone, iPad, Apple TV, Android, LG and Samsung
TVs (preview) and the browser.

## Features

- **Your own library**: add folders from the device or a network share (SMB, WebDAV or FTP). Movies
  and shows are recognized by name and get posters, seasons and episodes from TMDB.
- **Your own sources**: none come built in. Add Stremio addons or Noonix TV
  [extensions](docs/extensions.md) from an address or a file, and see what each one adds before you
  confirm. Torrents, direct links and usenet (with your own news server) all play.
- **Home screen**: Up Next, Continue Watching, your library, and what's popular on Netflix, Max,
  Disney+ and Apple TV. While nothing is selected, it goes through popular movies and shows.
- **Automatic source picking**: your own files first, then releases in your languages that your
  device can play. You can open the full list, or sort it with your own release patterns.
- **Subtitles**: from the video, OpenSubtitles, Titlovi.com, your subtitle addons or a file. Ones
  next to the video, on a disk or a network share, go first. Your languages are on top, and you can
  fix the timing by ear. Serbian, Croatian and Bosnian can count as one language.
- **Player**: mpv with HDR, refresh rate matching, skip intro and credits, and a next episode
  prompt.
- **Fix a bad source while watching**: say that it's out of sync, has the wrong subtitles or a
  picture problem, and Noonix TV finds another one at the same spot. It remembers that for the next
  episodes.
- **Picture quality**: a check of your internet and device recommends a setting. If a video keeps
  buffering, you see whether it's the network or the device and can lower the quality for now.
- **Phones and tablets**: an upright layout for phones, the TV layout when turned sideways, and a
  small window that keeps playing when you leave the app.
- **Remotes and controllers**: PlayStation, Xbox and Nintendo controllers show their own buttons,
  and you can change what each button does. Everything also works with a keyboard, mouse or touch.
- **Themes**: 14 to choose from, plain or with a gradient, and a true black one for OLED screens. On a phone
  or an iPad the app icon can match.
- **Profiles**: each with its own history and Trakt account, which keeps your devices in sync.
- **Setup**: a short guided first run that works with just the remote. On a TV you can type long
  keys and passwords on your phone (not yet on LG and Samsung). Settings have a search.

The app is in English and Serbian.

## Platforms

These work on every platform: network shares, Stremio addons, torrents, Trakt, profiles, online
subtitles, skip intro, fixing a source while watching, and HDR on a screen that supports it. The
rest depends on the device:

|                          | Linux | Windows | macOS | iPhone, iPad | Apple TV | Android | LG, Samsung |
|--------------------------|:-----:|:-------:|:-----:|:------------:|:--------:|:-------:|:-----------:|
| Videos on the device     |   ✓   |    ✓    |   ✓   |     ✓ ¹      |    –     |    ✓    |      –      |
| Extensions (`.noonix`)   |   ✓   |    ✓    |   ✓   |      ✓       |   ✓ ²    |    ✓    |     ✓ ²     |
| Usenet                   |   ✓   |    ✓    |   ✓   |      ✓       |    ✓     |    ✓    |      –      |
| Trailers in the app      |  ✓ ³  |   ✓ ³   |   ✓   |      ✓       |    –     |    ✓    |      ✓      |
| Refresh rate matching    |   ✓   |    ✓    |   ✓   |      –       |    ✓     |   ✓ ⁴   |      –      |
| Small window             |   –   |    –    |   –   |      ✓       |    –     |    ✓    |      –      |
| Changing the controls    |   ✓   |    ✓    |   ✓   |      ✓       |    ✓     |    ✓    |      –      |
| Low memory mode          |   ✓   |    ✓    |   –   |      –       |    –     |    ✓    |      ✓      |
| Updates itself           |   ✓   |    ✓    |   –   |      –       |    –     |    –    |      –      |

¹ the app's folder in the Files app · ² from an address · ³ with
[yt-dlp](https://github.com/yt-dlp/yt-dlp) installed (not included) · ⁴ on Android TV boxes.
The LG and Samsung app is a preview: it has run on one real LG TV and on no Samsung one yet.

## Extensions

An extension is one small `.noonix` file that sets up Stremio addons, torrents and release
patterns in one step. Use it to share a setup or move it to another device. The
[extension guide](docs/extensions.md) explains the format and how to write your own.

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
