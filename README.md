<div align="center">

<img src="./tool/icon/banner_640x360.png" width="640" alt="Lumen" />

**Watch films and series on your TV and phone**

[![Release](https://img.shields.io/github/v/release/falcofemoralis/lumen)](https://github.com/falcofemoralis/lumen/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/falcofemoralis/lumen/total)](https://github.com/falcofemoralis/lumen/releases)
[![License](https://img.shields.io/github/license/falcofemoralis/lumen)](./LICENSE)

[Download](https://github.com/falcofemoralis/lumen/releases/latest) · [Telegram](https://t.me/lumen_app) · [Report a problem](https://github.com/falcofemoralis/lumen/issues)

</div>

Lumen is a free, open source Android client for the Rezka site, with separate interfaces for TV remotes and touch screens.

> [!NOTE]
> Lumen is an unofficial app. The administration of the Rezka site has nothing to do with it.

## Screenshots

### TV

<p align="center">
  <img src="https://github.com/user-attachments/assets/6089da28-8cd7-4f14-97e4-ddc8ff279320" alt="Home screen on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/10dd3f1a-2f18-4f78-b57a-0b42eea57b23" alt="Film page on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/5e0928c1-7ea9-48ce-ac12-3ee584eb5218" alt="Player on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/200036d9-6ee6-4eb8-a275-7d02bb5b80c0" alt="Search on TV" width="49%" />
</p>

### Phone

<p align="center">
  <img src="https://github.com/user-attachments/assets/082d5657-3244-460c-9642-dd0b2cb2a226" alt="Home screen on a phone" width="24%" />
  <img src="https://github.com/user-attachments/assets/1a9b52ca-754c-42b6-91f4-d0dafde4ee3a" alt="Film page on a phone" width="24%" />
  <img src="https://github.com/user-attachments/assets/02a4ba06-37f7-4a97-ac56-4b154c6cd85c" alt="Choosing an episode on a phone" width="24%" />
  <img src="https://github.com/user-attachments/assets/d622d6e4-686c-47f0-8d9a-03c1ba73cb2a" alt="Watch history on a phone" width="24%" />
</p>

<details>
<summary>More screenshots</summary>

<p align="center">
  <img src="https://github.com/user-attachments/assets/8865a503-a599-4ab0-af34-013d99d4e00d" alt="Cast on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/d5022c20-3997-4f59-8040-03c7e031e47b" alt="Comments on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/8e4de4c5-3802-463a-99d6-55b257e7c77f" alt="Choosing an episode on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/2ba0f076-0a58-43cd-b97e-428ff0312677" alt="Watch history on TV" width="49%" />
</p>

<p align="center">
  <img src="https://github.com/user-attachments/assets/c2a23cb6-7743-497c-8f6f-22aa8357b00c" alt="Cast and episode schedule on a phone" width="24%" />
  <img src="https://github.com/user-attachments/assets/2bc4e871-c674-4feb-a426-a664dfda13a7" alt="Comments on a phone" width="24%" />
  <img src="https://github.com/user-attachments/assets/74c3462e-fdd4-49a2-a9b4-3655e6b3e239" alt="Search on a phone" width="24%" />
</p>

<p align="center">
  <img src="https://github.com/user-attachments/assets/b4670fe4-a0dd-4c42-8346-a99887b04ca0" alt="Player on a phone" width="60%" />
</p>

</details>

## Features

**Library**

- Watch history, bookmarks, comments and ratings with your Rezka account
- Local mode: history and bookmarks without signing in
- Updates for the series you watch
- Downloads for watching offline

**Player**

- Choice of voice, quality, speed and subtitles, with adjustable subtitle style
- Preview frames while seeking
- Automatic next episode and saved position
- Volume normalization
- Picture in picture, plus volume and brightness gestures on phones

**TV**

- Full control with a remote or a mouse
- Recommendations on the Android TV home screen and results in the system search
- Auto frame rate

**Customization**

- Light and dark themes, accent colors
- Navigation tabs in the order you want
- Export and import of settings
- English, Russian, Ukrainian and Spanish

Some features are turned off by default. You can enable them in the settings.

## Installation

Lumen requires **Android 7.0 or later** and runs on phones, tablets, Android TV, Google TV and TV boxes with regular Android.

Download an APK from the [latest release](https://github.com/falcofemoralis/lumen/releases/latest) and open it on your device:

| APK | Devices |
|---|---|
| `universal` | All supported devices. Choose this one if you are not sure |
| `arm64-v8a` | Most modern phones and TVs |
| `armeabi-v7a` | Older phones, many TVs and TV boxes |
| `x86_64` | Emulators and rare Intel devices |

Lumen checks for new versions itself and picks the right APK when updating.

## Development

Lumen is written in [Flutter](https://flutter.dev). The player, the downloads and the Android TV integration are native: Kotlin and [Media3](https://github.com/androidx/media).

You need the Flutter SDK with Dart 3.14 or later, the Android SDK, and Node.js 20 or later. Node.js only runs the scripts below, so there is no `npm install` step.

```bash
git clone https://github.com/falcofemoralis/lumen.git
cd lumen
npm start
```

| Command | What it does |
|---|---|
| `npm start` | Runs the app on the connected device |
| `npm run lint:check` | Checks the code |
| `npm test` | Runs the tests |
| `npm run build` | Builds an APK for each architecture and a universal one |
| `npm run sign` | Signs the APKs with `lumen.keystore` and puts them in `dist/`, see [.env.example](./.env.example) |

- Interface texts are in [`assets/i18n`](./assets/i18n), one file per language. Please update all of them together.
- `python tool/make_icons.py` makes the app icons and the TV banner from [`tool/icon`](./tool/icon).

## Contributing

Bug reports, ideas and pull requests are welcome. Planned work and known problems are in the [issues](https://github.com/falcofemoralis/lumen/issues).

## License

[MIT](./LICENSE)
