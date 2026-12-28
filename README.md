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
  <img src="https://github.com/user-attachments/assets/145a7cdc-f250-47a4-adec-87db96b6ddab" alt="Home screen on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/f7e5603a-7fb4-48a5-a089-c5887035758d" alt="Film page on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/e8c0cf2b-d04a-45a9-91a7-ff3e575530e0" alt="Player on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/f7117afb-4946-44b3-b7c6-9a7b022ebf5a" alt="Search on TV" width="49%" />
</p>

### Phone

<p align="center">
  <img src="https://github.com/user-attachments/assets/75c92984-4d83-4bcb-bf09-f398937be6e7" alt="Home screen on a phone" width="24%" />
  <img src="https://github.com/user-attachments/assets/237568e7-6e6f-4a95-9856-493c5d32dbd5" alt="Film page on a phone" width="24%" />
  <img src="https://github.com/user-attachments/assets/bdfc0d87-5d3f-494e-be7c-970a67f10354" alt="Choosing an episode on a phone" width="24%" />
  <img src="https://github.com/user-attachments/assets/fc477276-38bc-4cd1-80bb-76f71631b08c" alt="Watch history on a phone" width="24%" />
</p>

<details>
<summary>More screenshots</summary>

<p align="center">
  <img src="https://github.com/user-attachments/assets/c7774bf1-05a7-44fb-be27-d67acfdfe1b1" alt="Cast on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/db6aca97-5653-4bf0-8568-e13910179fd5" alt="Comments on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/1847af7d-0431-4ea2-a0bc-b6d13afc701b" alt="Choosing an episode on TV" width="49%" />
  <img src="https://github.com/user-attachments/assets/c054123f-5d57-48bd-89ae-73dc43020920" alt="Watch history on TV" width="49%" />
</p>

<p align="center">
  <img src="https://github.com/user-attachments/assets/cf9514b8-0564-4589-99fc-24d30244d97a" alt="Cast and episode schedule on a phone" width="24%" />
  <img src="ttps://github.com/user-attachments/assets/b8030c66-6d65-43c3-a288-94018d22b675" alt="Comments on a phone" width="24%" />
  <img src="https://github.com/user-attachments/assets/2e37d58d-4344-4459-b981-ed913c5bfb09" alt="Search on a phone" width="24%" />
</p>

<p align="center">
  <img src="https://github.com/user-attachments/assets/3a9fe80b-3835-4387-b4d2-1d453e47a476" alt="Player on a phone" width="60%" />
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
