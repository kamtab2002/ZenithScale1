import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../data/models.dart';
import 'senssun_protocol.dart';

class ScaleException implements Exception {
  ScaleException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Keeps a timestamped text log of everything seen over Bluetooth so the
/// protocol can be analysed if the built-in decoder does not understand it.
class BleRecorder {
  BleRecorder._();
  static final BleRecorder instance = BleRecorder._();

  final List<String> lines = [];

  void add(String s) {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final ms = (t.millisecond ~/ 10).toString().padLeft(2, '0');
    lines.add('${two(t.hour)}:${two(t.minute)}:${two(t.second)}.$ms  $s');
    if (lines.length > 3000) lines.removeRange(0, 500);
  }

  void clear() => lines.clear();

  String dump() => lines.join('\n');
}

/// One connection to the scale. Logs every service, characteristic and
/// notification; decodes the Senssun protocol when it is recognised.
class ZenithSession {
  ZenithSession({
    required this.device,
    required this.profile,
    required this.onLog,
    required this.onReading,
    this.onLiveWeight,
  });

  final BluetoothDevice device;
  final Profile profile;
  final void Function(String message) onLog;
  final void Function(ZenithReading reading) onReading;
  final void Function(double kg)? onLiveWeight;

  final _rec = BleRecorder.instance;
  final List<StreamSubscription<dynamic>> _subs = [];
  final Completer<void> _disconnected = Completer<void>();
  BluetoothCharacteristic? _write;
  bool _closed = false;
  bool _userSent = false;
  bool _published = false;
  bool _senssunSeen = false;
  ZenithReading _reading = ZenithReading();
  Timer? _finishTimer;

  Future<void> run() async {
    final name = device.platformName.isEmpty ? device.remoteId.str : device.platformName;
    onLog('در حال اتصال به $name...');
    _rec.add('CONNECT ${device.remoteId.str} "$name"');
    await device.connect(license: License.nonprofit, timeout: const Duration(seconds: 20));
    _subs.add(device.connectionState.listen((s) {
      if (s == BluetoothConnectionState.disconnected && !_disconnected.isCompleted) {
        _rec.add('DISCONNECTED');
        _disconnected.complete();
      }
    }));

    final services = await device.discoverServices();
    var notifyCount = 0;
    for (final s in services) {
      final su = normUuid(s.uuid.toString());
      _rec.add('SERVICE $su');
      for (final c in s.characteristics) {
        final cu = normUuid(c.uuid.toString());
        final p = c.properties;
        final props = [
          if (p.read) 'read',
          if (p.write) 'write',
          if (p.writeWithoutResponse) 'writeNoResp',
          if (p.notify) 'notify',
          if (p.indicate) 'indicate',
        ].join(',');
        _rec.add('  CHAR $cu [$props]');

        if (p.read) {
          try {
            final v = await c.read();
            _rec.add('  READ $cu = ${hex(v)}  "${_ascii(v)}"');
          } catch (e) {
            _rec.add('  READ $cu failed: $e');
          }
        }
        if (p.notify || p.indicate) {
          _subs.add(c.onValueReceived.listen((v) => _onValue(su, cu, v)));
          try {
            await c.setNotifyValue(true);
            notifyCount++;
          } catch (e) {
            _rec.add('  NOTIFY $cu failed: $e');
          }
        }
        if ((su == SenssunUuids.serviceA && cu == SenssunUuids.writeA) ||
            (su == SenssunUuids.serviceB && cu == SenssunUuids.writeB)) {
          _write = c;
        }
      }
    }

    if (_write != null) {
      onLog('ترازوی سازگار با Senssun شناسایی شد. تنظیم تاریخ و ساعت...');
      final now = DateTime.now();
      await _send(Senssun.dateCommand(now));
      await _send(Senssun.timeCommand(now));
    } else {
      onLog('سرویس شناخته‌شده‌ای پیدا نشد؛ داده‌ها فقط ضبط می‌شوند ($notifyCount کانال).');
    }

    onLog('با پای برهنه روی ترازو بایستید و تا پایان اندازه‌گیری حرکت نکنید.');
    await _disconnected.future.timeout(const Duration(minutes: 3), onTimeout: () {});
    _finish();
    await close();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _finishTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    try {
      await device.disconnect();
    } catch (_) {}
  }

  static String _ascii(List<int> v) =>
      String.fromCharCodes(v.map((c) => (c >= 0x20 && c < 0x7f) ? c : 0x2e));

  Future<void> _send(List<int> cmd) async {
    final c = _write;
    if (c == null) return;
    _rec.add('WRITE ${normUuid(c.uuid.toString())} = ${hex(cmd)}');
    try {
      final noResp = !c.properties.write && c.properties.writeWithoutResponse;
      await c.write(cmd, withoutResponse: noResp);
    } catch (e) {
      _rec.add('WRITE failed: $e');
    }
  }

  void _onValue(String svc, String chr, List<int> v) {
    _rec.add('NOTIFY $chr = ${hex(v)}');
    final f = Senssun.parse(v);
    if (f == null) return;
    if (!_senssunSeen) {
      _senssunSeen = true;
      _rec.add('DECODER senssun');
    }
    _rec.add('  -> $f');

    switch (f.kind) {
      case SenssunKind.weightLive:
        onLiveWeight?.call(f.a!);
      case SenssunKind.weightStable:
        onLiveWeight?.call(f.a!);
        if (_reading.weightKg == null) {
          _reading.weightKg = f.a;
          onLog('وزن: ${f.a!.toStringAsFixed(1)} کیلوگرم. در حال آنالیز بدن...');
          if (!_userSent) {
            _userSent = true;
            _send(Senssun.userCommand(
              userId: (profile.slot ?? 1).clamp(1, 9).toInt(),
              male: profile.male,
              age: profile.age,
              heightCm: profile.heightCm,
            ));
          }
          // If no body data arrives, keep the weight anyway.
          _finishTimer = Timer(const Duration(seconds: 15), _finish);
        }
      case SenssunKind.fatWater:
        _reading
          ..fatPct = f.a
          ..waterPct = f.b;
      case SenssunKind.muscleBone:
        _reading
          ..musclePct = f.a
          ..boneKg = f.b;
      case SenssunKind.kcal:
        _reading.kcal = f.a;
      case SenssunKind.error:
        onLog('ترازو خطا داد. دوباره و با پای برهنه امتحان کنید.');
    }

    final r = _reading;
    if (r.weightKg != null &&
        r.fatPct != null &&
        r.musclePct != null &&
        r.kcal != null) {
      _finish();
    }
  }

  void _finish() {
    _finishTimer?.cancel();
    if (_published || _reading.weightKg == null) return;
    _published = true;
    onReading(_reading);
    _reading = ZenithReading();
  }
}
