# Quantum Intercom: walkie-talkie and video intercom over Wi-Fi

Phones, tablets and Windows PCs on the same Wi-Fi (or one phone's hotspot) find each other by themselves and talk: push to talk on a channel, or a voice or video call to one person. No internet, no account and no server. Sound and video go straight between the devices.

**Website:** [docs/](docs/index.html), for https://quantum-billing-company.github.io/intercom/ · [Privacy policy](docs/privacy.html)

**Languages:** English and العربية (right-to-left).

## Features

- **Push to talk:** hold the big button, a volume key (Android) or the space bar (Windows) and everyone on your channel hears you. 16 channels, who is talking now, open mic for hands-free talk, and a short beep when someone starts and stops.
- **Voice and video calls** to anyone on the list: mute, speaker, camera on and off, front and back camera, standard or HD video. Voice calls can be answered automatically, like an intercom on the wall.
- **Echo cancellation**, noise suppression and automatic volume (WebRTC's audio processing, plus the phone's hardware echo canceller on Android), each one in Settings.
- **Name and profile picture:** taken with the camera or chosen from the gallery, shown on every other device.
- **Automatic discovery** on the local network, and adding a device by its address where the network blocks broadcasts.
- **Running in the background** (Android): a foreground service keeps the channel and calls working with the screen off; incoming calls ring with the ringtone and a full-screen notification. A shortcut opens the battery settings.
- **Easy setup:** one screen with your name and an optional photo.

## How it works

| Part | How |
| --- | --- |
| Discovery | Each device broadcasts a small JSON beacon on UDP port **47821** every 2 seconds (`lib/net/discovery.dart`). Android holds a Wi-Fi multicast lock so it receives them. |
| Signalling | Each device runs an HTTP server on TCP port **47820** (or the next free one): `/hello`, `/avatar` and a WebSocket at `/ws` that carries call offers, answers and ICE candidates (`lib/net/signal.dart`). |
| Media | WebRTC through [flutter_webrtc](https://pub.dev/packages/flutter_webrtc), with no STUN or TURN servers: only the devices' own addresses (`lib/engine/rtc.dart`). Encrypted with DTLS-SRTP. |
| Channel | Every device on a channel keeps an audio connection to every other one; the microphone track is switched on only while talking (`lib/engine/talk.dart`). Of each pair, the device with the smaller id makes the offer. A channel works best with up to about eight people. |
| Calls | One call at a time; the channel pauses during a call (`lib/engine/calls.dart`). |
| Android | `MainActivity.kt` (multicast lock, volume keys, beeps, ringing) and `IntercomService.kt` (foreground service with a wake lock and a Wi-Fi lock). |

Settings and the picture are in `settings.json` and `avatar.jpg` in the app's data folder (on Windows `%APPDATA%\QuantumIntercom`, which installs and updates never touch).

## Builds

No local Flutter install is needed: GitHub Actions runs `flutter create` for the standard platform files and keeps the ones committed here.

- **Android** (`.github/workflows/android.yml`): APK and app bundle. Signed with the upload key when the `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD`, `ANDROID_KEY_ALIAS` secrets are set, otherwise with debug keys. With `GOOGLE_PLAY_JSON_KEY` set, a `v*` tag (or a manual run with "publish") sends it to Google Play.
- **Windows** (`.github/workflows/windows.yml`): the app, a zip and the Inno Setup installer (`installer/quantum-intercom.iss`), with a test that upgrading and uninstalling keep the data. A `v*` tag attaches them to a GitHub release, which the app's own update check finds.
- **Tests** (`.github/workflows/tests.yml`): beacons, the signalling server over a real local WebSocket, settings, the updater, and every screen in English and Arabic.
- **Screenshots** (`.github/workflows/screenshots.yml`, run by hand): an Android emulator runs `integration_test/store_screens_test.dart` in both languages and commits the pictures to `docs/screenshots` and `store/play`.

Locally: `flutter create --org com.quantumbilling --project-name quantum_intercom --platforms android,windows .` then `flutter run`.

On Windows, allow the app on private networks when the firewall asks, or other devices can't reach it.

## Licence

[PolyForm Shield 1.0.0](LICENSE): free to use, including at work; not to be sold or used to build a competing product. © 2026 Quantum Billing, LLC.

Need billing, accounting or a POS? See [Quantum Billing](https://www.quantum-billing.com/en), from the same team.
