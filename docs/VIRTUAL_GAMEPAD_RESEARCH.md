# Phase 0 — Environment Inspection & Windows 11 Virtual Xbox Gamepad Driver Research

Date: 2026-12-02  
Target Host: Windows 11 x64 (Build 26200 / 25H2)

---

## 1. Local Development Environment Audit

| Component | Status | Observed Details | Action Needed |
|---|---|---|---|
| **Operating System** | Ready | Windows 11 64-bit (`10.0.26200.9974`, `X64`) | None |
| **Privilege Context** | Standard User | Shell runs non-elevated (`IsInRole(Administrator) == False`) | UAC prompt required only when user consents to driver install or elevated virtual controller creation |
| **Disk Space (`C:\`)** | Limited | ~11.56 GB free of 237 GB | Keep dependencies lean; avoid full Android Studio bloat if `cmdline-tools` + JDK 17 suffice |
| **Flutter SDK** | Installed | Flutter `3.44.8` (stable) at `C:\src\flutter` | Note: `flutter.bat` wrapper stalls in `shared.bat` lock/version check; `dart.exe ... flutter_tools.snapshot --no-version-check` works immediately |
| **Dart SDK** | Installed | Dart `3.12.2` (stable) at `C:\src\flutter\bin\cache\dart-sdk` | Ready |
| **.NET 10 LTS SDK** | **Missing** | `dotnet` not in PATH; `C:\Program Files\dotnet` absent; VS 2026 Community folder (`18\Community`) is empty | Install `.NET 10.0 LTS SDK` (user-local or system) to build & test the WPF host |
| **Android SDK & JDK** | **Missing** | `flutter doctor` reports `Unable to locate Android SDK`; only JRE `1.8.0_401` is present | Install JDK 17+ and Android SDK (`cmdline-tools`, `platform-tools`, `build-tools`, Android API 35/36) to compile the Android APK |
| **Virtual Gamepad Driver** | **None Installed** | No `ViGEmBus`, `HIDMaestro`, or `vJoy` driver/service present on the PC | Present driver options explicitly to the user and require explicit consent + Administrator UAC before installing |

---

## 2. Windows 11 Virtual Xbox 360 / XInput Driver Research

Games on Windows 11 (including **Forza Horizon**, **GTA V**, and **Rocket League**) detect Xbox controllers primarily via **XInput** (`xinput1_4.dll` / `xinput9_1_0.dll`), **Windows.Gaming.Input (WGI)**, **DirectInput**, or **SDL3/HID**. Keyboard/mouse injection or plain DirectInput-only virtual joysticks (like vJoy) fail to provide genuine analog Xbox 360 triggers (`0..255`) and native XInput controller slots without third-party hooking wrappers.

### Evaluated Driver Technologies

| Driver / Framework | Architecture | Maintenance Status | OS & Hardware Compatibility | License | Signing & Install Requirements | Native XInput / Xbox 360 Support |
|---|---|---|---|---|---|---|
| **HIDMaestro (v2.4.2)** (`hifihedgehog/HIDMaestro`) | **User-mode UMDF2** (`mshidumdf` + `WUDFRd` + XUSB companion / `xinputhid`) on x64; `usbip-win2` fallback on ARM64 | **Active** (v2.4.2 released Nov 2026) | Windows 10/11 x64 (pure user-mode, zero custom kernel driver) and Windows on ARM64 | **MIT** | Self-signs a local certificate into `LocalMachine\Root` & `TrustedPublisher` via Win32 `wintrust`/`mssign32`; no EV cert, no `testsigning`, no reboot. **Requires Administrator elevation** at runtime to create devices. | **Yes** (`xbox-360-wired`, `xbox-series-xs-bt` profiles verified across XInput, DirectInput, WGI, SDL3) |
| **ViGEmBus (v1.22.0)** (`nefarius/ViGEmBus`) | **Kernel-mode KMDF** virtual bus driver (`ViGEmBus.sys`) | **Retired / Archived** (archived Nov 2023; v1.22.0 is final) | Windows 10/11 x64, x86, ARM64 | **BSD-3-Clause** (driver); **MIT** (`Nefarius.ViGEm.Client` 1.21.256) | Prebuilt `v1.22.0` binary is Microsoft/WHQL-signed (no `testsigning`, no self-signed Root CA). One-time Admin installer; **non-elevated apps can use it afterward**. Rebuilding driver requires EV cert. | **Yes** (emulates genuine USB Xbox 360 controller via Windows `xusb22.sys`) |
| **vJoy** (`jshafer817/vJoy`) | Kernel-mode HID joystick driver | **Stale** (2023) | Windows x86/x64 | MIT | Signed binary installer; Admin required | **No** (DirectInput/HID only; requires external x360ce DLL hooks per game) |
| **WinUHid** | User-mode / VHF wrapper | Active | Windows 10/11 | MIT | **Ships test-signed** — requires `bcdedit /set testsigning on` (breaks anti-cheat / normal gaming) | Partial |
| **VIIPER / USBIP** | User-mode server + `usbip-win2` kernel driver | Active | Windows 10/11 | **GPL-3.0** (server) / MIT (client) | Installs `usbip-win2` kernel driver; USB-only; 1 ms batching | Yes (over loopback USBIP) |
| **Nefarius VirtualPad** | Commercial/private framework | Active | Windows 10/11 | **Proprietary / Commercial** | Commercial licensing | Yes |
| **Custom Kernel / UMDF Driver** | Custom KMDF/VHF driver | N/A | N/A | N/A | Requires WDK + EV Code Signing cert (or test-signing) | Excluded per project constraints for v1 |

---

## 3. Architectural Decision: `IVirtualGamepad` + Dual-Backend Support

Because **ViGEmBus is retired** (yet WHQL-signed and allows non-elevated runtime usage) while **HIDMaestro is actively maintained, MIT-licensed, and pure user-mode UMDF2 on x64** (yet requires runtime elevation and a local machine Root CA trust entry for its self-signed catalog), locking the codebase to a single driver would be brittle.

Therefore, the Windows companion app defines a clean hardware abstraction:

- **`IVirtualGamepad`** — Represents one active virtual Xbox 360 controller instance (`Connect`, `SubmitState(GamepadState)`, `Disconnect`, `Capabilities`, `RumbleReceived` event).
- **`IVirtualGamepadBackend`** — Manages driver discovery, installation consent checks, elevation checks, and creation of `IVirtualGamepad` slots.
- **Pluggable Implementations**:
  1. **`HidMaestroBackend` (Primary Recommended — Active / User-Mode UMDF2 on x64)**:
     - Uses `HIDMaestro.Core` (`xbox-360-wired` profile).
     - Zero custom kernel drivers on Windows 11 x64.
     - Explicit user consent + UAC prompt before installing its locally signed UMDF2 driver (`HIDMaestro` certificate into `LocalMachine\Root` + `TrustedPublisher`).
  2. **`ViGEmBackend` (Legacy Compatible Fallback — WHQL-Signed Kernel Bus)**:
     - Uses `Nefarius.ViGEm.Client` (`1.21.256`) talking to `ViGEmBus.sys` (`v1.22.0`).
     - Helpful if the user prefers a Microsoft/WHQL-signed driver without adding a local Root CA cert, or wants to run the companion app non-elevated after one-time installation.
     - Clearly labeled in UI as **Legacy / Retired Upstream (v1.22.0)**.
  3. **Live Hardware Verification (`XInputProbe`)**:
     - The Windows **Controller Tester** reads back the **actual Windows XInput API (`XInputGetState`)** from `xinput1_4.dll` independently of the network receiver and driver wrapper!
     - If no driver is installed or device creation fails, the app **explicitly reports `Driver Not Installed` / `Unavailable`** and **never** simulates a fake success state.

---

## 4. Security, Consent, and Driver Policy

1. **No Silent Driver Installation**: Neither HIDMaestro nor ViGEmBus is ever installed automatically on startup. The user must click **Install Driver**, review what will be installed (including certificate trust or kernel driver details and UAC elevation), and confirm explicitly.
2. **No Fake Success States**: `VirtualGamepadStatus` strictly separates:
   - `DriverMissing`
   - `ElevationRequired` (for HIDMaestro when running un-elevated)
   - `ReadyDisconnected` (driver present, virtual controller not yet plugged in)
   - `ConnectedVerified` (virtual controller created AND verified present in Windows)
   - `Error` (with exact Win32/exception error message)
3. **Fail-Safe Neutralization**: Disposing the controller, closing the app, or losing the Android heartbeat immediately resets all sticks, triggers, and buttons to neutral (`0`).
