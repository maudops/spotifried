# Spotifried

Personal fork of [Taurus](https://gitlab.com/taurustweak/taurus): a no-jailbreak Theos tweak that
rebuilds Spotify for iOS in Liquid Glass. Built against **Spotify 9.1.90**.

No IPA is published here: it would carry Spotify's app. You build Spotifried yourself on top of your own
decrypted Spotify IPA, on a Mac or with GitHub Actions.

## What you need

- **A decrypted Spotify IPA**, version 9.1.90 (other versions may build, but the hooks are proven against
  9.1.90). Decrypt it from your own device; this repo does not provide one.
- **iOS 16.1 or newer** on the phone. The redesigned look (Liquid Glass) needs **iOS 26**; below that you get
  Spotify's own screens with the mod's tweaks.
- A way to sideload: a free Apple ID (apps expire after 7 days), a paid developer account, or a sideloading app
  such as SideStore, Sideloadly or FlareStore.

## Build on a Mac

1. Install the tools:
   ```sh
   brew install make ldid dpkg uv
   uv tool install --with pillow 'cyan @ git+https://github.com/asdfzxcvbn/pyzule-rw'
   git clone --recursive https://github.com/theos/theos ~/theos
   ```
2. Get an **iPhoneOS 26 or newer SDK**, one of:
   - Xcode 26 or newer, selected with `sudo xcode-select -s /Applications/Xcode.app`;
   - or, with only the Command Line Tools (`xcode-select --install`), an `iPhoneOS26.x.sdk` folder copied into
     `~/theos/sdks/`. Such a build has no alternate app icons and uses the prebuilt Live Activity.
3. Clone this repo and put your IPA in `ipa/`:
   ```sh
   git clone https://github.com/maudops/spotifried && cd spotifried
   mkdir -p ipa && cp /path/to/Spotify-9.1.90-decrypted.ipa ipa/
   ```
4. Build:
   ```sh
   make release
   ```
   This takes a few minutes and writes an unsigned `out/Spotifried-<version>.ipa`. `make release IPA=/path/to.ipa`
   picks another IPA; `SG_JOBS=4 make release` caps the parallel jobs.
5. Install the IPA with your sideloading app, which signs it for you.

### Sign and install over USB from the Mac (optional)

`make install` builds, signs and installs on a phone plugged in by USB (unlocked, this Mac trusted, Spotify closed).

```sh
brew install ideviceinstaller
cp .signing.env.example .signing.env
```

Then fill in `.signing.env`, either:

- **free Apple ID:** `SIGN_APPLE_ID=1`. Download `plumesign-macos-universal` from
  [Impactor's releases](https://github.com/claration/impactor/releases), rename it to `plumesign`, `chmod +x` it,
  put it in `~/.local/bin`, and sign in once with `plumesign account login --email <your Apple ID>`;
- **certificate:** `SIGN_P12`, `SIGN_P12_PASSWORD` and `SIGN_PROFILE` (a .mobileprovision), plus
  `brew install zsign`.

On first launch, trust your Apple ID on the phone (Settings → General → VPN & Device Management) and turn on
Developer Mode (Settings → Privacy & Security) if iOS asks for it.

## Build with GitHub Actions (no Mac)

1. Fork this repo.
2. Put your decrypted IPA somewhere with a direct download link that you control.
3. In your fork: **Actions → Build IPA from your own Spotify IPA → Run workflow**, paste the link, and keep
   **Where to put the result** on `artifacts`.
4. When the run finishes, download the IPA from the run's **Artifacts** and sideload it.

The link is hidden in the run's log. Keep your fork private if the link should stay yours.

## After installing

Spotifried's settings are the **Spotifried settings** row in Spotify's side menu (tap your profile picture).
**Appearance** picks the look (Liquid Glass or Classic), and the theme card picks a theme (Pod, Amp '97, Terminal, Lucid, Apple Music...). Most switches apply after
Spotify restarts.

Licensed under the PolyForm license in `LICENSE`.
