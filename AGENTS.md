# AGENTS.md

## Purpose
AirADB is a Windows desktop GUI (`app/phone-control.ps1`, launched via `app/phone-control.bat`) for `adb` and `scrcpy`.
If you are an AI agent asked to control a mobile phone, **do not launch or click through the GUI**. Use `adb` directly from the terminal to connect to and control the device.

## Fast Connection & Device Targeting
1. Check connected devices immediately:
   ```powershell
   adb devices -l
   ```
2. If one device is online, `adb` commands target it automatically. If multiple devices are online, pass `-s <serial>` (from `adb devices`) to every `adb` command.
3. If no device is listed or a wireless device disconnected:
   * Check `adb tcpip 5555` (if USB is connected) or `adb connect <phone_ip>:5555` for Wireless ADB.
   * If status is `unauthorized`, ask the user to accept the USB Debugging prompt on the phone screen.

## Fast Execution
* Batch app launch, short `sleep`, and `input` commands into a single `adb shell` call whenever possible.
* Prefer `input keyevent` or `input text` over `uiautomator dump` when UI coordinates are not strictly required.
* When UI coordinates are needed, use `adb exec-out uiautomator dump /dev/tty` and filter for target nodes instead of dumping and reading the full file.
* Skip post-action UI dumps unless verification is needed for the next step or requested by the user.