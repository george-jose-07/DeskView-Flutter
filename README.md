# DeskView

**A remote desktop companion for your phone.** DeskView lets you monitor and control your laptop from an Android device: see live system stats, view and control the screen, and browse shared folders, all over a direct peer-to-peer WebRTC connection.

> This repository is the **mobile app** (Flutter). It talks to a separate **DeskView app that runs on the laptop**, which is not part of this repo.

---

## Features

### Device list
- Live list of every laptop linked to your account, updated in real time via Cloud Firestore
- Online / offline status and remote-access on / off badges
- OS, GPU and RAM details at a glance
- Laptops that are online are sorted first

### System dashboard
- **System tab:** live CPU, GPU and memory charts, uptime, per-core usage, drive usage, battery level, GPU details (temperature, power, clocks, fan, VRAM, throttling) and the top processes by CPU and RAM
- **Network tab:** Wi-Fi connection details, router and internet ping, link speed, live upload/download traffic, nearby network scan, connection quality check (latency, jitter, packet loss, DNS) and signal details
- **About tab**
- Summary header with at-a-glance stats

### Remote screen
- Live view of the laptop screen, streamed as JPEG frames over a WebRTC data channel
- Touch controls: tap to click, long-press to right-click, one finger to move the cursor, two fingers to scroll
- **Drag mode** to hold the left mouse button and drag
- On-screen keyboard panel: type text, special keys (Enter, Esc, Tab, arrows…) and shortcuts (Copy, Paste, Cut, Select all, Undo, Alt+Tab, Win)
- Quality presets: Auto, Low, Medium, High, Ultra
- Picture fit modes (Fit, Fill, Stretch), remembered per laptop screen
- Multi-monitor support, including an "All screens" view
- Landscape / full-screen view
- **View only** mode, which can also be locked from the laptop
- Live FPS, frame size and resolution readout

### Shared folders
- Browse the folders the laptop chooses to share
- Download files to the phone, or open them directly
- Upload files from the phone into a shared folder
- Progress indicator and automatic recovery after a dropped connection

### Account and settings
- Email / password sign-up and login with Firebase Authentication
- Account screen for editing profile details
- Custom name for the phone, shown on the laptop when it connects
- Multiple themes (including Light and Midnight) plus an **Auto** mode that follows the system setting
- Log out

### Connection handling
- Automatic retries with backoff (up to 5 attempts), then a manual **Reconnect** button
- Connection-lost overlay that restores the previous state once the link returns
- Timeouts and clear error messages when the laptop is off or not responding

---

## How it works

```
 ┌──────────────┐    offer / answer (signaling)    ┌─────────────────┐
 │  DeskView    │ ───────────────────────────────▶ │  Cloud Firestore │
 │  phone app   │ ◀─────────────────────────────── │  (calls/{id})    │
 └──────┬───────┘                                  └────────▲────────┘
        │                                                   │
        │          WebRTC peer-to-peer data channels        │
        │   stats · screen · control · files · info         │
        ▼                                                   │
 ┌──────────────────────────────────────────────────────────┴──┐
 │            DeskView app running on the laptop              │
 └─────────────────────────────────────────────────────────────┘
```

1. The phone signs in with **Firebase Auth** and reads its laptops from the `devices` collection (filtered by `owner_uid`).
2. When you open a laptop, the phone creates a WebRTC offer and writes it to `calls/{deviceId}` in **Firestore**, together with a Firebase ID token and a unique session ID. The laptop verifies the token before answering.
3. Once the answer arrives, a direct **WebRTC** connection is established (STUN: `stun.l.google.com:19302`). Firestore is used only for signaling.
4. Everything else flows over named data channels on that connection:

| Channel   | Purpose                                              |
|-----------|------------------------------------------------------|
| `stats`   | Live system statistics (JSON)                        |
| `screen`  | JPEG frames and screen info (monitors, quality)      |
| `control` | Mouse, keyboard, scroll, quality and monitor commands |
| `files`   | Folder listing, downloads and uploads                |
| info      | Wi-Fi details, scans and quality checks              |

---

