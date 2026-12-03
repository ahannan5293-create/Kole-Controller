/// Standard XInput button bitmask values matching XINPUT_GAMEPAD.wButtons
/// and shared-protocol/PROTOCOL.md.
class XboxButtons {
  const XboxButtons._();

  static const int none = 0x0000;
  static const int dpadUp = 0x0001;
  static const int dpadDown = 0x0002;
  static const int dpadLeft = 0x0004;
  static const int dpadRight = 0x0008;
  static const int start = 0x0010;
  static const int back = 0x0020; // View
  static const int leftThumb = 0x0040;
  static const int rightThumb = 0x0080;
  static const int leftShoulder = 0x0100; // LB
  static const int rightShoulder = 0x0200; // RB
  static const int a = 0x1000;
  static const int b = 0x2000;
  static const int x = 0x4000;
  static const int y = 0x8000;

  static const List<({int mask, String label})> allBindable = [
    (mask: a, label: 'A'),
    (mask: b, label: 'B'),
    (mask: x, label: 'X'),
    (mask: y, label: 'Y'),
    (mask: leftShoulder, label: 'LB'),
    (mask: rightShoulder, label: 'RB'),
    (mask: start, label: 'Start'),
    (mask: back, label: 'View'),
    (mask: leftThumb, label: 'LS Click'),
    (mask: rightThumb, label: 'RS Click'),
    (mask: dpadUp, label: 'D-Pad Up'),
    (mask: dpadDown, label: 'D-Pad Down'),
    (mask: dpadLeft, label: 'D-Pad Left'),
    (mask: dpadRight, label: 'D-Pad Right'),
  ];

  static String labelForMask(int mask) {
    for (final entry in allBindable) {
      if (entry.mask == mask) return entry.label;
    }
    return '0x${mask.toRadixString(16).toUpperCase()}';
  }
}

enum ControllerProfileId {
  custom(0, 'custom', 'Custom Layout'),
  forzaHorizon(1, 'forza_horizon', 'Forza Horizon'),
  gtaV(2, 'gta_v', 'GTA V'),
  rocketLeague(3, 'rocket_league', 'Rocket League');

  const ControllerProfileId(this.wireCode, this.wireSlug, this.displayName);

  final int wireCode;
  final String wireSlug;
  final String displayName;

  static ControllerProfileId fromSlug(String? slug) {
    switch (slug?.trim().toLowerCase()) {
      case 'forza_horizon':
        return ControllerProfileId.forzaHorizon;
      case 'gta_v':
        return ControllerProfileId.gtaV;
      case 'rocket_league':
        return ControllerProfileId.rocketLeague;
      default:
        return ControllerProfileId.custom;
    }
  }
}
