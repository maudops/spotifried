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
5. Install the IPA with your sideloading app, which signs it for you. The app is `com.spotifried.app`, its own
   app beside Spotify. To put it over a build you already have under Spotify's id, build with `make release BUNDLE_ID=`.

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

Use a **private** copy of the repo, not a fork. A fork of a public repo is public, and anyone signed in to GitHub
can download a public repo's build results, so the workflow refuses to run in one.

1. Make a private copy: on GitHub, **+ → Import repository**, paste `https://github.com/maudops/spotifried`, name it,
   and choose **Private**.
2. Give it your decrypted Spotify 9.1.90 IPA, either:
   - in your copy, create a release with the tag `spotify-ipa` and attach the IPA to it; or
   - put the IPA somewhere with a direct download link and paste that link when you run the workflow.
3. In your copy: **Actions → Build IPA from your own Spotify IPA → Run workflow**. It takes about 10 minutes.
4. When the run finishes, download **Spotifried.ipa** from the run's **Artifacts** (kept 7 days), unzip it and
   sideload the IPA.

Builds on a private repo use your account's free Actions minutes and 500 MB of storage. If a run fails with "Artifact
storage quota has been hit", delete old artifacts in your copy (Actions → a past run → Artifacts) and try again later.

## After installing

Spotifried's settings are the **Spotifried settings** row in Spotify's side menu (tap your profile picture).
**Appearance** picks the look (Liquid Glass or Classic), and the theme card picks a theme (Pod, Amp '97, Terminal, Lucid, Apple Music...). Most switches apply after
Spotify restarts.

Licensed under the PolyForm license in `LICENSE`.
