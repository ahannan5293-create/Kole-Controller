# End-to-End Acceptance & Verification Matrix

Each requirement is tracked strictly by verification stage:
- **Implemented**: Code written.
- **Compiled**: Build succeeds with zero errors.
- **Unit Tested**: Automated unit/widget tests pass.
- **Virtual Controller Tested**: Verified through real Windows `XInputGetState` (`xinput1_4.dll`) / `joy.cpl`.
- **In-Game Tested**: Verified inside the actual PC game (requires physical Android device + Windows driver installed by user).

| # | Acceptance Criterion | Verification Method |
|---|---|---|
| 1 | Phone connects to Windows over LAN Wi-Fi or USB RNDIS | Android `SettingsPairingScreen` -> Windows `NetworkReceiverService` |
| 2 | Secure one-time PIN / QR pairing + HMAC-SHA256 UDP auth | `ProtocolPacketTests` + `input_and_protocol_test.dart` |
| 3 | Windows recognizes genuine virtual Xbox 360 controller | `XInputReader.ReadSlot(0..3)` + `joy.cpl` |
| 4 | Throttle bar changes virtual Xbox Right Trigger (`0..255`) by finger position | `InputMath.mapTriggerBar` + `multitouch_widgets_test.dart` + Tester |
| 5 | Brake bar changes virtual Xbox Left Trigger (`0..255`) independently | `InputMath.mapTriggerBar` + `multitouch_widgets_test.dart` + Tester |
| 6 | Simultaneous Throttle + Brake + Steering + Camera multitouch | `multitouch_widgets_test.dart` |
| 7 | All 3 steering modes (Slider, Joystick, Tilt) produce continuous analog LX | `input_and_protocol_test.dart` + Tilt Calibration |
| 8 | Camera horizontal/vertical sliders operate Right Analog Stick (`RX`/`RY`) | `CenteredAnalogSlider` + `InputStateManager` |
| 9 | Dedicated Reverse & one-shot Gear Shift Up/Down function properly | `input_and_protocol_test.dart` |
| 10 | Rocket League full Xbox layout (ABXY, LB/RB, LT/RT, L3/R3, D-pad, Start/View) | `rocket_league_and_editor_test.dart` |
| 11 | Forza Horizon analog driving layout | `ControllerProfileConfig.defaultFor(forzaHorizon)` |
| 12 | GTA V analog driving layout | `ControllerProfileConfig.defaultFor(gtaV)` |
| 13 | Releasing any control immediately resets it to neutral | `multitouch_widgets_test.dart` + `InputStateManager` |
| 14 | Connection loss releases every virtual input within 200 ms | `VirtualGamepadManager` watchdog + `NetworkReceiverService` |
| 15 | Saved layouts persist independently across restarts | `ControllerStorage` persistence tests |
