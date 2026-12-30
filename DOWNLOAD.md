# Download Noonix TV

[Linux](#linux) · [Windows](#windows) · [macOS](#macos) · [iPhone and iPad](#iphone-and-ipad) · [Apple TV](#apple-tv) ·
[Android](#android) · [LG and Samsung TVs](#lg-and-samsung-tvs-preview) · [Browser](#browser)

The buttons download the files of the [latest release](https://github.com/dzeliks/noonix-tv/releases/latest).

## Linux

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-x86_64.AppImage"><img src="docs/badges/linux.svg" height="44" alt="Download the AppImage"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-aarch64.AppImage"><img src="docs/badges/linux-arm.svg" height="44" alt="Download the AppImage for ARM"></a>

For Ubuntu 22.04, Debian 12, Fedora 36 or newer; on ARM, Ubuntu 24.04, Debian 13 or newer. `chmod +x` it and run it.

## Windows

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-windows-x64-setup.exe"><img src="docs/badges/windows.svg" height="44" alt="Download the Windows setup"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-windows-x64.zip"><img src="docs/badges/windows-zip.svg" height="44" alt="Download the portable Windows version"></a>

For Windows 10 and 11. The setup installs per user without admin rights, the portable version runs without installing.

## macOS

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/noonix-tv-2.0.0-macos-arm64.zip"><img src="docs/badges/macos-arm.svg" height="44" alt="Download for a Mac with Apple silicon"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/noonix-tv-2.0.0-macos-x86_64.zip"><img src="docs/badges/macos-intel.svg" height="44" alt="Download for an Intel Mac"></a>

For macOS 14 or newer. Not notarised yet: on the first launch click Done, then System Settings › Privacy & Security ›
Open Anyway.

## iPhone and iPad

<a href="https://altstore.io"><img src="docs/badges/altstore.svg" height="44" alt="Get AltStore"></a>
<a href="https://sidestore.io"><img src="docs/badges/sidestore.svg" height="44" alt="Get SideStore"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-ios.ipa"><img src="docs/badges/ipa.svg" height="44" alt="Download the .ipa for iPhone and iPad"></a>

For iOS and iPadOS 17 or newer. **AltStore** and **SideStore** install the app and offer every new version. Add this
source in either one:

```
https://github.com/dzeliks/noonix-tv/releases/latest/download/altstore-source.json
```

**On its own**, the `.ipa` is unsigned: install it with a sideloading tool such as Sideloadly.

## Apple TV

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-tvos.ipa"><img src="docs/badges/ipa.svg" height="44" alt="Download the .ipa for Apple TV"></a>

For tvOS 26 or newer. Unsigned: install it with a sideloading tool such as Sideloadly.

## Android

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-android-arm64.apk"><img src="docs/badges/android.svg" height="44" alt="Download the .apk for most Android devices"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-android-armv7.apk"><img src="docs/badges/android-32.svg" height="44" alt="Download the .apk for 32-bit TV boxes"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-android-x86_64.apk"><img src="docs/badges/android-x86.svg" height="44" alt="Download the .apk for Chromebooks"></a>

For TVs, tablets and phones with Android 9 or newer.

## LG and Samsung TVs (preview)

The **Noonix TV Installer** finds your TV, walks you through the TV's developer mode with pictures and puts the app on
it. For webOS 4.0 and Tizen 4.0 or newer. Run it on a computer in the same network as the TV:

**[Windows](https://github.com/dzeliks/noonix-tv/releases/latest/download/Noonix-TV-Installer-windows.exe)** ·
**[macOS](https://github.com/dzeliks/noonix-tv/releases/latest/download/Noonix-TV-Installer-macos.zip)** ·
**[Linux](https://github.com/dzeliks/noonix-tv/releases/latest/download/Noonix-TV-Installer-linux-x64.AppImage)** ·
**[Linux on ARM](https://github.com/dzeliks/noonix-tv/releases/latest/download/Noonix-TV-Installer-linux-arm64.AppImage)**

It isn't signed by Microsoft or Apple. Windows: More info › Run anyway. macOS: open it once, then System Settings ›
Privacy & Security › Open Anyway.

**No computer?** A phone does it too. Paste this line into [a-Shell mini](https://apps.apple.com/app/a-shell-mini/id1543537943)
(iPhone, iPad) or [Termux](https://termux.dev) (Android). The installer opens as a page, and `noonix-tv` opens it again later:

```sh
curl -fsSL https://raw.githubusercontent.com/dzeliks/noonix-tv/main/installer/phone.sh | sh
```

**[Every step with pictures](tv/README.md#step-by-step)**, for the TV and the phone.

**Homebrew and other tools** ([how](tv/README.md#other-ways)): LG's Homebrew Channel, webOS Dev Manager, Apps2Samsung and
TizenBrew Installer take these files:

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-webos-preview.ipk"><img src="docs/badges/lg.svg" height="44" alt="Download for LG TVs"></a>
<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-tizen-unsigned-preview.wgt"><img src="docs/badges/samsung.svg" height="44" alt="Download for Samsung TVs"></a>

## Browser

<a href="https://github.com/dzeliks/noonix-tv/releases/download/v2.0.0/Noonix-TV-2.0.0-web.zip"><img src="docs/badges/browser.svg" height="44" alt="Download the browser version"></a>

The TV app as a page for any static https host. Or run it with Node.js: `cd tv && npm run web`
([more](tv/README.md#in-a-browser)).

Linux and Windows update themselves from Settings › About and only install updates signed by the project.
Every download is listed in the release's signed `SHA256SUMS` (minisign key
`RWTxrm/6vwTDc8vqK2CrSQ1YXbYOr8hE2Y6LBYJNkqZjWg0X5eC2l+59`).
