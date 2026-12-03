# System Architecture — Custom Wireless Mobile Game Controller

## 1. Repository Layout

```text
/android-app          Flutter (Dart 3.12+ / Flutter 3.44+) Android controller application
/windows-host         C# (.NET 10 LTS / WPF) Windows 11 companion dashboard & virtual Xbox driver host
/shared-protocol      Protocol specification, binary/JSON schemas, test vectors
/docs                 Architecture, driver research, setup, driver install, troubleshooting
/tests                Cross-platform protocol verification & end-to-end acceptance checklists
```

---

## 2. High-Level Data Flow

```text
[Android Touchscreen + Motion Sensors]
   │  Multitouch pointer IDs + Gyro/Accel sensor fusion
   ▼
[Input Engine (Dart Isolate / Non-UI Loop)]
   │  Deadzone, response curve, clamping, immediate release-to-zero
   │  Normalized Snapshot: sticks [-1.0..+1.0], triggers [0.0..1.0], buttons bitmask
   ▼
[Local Transport Client]
   │  1. Pairing & Session Handshake (TCP + QR / One-Time PIN -> HMAC/AES-GCM key)
   │  2. Input Streaming (UDP 60–120 Hz full-state snapshots, seq#, monotonic timestamp, HMAC tag)
   │  3. Control Plane (TCP/UDP profile sync, heartbeat, RTT ping/pong)
   ▼  (Wi-Fi LAN / USB Tethering RNDIS)
[Windows Transport Receiver (.NET 10 Background Service)]
   │  HMAC authentication, replay/stale sequence rejection, heartbeat watchdog (150–250 ms)
   │  Converts normalized float [-1..1] -> short [-32768..32767], triggers [0..1] -> byte [0..255]
   ▼
[IVirtualGamepad Abstraction]
   ├── HidMaestroVirtualGamepad (Primary: UMDF2 user-mode driver + XUSB companion, x64)
   └── ViGEmVirtualGamepad      (Fallback: WHQL-signed ViGEmBus v1.22.0 kernel bus)
   ▼
[Windows Input Stack (XInput / WGI / DirectInput)]
   │
   ├──► PC Games (Forza Horizon, GTA V, Rocket League)
   └──► Windows Companion Live Controller Tester (reads real XInputGetState via xinput1_4.dll)
```

---

## 3. Architectural Separation of Concerns

### A. Android App (`/android-app`)
1. **Input Engine (`lib/input/`)**
   - Pure Dart, independent of Flutter widget animations.
   - Tracks multitouch via `pointerId` so simultaneous throttle + brake + steering + camera never drop or collide.
   - **Analog Vertical Bars** (Throttle / Brake): position-mapped (`0%` bottom to `100%` top), pointer capture outside bounds (`Listener` + global coordinate mapping), instant `0.0` on `PointerUp`/`PointerCancel`.
   - **Three Steering Modes**:
     - `Slider`: horizontal center-zero analog bar, configurable sensitivity, deadzone, spring-to-center.
     - `Joystick`: 360° analog thumbstick with optional horizontal-dominant racing curve.
     - `Tilt`: complimentary filter fusing Android `gyroscope` + `accelerometer` in landscape orientation, zero-calibrated neutral angle, configurable max tilt angle, deadzone, invert toggle, low-lag smoothing.
   - **Camera Sliders**: horizontal (`RS X`) and optional vertical (`RS Y`), center-return on release, independent deadzone/sensitivity/inversion.
   - **Discrete Racing Actions**: Reverse (dedicated hold or toggle with optional accidental-tap guard), Shift Up / Shift Down (one-shot edge trigger per tap unless repeat explicitly enabled), Handbrake, Horn, Camera Reset.
2. **Profiles & Layout Persistence (`lib/profiles/`, `lib/storage/`)**
   - Independent saved profiles: `forza_horizon`, `gta_v`, `rocket_league`, `custom_driving`.
   - Stored in local app storage (`SharedPreferences` / JSON files in `getApplicationDocumentsDirectory`) with schema versioning so updates preserve user layouts.
   - Dedicated **Layout Editor** mode (drag, resize, opacity, orientation, visibility, reset to default, live preview).
3. **Networking (`lib/network/`)**
   - UDP discovery listener / manual IP / QR scan pairing.
   - Dedicated background send loop (`60–120 Hz` configurable) sending full-state binary snapshots authenticated with the paired session key.
   - Heartbeat + RTT measurement + automatic reconnect.

### B. Windows Host (`/windows-host`)
Solutions organized into clean projects:
1. **`VirtualGamepad.Core`** (class library, `net10.0-windows10.0.26100.0`)
   - `IVirtualGamepad` & `IVirtualGamepadBackend` abstractions.
   - `GamepadState` value type (canonical normalized & XInput-scaled structs).
   - `XInputReader` (P/Invoke `xinput1_4.dll` `XInputGetState` across slots `0..3` so the tester verifies *real OS XInput state*).
   - `HidMaestroBackend` & `ViGEmBackend` implementations with explicit status, elevation checks, and consent-gated installation.
   - `DriverDiagnostics` (checks PnP devices, services, certificate trust, driver store).
2. **`ControllerHost.Protocol`** (class library, `net10.0`)
   - Binary packet serializer/deserializer, HMAC-SHA256 authentication, sequence/anti-replay filter, pairing token verification, watchdog timeout neutralization.
   - Cross-checked against `/shared-protocol/test_vectors.json`.
3. **`ControllerHost.App`** (WPF desktop app, `net10.0-windows`)
   - Dark monochrome UI (`#0B0C0E` / `#14161A` / `#EAECEF`).
   - Views: **Dashboard**, **Controller Tester (Live XInput)**, **Profiles**, **Pairing & QR**, **Settings & Driver Diagnostics**.
4. **`ControllerHost.Tests`** (xUnit test project)
   - Protocol binary serialization, HMAC verification, stale/out-of-order rejection, disconnect neutralization, float-to-XInput scaling, `IVirtualGamepad` state mapping, and hardware integration checks.

---

## 4. Technical Risks & Mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| **No virtual driver installed on user PC** | Games see no controller | Detect accurately (`DriverMissing`), surface explicit consent + UAC install wizard for HIDMaestro (recommended) or ViGEmBus (legacy), never fake connected state |
| **HIDMaestro requires Admin elevation** | Standard launch cannot spawn device | Detect `IsElevated == false`, clearly show status `Elevation Required` with one-click UAC relaunch button; alternatively support ViGEmBus for non-elevated runtime |
| **UDP packet loss / jitter over Wi-Fi** | Stuck throttle/steering or choppy steering | Send **complete state snapshots** at 60–120 Hz (no delta-only events); reject stale `seq`; neutralize all axes/buttons after 200 ms watchdog timeout; support USB RNDIS tethering |
| **Windows Defender Firewall blocks UDP/TCP** | Discovery or input fails | Document firewall rules; provide explicit user-approved firewall rule helper (UAC-prompted, never silent) |
| **Android SDK missing on build machine** | Cannot build APK until installed | Document exact missing toolchain (`Android SDK` + `JDK 17+`) and install or guide user before Phase 9 APK packaging |
