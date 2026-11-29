// Senssun body-fat scale protocol (used by many scales sold with the
// "SenssunLife" / "MovingLife" apps). Based on the publicly documented
// legacy Senssun protocol (as implemented in the open-source openScale
// project). The ZenithMed ZTH-A6W is expected to be a Senssun-made scale;
// if it turns out to use another protocol, the BLE recorder log shows it.
//
// Notifications start with 0xFF 0xA5. Byte 6 (frame[5]) is the frame type.
// Commands are 9 bytes: A5 <cmd> p1 p2 p3 0 0 <checksum> 0
// where checksum = (sum of bytes 1..6) & 0xFF.

String normUuid(String s) {
  final t = s.toLowerCase().trim();
  if (t.length == 4) return '0000$t-0000-1000-8000-00805f9b34fb';
  if (t.length == 8) return '$t-0000-1000-8000-00805f9b34fb';
  return t;
}

String hex(List<int> b) =>
    b.map((e) => (e & 0xff).toRadixString(16).padLeft(2, '0')).join(' ').toUpperCase();

class SenssunUuids {
  static final serviceA = normUuid('fff0');
  static final notifyA = normUuid('fff1');
  static final writeA = normUuid('fff2');
  static final serviceB = normUuid('ffb0');
  static final notifyB = normUuid('ffb2');
  static final writeB = normUuid('ffb2');
}

enum SenssunKind { weightLive, weightStable, fatWater, muscleBone, kcal, error }

class SenssunFrame {
  SenssunFrame(this.kind, [this.a, this.b]);
  final SenssunKind kind;
  final double? a; // weight kg | fat % | muscle % | kcal
  final double? b; // water % | bone kg

  @override
  String toString() => 'SenssunFrame($kind, $a, $b)';
}

class Senssun {
  static SenssunFrame? parse(List<int> raw) {
    if (raw.length < 7 || (raw[0] & 0xff) != 0xFF || (raw[1] & 0xff) != 0xA5) {
      return null;
    }
    final f = raw.sublist(1);
    int be(int i) => ((f[i] & 0xff) << 8) | (f[i + 1] & 0xff);
    switch (f[5] & 0xff) {
      case 0xA0:
        return SenssunFrame(SenssunKind.weightLive, be(1) / 10.0);
      case 0xAA:
        return SenssunFrame(SenssunKind.weightStable, be(1) / 10.0);
      case 0xBE:
        return SenssunFrame(SenssunKind.error);
      case 0xB0:
        return SenssunFrame(SenssunKind.fatWater, be(1) / 10.0, be(3) / 10.0);
      case 0xC0:
        final bone = (((f[4] & 0xff) << 8) | (f[3] & 0xff)) / 10.0;
        return SenssunFrame(SenssunKind.muscleBone, be(1) / 10.0, bone);
      case 0xD0:
        return SenssunFrame(SenssunKind.kcal, be(1).toDouble());
    }
    return null;
  }

  static List<int> _cmd(int cmd, int p1, int p2, int p3) {
    final m = [0xA5, cmd & 0xff, p1 & 0xff, p2 & 0xff, p3 & 0xff, 0, 0, 0, 0];
    var sum = 0;
    for (var i = 1; i <= 6; i++) {
      sum += m[i];
    }
    m[7] = sum & 0xff;
    return m;
  }

  static List<int> dateCommand(DateTime d) {
    final doy = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(d.year, 1, 1)).inDays + 1;
    return _cmd(0x30, d.year % 100, doy >> 8, doy & 0xff);
  }

  static List<int> timeCommand(DateTime d) => _cmd(0x31, d.hour, d.minute, d.second);

  /// [userId] 1..9, [age] years, [heightCm].
  static List<int> userCommand({
    required int userId,
    required bool male,
    required int age,
    required int heightCm,
  }) =>
      _cmd(0x10, (male ? 0xF0 : 0x00) + (userId & 0x0f), age.clamp(0, 255).toInt(),
          heightCm.clamp(0, 255).toInt());
}

/// Result of one weigh-in.
class ZenithReading {
  double? weightKg;
  double? fatPct;
  double? waterPct;
  double? musclePct;
  double? boneKg;
  double? kcal;

  bool get hasBody => fatPct != null || musclePct != null;
}
