# Shared Communication Protocol Specification (v1.0)

## 1. Design Principles

1. **Local-Only & Zero Cloud**: Operates strictly over LAN Wi-Fi or USB Tethering (RNDIS) subnets.
2. **Full-State Snapshots**: Every UDP input packet contains the complete controller state so dropped packets never leave stuck buttons, throttle, or steering.
3. **Replay & Out-of-Order Protection**: Strictly increasing 32-bit `sequence` number; packets with `seq <= lastAcceptedSeq` (with wrap-around handling) are discarded.
4. **Authenticated Control**: Pairing issues a 256-bit shared session secret (`sessionKey`). Every UDP input packet carries an 8-byte truncated HMAC-SHA256 tag (or full 16-byte tag) over the packet header + payload so unauthenticated LAN hosts cannot inject inputs.
5. **Fail-Safe Watchdog**: If the Windows host receives no valid authenticated packet (input or heartbeat) within `watchdogTimeoutMs` (default `200 ms`), all virtual controller axes, triggers, and buttons are immediately neutralized to `0`.

---

## 2. Transport Ports (Default, Configurable)

| Channel | Protocol | Default Port | Purpose |
|---|---|---|---|
| **Discovery Broadcast** | UDP | `45120` | PC announces presence (`PC_BEACON`) or Android sends `DISCOVER_HOST` on local subnet |
| **Pairing & Control Plane** | TCP | `45121` | One-time PIN / QR pairing exchange, profile sync, clean disconnect |
| **Input Stream & Heartbeat** | UDP | `45122` | 60–120 Hz binary `INPUT_SNAPSHOT`, `HEARTBEAT`, `PING` / `PONG` (RTT measurement) |

---

## 3. Discovery & Pairing Flow

### Discovery Beacon (`PC_BEACON`, JSON over UDP port 45120)
Only broadcast when **Discovery Mode** is enabled or pairing screen is open:
```json
{
  "type": "PC_BEACON",
  "protocolVersion": 1,
  "hostName": "GAMING-PC",
  "controlPort": 45121,
  "inputPort": 45122,
  "activeProfile": "forza_horizon"
}
```

### QR Code Payload (for instant zero-discovery pairing)
```json
{
  "v": 1,
  "ips": ["192.168.1.42", "192.168.137.1"],
  "controlPort": 45121,
  "inputPort": 45122,
  "pin": "849201",
  "hostName": "GAMING-PC"
}
```
Note: Including all local IPv4 addresses (`ips` list) covers both Wi-Fi and USB RNDIS tethering automatically.

### Pairing Handshake (TCP port 45121, length-prefixed UTF-8 JSON)
Framing: `[4-byte big-endian uint32 length][JSON bytes]`

1. **Android -> Windows (`PAIR_REQUEST`)**:
```json
{
  "type": "PAIR_REQUEST",
  "protocolVersion": 1,
  "deviceId": "android-uuid-v4",
  "deviceName": "Pixel / Android Phone",
  "pin": "849201"
}
```
2. **Windows -> Android (`PAIR_RESPONSE`)**:
   - Verifies one-time 6-digit PIN (valid for 120 seconds, max 5 attempts).
   - Generates random 32-bit `sessionId` and 256-bit `sessionKey` (base64).
   - Stores `{ deviceId, deviceName, sessionKey }` in local paired devices store on Windows.
```json
{
  "type": "PAIR_RESPONSE",
  "accepted": true,
  "sessionId": 1048576,
  "sessionKeyBase64": "<32-byte base64>",
  "activeProfile": "forza_horizon",
  "targetHz": 100
}
```
3. **Reconnect (`AUTH_HELLO`)** (for already-paired devices without re-entering PIN):
   - Android sends `deviceId` + nonce + `HMAC-SHA256(sessionKey, deviceId + nonce)`.
   - Windows verifies against stored `sessionKey` and returns fresh `sessionId` + active profile.

4. **Profile Sync (`PROFILE_CHANGE`)** (bidirectional over TCP control channel):
```json
{
  "type": "PROFILE_CHANGE",
  "profileId": "rocket_league"
}
```

