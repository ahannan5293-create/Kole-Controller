<p align="left">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/kore_logo_light.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/kore_logo_dark.png">
    <img alt="KORE" src="docs/assets/kore_logo_dark.png" width="260">
  </picture>
</p>

# KORE — Wireless Virtual Xbox Controller

A private, local-network Android-to-Windows 11 virtual Xbox 360 (`XInput`) controller system built from scratch with **Flutter** (Android) and **.NET 10 LTS WPF** (Windows 11 x64).

## Features
- **Genuine Virtual Xbox 360 / XInput Output**: Pluggable `IVirtualGamepad` architecture supporting **HIDMaestro UMDF2** (recommended pure user-mode on x64, MIT) and **ViGEmBus v1.22.0** (legacy WHQL fallback), verified against Windows `xinput1_4.dll`.
- **Advanced Analog Driving Dashboard** (**Forza Horizon**, **GTA V**, **Custom Layout**):
  - Position-mapped vertical **Analog Throttle Bar** (`RT`, `0..255`) and **Analog Brake Bar** (`LT`, `0..255`) with independent simultaneous multitouch.
  - **Three Selectable Steering Modes** (switchable live without restart):
    - Mode A: Touch Steering Slider
    - Mode B: Virtual Analog Joystick (with horizontal-dominant racing mode)
    - Mode C: Mobile Tilt Steering (Android `SensorManager` motion fusion + calibration screen)
  - Dedicated **Reverse** control (hold or toggle + optional accidental-tap guard), one-shot **Shift Up / Shift Down**, centered **Camera Slider**, and optional Handbrake / Horn / Camera Reset.
  - Full **Layout Editor** (drag, resize, opacity, orientation, visibility, remapping, local persistence per profile).
- **Complete Rocket League Xbox Profile**: Dual analog sticks, analog LT/RT, LB/RB, ABXY, D-pad, Start/View, LS/RS stick clicks, all remappable.
- **Secure Local Networking**: LAN Wi-Fi & USB Tethering (RNDIS), auto-discovery, one-time PIN / QR pairing, HMAC-SHA256 authenticated 60–120 Hz UDP full-state snapshots, RTT measurement, 200 ms watchdog auto-neutralization.

## Repository Structure
- `/android-app` — Flutter Android controller application
- `/windows-host` — C# .NET 10 LTS WPF companion app, `VirtualGamepad.Core`, `ControllerHost.Protocol`, xUnit tests
- `/shared-protocol` — Wire protocol specification (`PROTOCOL.md`) and test vectors
- `/docs` — Architecture, Virtual Gamepad Driver Research, Setup & Build, Driver Guide, Troubleshooting
- `/tests` — Acceptance & verification matrix

## Quick Links
- [Architecture](docs/ARCHITECTURE.md)
- [Virtual Gamepad Driver Research](docs/VIRTUAL_GAMEPAD_RESEARCH.md)
- [Shared Protocol Spec](shared-protocol/PROTOCOL.md)
- [Setup & Build Guide](docs/SETUP_AND_BUILD.md)
- [Driver Installation Guide](docs/DRIVER_GUIDE.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)
- [Acceptance Checklist](tests/ACCEPTANCE_CHECKLIST.md)
