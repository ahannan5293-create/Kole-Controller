# Setup & Build Instructions

## 1. Prerequisites

### Windows Host (`/windows-host`)
- **OS**: Windows 11 64-bit (x64)
- **SDK**: `.NET 10.0 LTS SDK` (`net10.0-windows10.0.26100.0`)
- **Virtual Gamepad Driver**: Choose one in **Settings & Drivers** inside the Windows companion app:
  1. **HIDMaestro v2.4.2** (Recommended — pure user-mode UMDF2 on x64, MIT license, active upstream)
  2. **ViGEmBus v1.22.0** (Legacy compatible — WHQL-signed KMDF kernel driver, archived upstream)

### Android App (`/android-app`)
- **Flutter SDK**: `3.44.8` (Dart `3.12.2`)
- **Android Build Tools** (required only for building the release `.apk`):
  - JDK 17 or JDK 21 (`JAVA_HOME`)
  - Android SDK (`cmdline-tools`, `platform-tools`, `platforms;android-35` or `36`, `build-tools`)

---

## 2. Building & Testing the Windows Companion App

```powershell
cd windows-host
dotnet restore
dotnet test
dotnet build src/ControllerHost.App/ControllerHost.App.csproj -c Release
```

To publish a self-contained single-folder Windows build:
```powershell
dotnet publish src/ControllerHost.App/ControllerHost.App.csproj -c Release -r win-x64 --self-contained false
```

---

## 3. Testing & Building the Android Controller App

```powershell
cd android-app
flutter pub get --offline
dart analyze
flutter test --no-pub
```

To build the Android APK (once Android SDK & JDK 17+ are configured in `flutter doctor`):
```powershell
flutter build apk --release
```
The compiled APK is emitted at:
`android-app/build/app/outputs/flutter-apk/app-release.apk`

---

## 4. Connecting Over Wi-Fi or USB Tethering

1. **Same Wi-Fi Network**:
   - Launch `ControllerHost.App` on Windows 11.
   - Go to **Pairing & Network** -> note the 6-digit PIN (or QR payload) and Windows LAN IP.
   - If Windows Firewall blocks inbound LAN traffic, click **Open Firewall Ports (UAC)** and approve the UAC prompt.
2. **USB Tethering (RNDIS) — Lowest Jitter**:
   - Connect your Android phone to the PC via USB cable.
   - On Android: **Settings -> Network & Internet -> Hotspot & tethering -> USB tethering**.
   - Windows detects a local RNDIS network adapter (e.g. `192.168.42.x` or `192.168.137.x`).
   - Refresh the **Pairing & Network** panel on Windows to see the USB RNDIS IPv4 address, then pair/connect using that IP.
