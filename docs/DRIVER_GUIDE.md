# Virtual Xbox 360 Controller Driver Installation Guide

This project **never** installs drivers silently. All driver installations require:
1. Explicit user review and consent checkbox in the Windows companion UI.
2. Explicit Windows UAC Administrator authorization.

---

## Option A (Recommended): HIDMaestro UMDF2 (v2.4.2, MIT)

- **Architecture**: User-mode UMDF2 HID minidriver (`mshidumdf` + `WUDFRd` + XUSB companion). Zero custom kernel drivers on Windows 11 x64.
- **Maintenance**: Actively maintained (`hifihedgehog/HIDMaestro`).
- **Signing Disclosure**: Because Microsoft does not require an EV certificate for locally trusted UMDF2 packages, `HIDMaestro.Core` creates a local self-signed certificate and adds it to `LocalMachine\Root` and `LocalMachine\TrustedPublisher` at install time.
- **Runtime Privilege**: Requires running `ControllerHost.App` **as Administrator** when creating virtual controllers (`\\.\pipe\ProtectedPrefix\Administrators\HIDMaestro.Owner.*`).
- **Removal**: Can be completely removed using `HIDMaestroUninstall.exe` or `HMUninstall.Run()`.

---

## Option B (Legacy Fallback): ViGEmBus v1.22.0 (BSD-3-Clause)

- **Architecture**: Kernel-mode KMDF virtual bus driver (`ViGEmBus.sys`).
- **Maintenance**: **Retired / Archived upstream** (`nefarius/ViGEmBus` v1.22.0 is the final release).
- **Signing Disclosure**: Prebuilt binary from `v1.22.0` is WHQL-signed by Microsoft (no test-signing boot mode, no local Root CA entry).
- **Runtime Privilege**: Requires Administrator UAC only once during installation. Afterward, `ControllerHost.App` can create virtual Xbox 360 controllers as a standard (non-elevated) user.
- **Removal**: Uninstall **"Nefarius Virtual Gamepad Emulation Bus"** via Windows Settings -> Installed Apps.

---

## Verifying Driver Health Honestly

Open the **Controller Tester** tab in `ControllerHost.App`:
- The status banner reads **actual Windows `XInputGetState` (`xinput1_4.dll`)** slots 1–4.
- If the driver is missing or disconnected, the tester displays `NO XINPUT CONTROLLER DETECTED BY WINDOWS` and does **not** fake active controller output.
- You can also run Windows `joy.cpl` (`Win+R` -> `joy.cpl`) to confirm **"Controller (Xbox 360 For Windows)"** is registered in Windows.