## Tech stack

- **Flutter** (Dart SDK `^3.11.4`), Material Design
- **Firebase:** `firebase_core`, `firebase_auth`, `cloud_firestore`
- **WebRTC:** `flutter_webrtc`
- **Files:** `file_picker`, `path_provider`, `open_filex`
- **Storage and device info:** `shared_preferences`, `device_info_plus`
- **UI:** `flutter_animate`, custom *Saira* font, `flutter_launcher_icons`

---

## Project structure

```
lib/
├── main.dart               # App entry point, auth gate
├── app_theme.dart          # Palettes and theme controller
├── ui.dart                 # Shared widgets (charts, panels, skeletons)
├── logo.dart               # DeskView logo
│
├── login_screen.dart       # Login
├── signup_screen.dart      # Sign-up
├── account_screen.dart     # Account details
├── settings_screen.dart    # Phone name, theme, log out
│
├── devices_screen.dart     # List of your laptops
├── dashboard_screen.dart   # Stats dashboard (System / Network / About)
├── system_tab.dart
├── network_tab.dart
├── about_tab.dart
├── summary_header.dart
│
├── screen_webrtc.dart      # Remote screen view and control
├── files_screen.dart       # Shared folder browser, upload / download
│
├── rtc_service.dart        # WebRTC connection, signaling, retries
├── info_client.dart        # Request/response channel for Wi-Fi info
├── link_watch.dart         # Detects dropped connections (LinkGuard)
├── connecting_screen.dart  # Connecting / timeout / error views
├── desk_loader.dart        # Loading animations
├── phone_name.dart         # Name of this phone
└── phone_registry.dart     # Registers this phone in Firebase
```

---

## Getting started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) with Dart `3.11.4` or newer
- Android Studio or the Android SDK, and an Android device or emulator
- A **Firebase project** with:
  - Authentication (Email/Password) enabled
  - Cloud Firestore enabled
- The **DeskView app installed on your laptop**, signed in with the same account

### Installation

```bash
# Clone the repository
git clone https://github.com/george-jose-07/DeskView-Flutter.git
cd DeskView-Flutter

# Install dependencies
flutter pub get

# Run on a connected device or emulator
flutter run
```

### Firebase configuration

The repository includes an `android/app/google-services.json`. To use **your own** Firebase project instead:

1. Create a project in the [Firebase console](https://console.firebase.google.com/) and add an Android app with this project's package name.
2. Replace `android/app/google-services.json` with the file you download.
3. Enable **Email/Password** sign-in and create a **Cloud Firestore** database.
4. Set Firestore security rules so users can only access their own devices (documents in `devices` carry an `owner_uid` field).

> **Security note:** Firebase client config files are not secret on their own, but make sure your Firestore security rules are locked down. Consider removing `google-services.json` from version control if you do not want it public.

### Build a release APK

```bash
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

### Regenerate launcher icons

```bash
dart run flutter_launcher_icons
```

---

## Usage

1. Install and sign in to DeskView on your laptop, and turn **remote access** on.
2. Open the app on your phone and sign in with the same account.
3. Your laptop appears under **Your devices**. Tap it to connect.
4. Use the dashboard tabs to monitor the laptop, then tap **View screen** to control it or **Shared folders** to transfer files.

**Tips**
- Use **Drag mode** for selecting text or moving windows.
- Switch to **View only** if you just want to watch without risking accidental input.
- Pick **Low** quality on a slow connection, or **Auto** to let the app adapt.
- Name your phone under *Settings → Device name* so you can tell phones apart on the laptop.

---

## Platform support

Currently set up for **Android**. Only the `android` platform folder is present in the repository.

---

## Roadmap ideas

- iOS support
- Audio streaming
- Clipboard sync
- Relay (TURN) server support for restrictive networks

---

## Contributing

Contributions, issues and feature requests are welcome. Please open an issue to discuss larger changes before submitting a pull request.

## License

No license has been specified yet. Add a `LICENSE` file to state how others may use this project.

## Author

**George Jose** · [@george-jose-07](https://github.com/george-jose-07)
