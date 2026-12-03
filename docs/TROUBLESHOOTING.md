# Troubleshooting Guide

## 1. Windows Companion Says "Driver Missing" or "No XInput Controller Detected"
- Go to **Settings & Drivers** and verify whether **HIDMaestro** or **ViGEmBus v1.22.0** is installed.
- If using **HIDMaestro**, check whether the top bar shows **Privilege: Standard User**. Click **Restart as Admin** in the header (HIDMaestro requires elevation to open its protected owner pipe).
- Open `Win+R` -> `joy.cpl` to verify Windows enumerates an Xbox 360 controller.

## 2. Android Phone Cannot Discover or Pair with Windows PC
- Ensure both devices are on the **same subnet** (same Wi-Fi SSID or active USB tethering).
- Windows Wi-Fi network profile should be set to **Private** (not Public).
- On Windows, go to **Pairing & Network** -> click **Open Firewall Ports (UAC)** to permit TCP `45121` and UDP `45120, 45122`.
- Check the local IPv4 list in **Pairing & Network** and enter the IP manually on Android if UDP broadcast discovery is blocked by your router's AP isolation.

## 3. Game (Forza Horizon / GTA V / Rocket League) Does Not Respond
- First verify in **Controller Tester** on Windows that `LIVE XINPUT SLOT #1 (VERIFIED BY WINDOWS)` is green and triggers/sticks move smoothly when touching your phone.
- **Forza Horizon**: Ensure no other physical steering wheel or virtual joystick is stealing Slot #1; unplug unused USB controllers before launching Forza.
- **GTA V**: Inside GTA V settings -> Gamepad -> ensure input method is enabled; driving layout maps Throttle to RT, Brake to LT, and Steering to Left Stick X.
- **Rocket League**: If Steam Input is overriding bindings, either enable Xbox Configuration Support or let Rocket League read native XInput directly.

## 4. Steering or Throttle Feels Sluggish or Delayed
- Switch to **USB Tethering (RNDIS)** for near-zero network jitter.
- Increase **Target Update Frequency** to `100–120 Hz` in Settings on both apps.
- In Mode C (**Tilt Steering**), reduce **Low-Lag Smoothing** toward `0%–12%` in the Tilt Calibration sheet.

## 5. Stuck Input After Disconnect
- By design, the Windows host neutralizes every axis, trigger, and button within **200 ms** of heartbeat/packet loss, or immediately on TCP close / `Disconnect` packet. If a game itself cached a key, ensure **Controller Tester** shows all zeros (`0 / 255` and `LX: 0`).
