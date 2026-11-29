// Senssun "broadcast" scales (MovingLife app, local name often "IF_B7").
// The scale never needs a connection: every advertisement carries the
// reading in its manufacturer-specific data. Layout of the payload after the
// 2-byte company ID (Android / FlutterBluePlus already strip the ID into the
// map key), as documented by the open-source ha-anko-body-scale project
// (reverse engineered from MovingLife, confirmed with nRF Connect captures):
//
//   bytes 10-11  weight, big-endian, 1/100 kg
//   byte  13     raw impedance code, 0 = no foot contact
//   byte  14     status: 0x01 while settling, 0xA1 when finished
//   bytes 15-16  frame counter / checksum (unused)

class BroadcastFrame {
  BroadcastFrame(this.weightKg, this.impedanceRaw, this.stable, this.companyId);
  final double weightKg;
  final int? impedanceRaw;
  final bool stable;
  final int companyId;

  @override
  String toString() =>
      'BroadcastFrame(${weightKg.toStringAsFixed(2)} kg, z=$impedanceRaw, stable=$stable, '
      'cid=0x${companyId.toRadixString(16)})';
}

class SenssunBroadcast {
  static const statusSettling = 0x01;
  static const statusDone = 0xA1;

  static bool nameHint(String name) {
    final n = name.toUpperCase();
    return n.startsWith('IF_') || n.contains('SENSSUN') || n.contains('MOVING');
  }

  /// Decodes a reading. Without a name hint only the two known status codes
  /// are accepted, to avoid misreading other devices' adverts.
  static BroadcastFrame? parse(Map<int, List<int>> manufacturerData, {String name = ''}) {
    final hinted = nameHint(name);
    for (final e in manufacturerData.entries) {
      final d = e.value;
      if (d.length < 17) continue;
      final status = d[14] & 0xff;
      if (!hinted && status != statusSettling && status != statusDone) continue;
      final w = (((d[10] & 0xff) << 8) | (d[11] & 0xff)) / 100.0;
      if (w < 2 || w > 250) continue;
      if (status == statusSettling) return BroadcastFrame(w, null, false, e.key);
      final z = d[13] & 0xff;
      return BroadcastFrame(w, z == 0 ? null : z, true, e.key);
    }
    return null;
  }
}

/// Collects adverts of one weigh-in and decides when it is finished:
/// three stable adverts within 0.5 kg, or the last stable value after the
/// scale has been quiet for [quiet].
class WeighInAssembler {
  WeighInAssembler({this.quiet = const Duration(seconds: 4)});
  final Duration quiet;

  final List<BroadcastFrame> _stable = [];
  DateTime? _lastStableAt;
  double? _lastSavedWeight;
  DateTime? _lastSavedAt;

  /// Returns a finished frame (weight + best impedance) or null.
  BroadcastFrame? add(BroadcastFrame f, DateTime now) {
    // Ignore repeats of a weigh-in that was already saved.
    if (_lastSavedWeight != null &&
        _lastSavedAt != null &&
        now.difference(_lastSavedAt!) < const Duration(seconds: 40) &&
        (f.weightKg - _lastSavedWeight!).abs() < 1.0) {
      return null;
    }
    if (!f.stable) return null;
    if (_stable.isNotEmpty && (f.weightKg - _stable.last.weightKg).abs() > 0.5) {
      _stable.clear();
    }
    _stable.add(f);
    _lastStableAt = now;
    if (_stable.length >= 3) return _finish(now);
    return null;
  }

  /// Call periodically; finishes a weigh-in when the scale went quiet.
  BroadcastFrame? tick(DateTime now) {
    if (_stable.isEmpty || _lastStableAt == null) return null;
    if (now.difference(_lastStableAt!) >= quiet) return _finish(now);
    return null;
  }

  BroadcastFrame _finish(DateTime now) {
    final last = _stable.last;
    int? z;
    for (final f in _stable) {
      final v = f.impedanceRaw;
      if (v != null && (z == null || v > z)) z = v;
    }
    _stable.clear();
    _lastSavedWeight = last.weightKg;
    _lastSavedAt = now;
    return BroadcastFrame(last.weightKg, z, true, last.companyId);
  }
}
