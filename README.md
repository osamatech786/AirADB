# AirADB

A lightweight, standalone Windows desktop command center for **ADB** and **scrcpy** with single click Wireless ADB, multi device control, and screen off mirroring.

![AirADB Preview](docs/preview.png)

## Features

* **Multi Device Grid**: View connected devices with model, Android version, battery, connection status (`Online`, `Offline`, `Unauthorized`), and live mirror status.
* **View / Stop Screen Toggle**: Start or stop `scrcpy` mirroring with quality presets (`1080p`, `720p`, `480p`).
* **Phone Screen Off**: Mirror and control your phone on your laptop while turning off the physical phone display to save battery.
* **Link Wi-Fi**: Switch USB connected devices to Wireless ADB (port `5555`) so you can unplug the cable.
* **Stay Awake** & **Always on Top**: Persistent toggles saved in `app/settings.json`.
* **Unlock Screen & Set Lock**: Configure **Swipe**, **PIN**, or **Pattern** unlock in the **Set Lock** dialog (1080p lock screen coordinates for Swipe/Pattern).
* **Wake / Sleep & Screenshot**: Toggle device power or capture PNG screenshots into `screenshots/`.
* **Tools Drawer**: Collapsible side drawer for **Install APK...**, **Push File...**, **Browse Files...** (pull into `downloads/` or delete), **Mute All**, and **Dark Mode**.

## Prerequisites

1. Windows 10/11
2. `scrcpy` (includes `adb`) installed and in `PATH`:
   ```powershell
   winget install --id Genymobile.scrcpy -e
   ```
3. USB Debugging enabled on your Android device.

## Quick Start

1. Double click **app/phone-control.bat** (or create your own desktop shortcut to it).
2. Connect your phone via USB once, click **Link Wi-Fi**, and unplug the cable.

## Configuring Unlock

Click **Set Lock** in the app to choose **Swipe**, **PIN**, or **Pattern**. Your choice is stored locally in `app/settings.json` (gitignored, stored in plain text on your machine).

If editing `app/settings.json` manually, map the 3x3 pattern grid using digits `1` to `9` and set `unlockMode`:

```text
1  2  3
4  5  6
7  8  9
```

```json
{
  "unlockMode": "pattern",
  "unlockPattern": [1, 2, 5, 8, 9],
  "autoRefreshEnabled": true,
  "autoRefreshSeconds": 5
}
```

## License

Licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE): free for personal and noncommercial use; commercial use requires prior written approval.

## Developer

Contact: `osamatech786@gmail.com`
