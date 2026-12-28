<img src="./assets/images/app-icon-all.png" width="96" alt="" />

# Lumen

Lumen is an application to view films on TV and Mobile. This application is unofficial and the administration of the rezka site has nothing to do with it!

## Features

- ⭐️ Full support for TV!
- ⭐️ Custom player!
- Account authorization
- Bookmarks
- Comments

And more!

##  Compatibility
Lumen requires Android 7.0 or above and it should work on any Android device:

- Mobile phones, Tablets
- Android TVs & Google TVs
- TV boxes running Android

## Roadmap

See [issues](https://github.com/falcofemoralis/lumen/issues)

## Screenshots

|Mobile|TV|
|:-------------------------:|:-------------------------:|
|<img src="https://github.com/user-attachments/assets/082d5657-3244-460c-9642-dd0b2cb2a226" width="50%" />|<img src="https://github.com/user-attachments/assets/6089da28-8cd7-4f14-97e4-ddc8ff279320" width="100%" />
|<img src="https://github.com/user-attachments/assets/1a9b52ca-754c-42b6-91f4-d0dafde4ee3a" width="50%" />|<img src="https://github.com/user-attachments/assets/10dd3f1a-2f18-4f78-b57a-0b42eea57b23" width="100%" />
|<img src="https://github.com/user-attachments/assets/c2a23cb6-7743-497c-8f6f-22aa8357b00c" width="50%" />|<img src="https://github.com/user-attachments/assets/8865a503-a599-4ab0-af34-013d99d4e00d" width="100%" />
|<img src="https://github.com/user-attachments/assets/2bc4e871-c674-4feb-a426-a664dfda13a7" width="50%" />|<img src="https://github.com/user-attachments/assets/d5022c20-3997-4f59-8040-03c7e031e47b" width="100%" />
|<img src="https://github.com/user-attachments/assets/02a4ba06-37f7-4a97-ac56-4b154c6cd85c" width="50%" />|<img src="https://github.com/user-attachments/assets/8e4de4c5-3802-463a-99d6-55b257e7c77f" width="100%" />
|<img src="https://github.com/user-attachments/assets/b4670fe4-a0dd-4c42-8346-a99887b04ca0" width="100%" />|<img src="https://github.com/user-attachments/assets/5e0928c1-7ea9-48ce-ac12-3ee584eb5218" width="100%" />
|<img src="https://github.com/user-attachments/assets/74c3462e-fdd4-49a2-a9b4-3655e6b3e239" width="50%" />|<img src="https://github.com/user-attachments/assets/200036d9-6ee6-4eb8-a275-7d02bb5b80c0" width="100%" />
|<img src="https://github.com/user-attachments/assets/d622d6e4-686c-47f0-8d9a-03c1ba73cb2a" width="50%" />|<img src="https://github.com/user-attachments/assets/2ba0f076-0a58-43cd-b97e-428ff0312677" width="100%" />

## Development

Lumen is written in [Flutter](https://flutter.dev); the player, the downloads and the Android TV integration are native (Kotlin, [Media3](https://github.com/androidx/media)).

You need the Flutter SDK, the Android SDK and Node.js (only for the scripts below, there is nothing to install):

|Command|What it does|
|---|---|
|`npm start`|Runs the app on the connected device|
|`npm run lint:check`, `npm test`|Checks the code, runs the tests|
|`npm run build`|Builds an APK for each architecture and a universal one|
|`npm run sign`|Signs them with `lumen.keystore` and puts them in `dist/`, see [.env.example](./.env.example)|

`tool/make_icons.py` makes the app's icons from `tool/icon`.

## License

[MIT](./LICENSE)