---

## 4. Binary UDP Input Packet Format (Port 45122)

Fixed-size **48-byte** little-endian binary packet for zero-allocation 120 Hz streaming:

| Offset | Size | Type | Field | Description |
|---|---|---|---|---|
| `0` | `2` | `uint16` | `magic` | `0x4357` (`'W','C'` little-endian) |
| `2` | `1` | `uint8` | `version` | `1` |
| `3` | `1` | `uint8` | `packetType` | `1 = InputSnapshot`, `2 = Heartbeat`, `3 = Ping`, `4 = Pong`, `5 = Disconnect` |
| `4` | `4` | `uint32` | `sessionId` | Assigned session ID from pairing |
| `8` | `4` | `uint32` | `sequence` | Monotonically increasing counter (`1, 2, 3, ...`) |
| `12` | `8` | `uint64` | `timestampUs` | Sender monotonic microseconds (echoed in `Pong` for RTT) |
| `20` | `2` | `int16` | `leftStickX` | `-32768` .. `32767` (XInput `sThumbLX`) |
| `22` | `2` | `int16` | `leftStickY` | `-32768` .. `32767` (XInput `sThumbLY`) |
| `24` | `2` | `int16` | `rightStickX` | `-32768` .. `32767` (XInput `sThumbRX`) |
| `26` | `2` | `int16` | `rightStickY` | `-32768` .. `32767` (XInput `sThumbRY`) |
| `28` | `1` | `uint8` | `leftTrigger` | `0` .. `255` (XInput `bLeftTrigger` / Brake) |
| `29` | `1` | `uint8` | `rightTrigger` | `0` .. `255` (XInput `bRightTrigger` / Throttle) |
| `30` | `2` | `uint16` | `buttons` | Standard XInput button bitmask (see table below) |
| `32` | `1` | `uint8` | `profileIdCode` | `0=Custom, 1=ForzaHorizon, 2=GtaV, 3=RocketLeague` |
| `33` | `3` | `bytes` | `reserved` | Must be `0x00, 0x00, 0x00` |
| `36` | `12` | `bytes` | `hmacTag` | First 12 bytes of `HMAC-SHA256(sessionKey, packet[0..36])` |

**Total Packet Size = 48 bytes.**

### XInput Button Bitmask (`uint16 buttons`, Offset 30)

Matches Microsoft XInput `XINPUT_GAMEPAD.wButtons` directly:

| Bit Mask | Hex | Xbox Control |
|---|---|---|
| `1 << 0` | `0x0001` | D-Pad Up |
| `1 << 1` | `0x0002` | D-Pad Down |
| `1 << 2` | `0x0004` | D-Pad Left |
| `1 << 3` | `0x0008` | D-Pad Right |
| `1 << 4` | `0x0010` | Start (Menu) |
| `1 << 5` | `0x0020` | Back / View |
| `1 << 6` | `0x0040` | Left Thumbstick Click (LS / L3) |
| `1 << 7` | `0x0080` | Right Thumbstick Click (RS / R3) |
| `1 << 8` | `0x0100` | Left Bumper (LB) |
| `1 << 9` | `0x0200` | Right Bumper (RB) |
| `1 << 12` | `0x1000` | A |
| `1 << 13` | `0x2000` | B |
| `1 << 14` | `0x4000` | X |
| `1 << 15` | `0x8000` | Y |

---

## 5. Axis & Trigger Scaling Rules

- Normalized trigger `t ∈ [0.0, 1.0]` -> `round(clamp(t, 0.0, 1.0) * 255.0)` as `uint8`.
- Normalized stick axis `a ∈ [-1.0, +1.0]`:
  - If `a >= 0.0`: `round(clamp(a, 0.0, 1.0) * 32767.0)`
  - If `a < 0.0`: `round(clamp(a, -1.0, 0.0) * 32768.0)`
  - Guarantees exact `0` at center, `+32767` at `+1.0`, and `-32768` at `-1.0`.
