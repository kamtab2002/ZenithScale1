import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../ble/broadcast_protocol.dart';
import '../ble/senssun_protocol.dart';
import '../ble/zenith_session.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../health/bia.dart';
import '../util/jalali.dart';
import 'home_page.dart';

/// Listens for the scale's broadcast adverts (no connection needed), can
/// also connect to GATT scales, and records all Bluetooth traffic.
class SyncPage extends StatefulWidget {
  const SyncPage({super.key, required this.profile});
  final Profile profile;

  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _LogLine {
  _LogLine(this.text, {this.error = false});
  final String text;
  final bool error;
}

class _SyncPageState extends State<SyncPage> {
  final _rec = BleRecorder.instance;
  final List<_LogLine> _log = [];
  final Map<String, ScanResult> _found = {};
  final Map<String, String> _lastAdv = {};
  final _assembler = WeighInAssembler();
  StreamSubscription<List<ScanResult>>? _scanSub;
  Timer? _tick;
  ZenithSession? _session;
  bool _scanning = false;
  bool _busy = false;
  bool _showAll = false;
  String? _broadcastId; // device that sends weight adverts
  double? _live;
  bool _liveStable = false;
  Measurement? _result;

  @override
  void initState() {
    super.initState();
    _rec.add('=== session ${DateTime.now().toIso8601String()} '
        'profile male=${widget.profile.male} age=${widget.profile.age} '
        'height=${widget.profile.heightCm} ===');
    _startScan();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _scanSub?.cancel();
    FlutterBluePlus.stopScan();
    _session?.close();
    super.dispose();
  }

  void _add(String s, {bool error = false}) {
    if (!mounted) return;
    setState(() => _log.add(_LogLine(s, error: error)));
  }

  static String _name(ScanResult r) => r.advertisementData.advName.isNotEmpty
      ? r.advertisementData.advName
      : r.device.platformName;

  static bool _looksLikeScale(ScanResult r) {
    final n = _name(r).toUpperCase().replaceAll(' ', '');
    const hints = ['SENSSUN', 'MOVING', 'SCALE', 'ZTH', 'ZENITH', 'IF_', 'FAT', 'BODY', 'WEIGHT'];
    if (hints.any(n.contains)) return true;
    final svcs = r.advertisementData.serviceUuids.map((g) => normUuid(g.toString()));
    return svcs.contains(SenssunUuids.serviceA) || svcs.contains(SenssunUuids.serviceB);
  }

  /// Logs every advert that carries data, only when it changes.
  void _recordAdv(ScanResult r) {
    final a = r.advertisementData;
    if (a.manufacturerData.isEmpty && a.serviceData.isEmpty && _name(r).isEmpty) return;
    final parts = <String>[
      if (a.serviceUuids.isNotEmpty) 'svc=${a.serviceUuids.map((g) => g.toString()).join(",")}',
      for (final e in a.manufacturerData.entries)
        'mfr[0x${e.key.toRadixString(16).padLeft(4, '0')}]=${hex(e.value)}',
      for (final e in a.serviceData.entries) 'sd[${e.key}]=${hex(e.value)}',
    ];
    final line = '"${_name(r)}" ${parts.join(' ')}';
    final id = r.device.remoteId.str;
    if (_lastAdv[id] == line) return;
    _lastAdv[id] = line;
    _rec.add('ADV $id rssi=${r.rssi} conn=${a.connectable} $line');
  }

  Future<void> _startScan() async {
    try {
      if (!await FlutterBluePlus.isSupported) {
        _add('این گوشی بلوتوث کم‌مصرف (BLE) ندارد.', error: true);
        return;
      }
      if (Platform.isAndroid && FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
        try {
          await FlutterBluePlus.turnOn();
        } catch (_) {}
      }
      await FlutterBluePlus.adapterState
          .where((s) => s == BluetoothAdapterState.on)
          .first
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      _add('بلوتوث خاموش است. آن را روشن کنید و دوباره امتحان کنید.', error: true);
      return;
    }

    setState(() => _scanning = true);
    _add('آماده است. با پای برهنه روی ترازو بایستید و تا ثابت شدن عدد حرکت نکنید.');
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final f = _assembler.tick(DateTime.now());
      if (f != null) _saveBroadcast(f);
    });

    _scanSub = FlutterBluePlus.onScanResults.listen((results) {
      for (final r in results) {
        _recordAdv(r);
        _handleBroadcast(r);
        _found[r.device.remoteId.str] = r;
      }
      if (mounted) setState(() {});
    });
    try {
      await FlutterBluePlus.startScan(
        timeout: const Duration(minutes: 3),
        continuousUpdates: true,
        androidScanMode: AndroidScanMode.lowLatency,
      );
      await FlutterBluePlus.isScanning.where((s) => s == false).first;
    } catch (e) {
      _add('خطا در جستجو: $e', error: true);
    }
    _tick?.cancel();
    if (!mounted) return;
    setState(() => _scanning = false);
    if (_result == null && _broadcastId == null && !_busy) {
      _add('سیگنال وزن از هیچ ترازویی دریافت نشد. «کپی لاگ» را بزنید و لاگ را بفرستید.',
          error: true);
    }
  }

  void _handleBroadcast(ScanResult r) {
    final id = r.device.remoteId.str;
    if (_broadcastId != null && _broadcastId != id) return;
    final f = SenssunBroadcast.parse(r.advertisementData.manufacturerData, name: _name(r));
    if (f == null) return;
    if (_broadcastId == null) {
      // Lock onto the first device that shows a real weight (or has the name).
      if (f.weightKg < 10 && !SenssunBroadcast.nameHint(_name(r))) return;
      _broadcastId = id;
      _rec.add('BROADCAST SCALE $id "${_name(r)}"');
      _add('ترازو پیدا شد (${_name(r).isEmpty ? id : _name(r)}).');
      Store.setLastDevice(id);
    }
    _rec.add('  -> $f');
    _live = f.weightKg;
    _liveStable = f.stable;
    final done = _assembler.add(f, DateTime.now());
    if (done != null) _saveBroadcast(done);
  }

  Future<void> _saveBroadcast(BroadcastFrame f) async {
    final p = widget.profile;
    final b = computeBody(
      weightKg: f.weightKg,
      impedanceRaw: f.impedanceRaw,
      heightCm: p.heightCm,
      age: p.age,
      male: p.male,
    );
    final m = Measurement(time: DateTime.now())
      ..weight = f.weightKg
      ..impedance = f.impedanceRaw?.toDouble()
      ..fatPct = b.fatPct
      ..waterPctDirect = b.waterPct
      ..boneDirect = b.boneKg
      ..bmrKcal = b.bmrKcal
      ..estimate = b.fromImpedance ? 'bia' : 'bmi';
    final saved = await Store.upsert(p.id, m);
    _rec.add('SAVED broadcast w=${f.weightKg} z=${f.impedanceRaw} route=${m.estimate} '
        'fat=${b.fatPct.toStringAsFixed(1)} water=${b.waterPct.toStringAsFixed(1)}');
    if (!mounted) return;
    setState(() => _result = saved);
    _add(b.fromImpedance
        ? 'ذخیره شد. ترکیب بدن از امپدانس محاسبه شد (تخمینی).'
        : 'ذخیره شد. امپدانس دریافت نشد (پای برهنه؟)، چربی از روی BMI تخمین زده شد.');
    await FlutterBluePlus.stopScan();
  }

  Future<void> _connect(BluetoothDevice d) async {
    if (_busy) return;
    _busy = true;
    _tick?.cancel();
    await _scanSub?.cancel();
    await FlutterBluePlus.stopScan();
    if (!mounted) return;
    setState(() => _scanning = false);

    final session = ZenithSession(
      device: d,
      profile: widget.profile,
      onLog: _add,
      onReading: _onGattReading,
      onLiveWeight: (kg) {
        if (mounted) setState(() => _live = kg);
      },
    );
    _session = session;
    try {
      await session.run();
      if (_result == null) {
        _add('از این دستگاه داده‌ی قابل‌فهمی نیامد. احتمالاً ترازو نیست؛ '
            '«جستجوی دوباره» را بزنید و بدون اتصال روی ترازو بایستید.');
      }
    } catch (e) {
      _rec.add('ERROR $e');
      _add(e is ScaleException ? e.message : 'خطا: $e', error: true);
      await session.close();
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  Future<void> _onGattReading(ZenithReading r) async {
    final m = Measurement(time: DateTime.now())
      ..weight = r.weightKg
      ..fatPct = r.fatPct
      ..waterPctDirect = r.waterPct
      ..musclePct = r.musclePct
      ..boneDirect = r.boneKg
      ..bmrKcal = r.kcal;
    final saved = await Store.upsert(widget.profile.id, m);
    _rec.add('SAVED gatt w=${r.weightKg} fat=${r.fatPct} water=${r.waterPct} '
        'muscle=${r.musclePct} bone=${r.boneKg} kcal=${r.kcal}');
    if (mounted) setState(() => _result = saved);
  }

  Future<void> _copyLog() async {
    await Clipboard.setData(ClipboardData(text: _rec.dump()));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لاگ کپی شد. در تلگرام یا چت جای‌گذاری کنید.')),
      );
    }
  }

  void _restart() {
    setState(() {
      _found.clear();
      _result = null;
      _live = null;
      _broadcastId = null;
    });
    _startScan();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final devices = _found.values
        .where((r) => _showAll || _looksLikeScale(r))
        .toList()
      ..sort((a, b) => b.rssi - a.rssi);

    return Scaffold(
      appBar: AppBar(
        title: Text('اندازه‌گیری — ${p.name}'),
        actions: [
          IconButton(
            tooltip: 'کپی لاگ بلوتوث',
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: _copyLog,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_scanning || _busy) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              children: [
                Text(
                  _live == null ? '—' : fmtNum(_live, 2),
                  style: t.displayMedium?.copyWith(
                    color: _liveStable ? scheme.primary : null,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(_live == null ? 'منتظر ترازو...' : (_liveStable ? 'کیلوگرم · ثابت' : 'کیلوگرم · در حال اندازه‌گیری'),
                    style: t.bodyMedium),
              ],
            ),
          ),
          for (final l in _log)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                faDigits(l.text),
                style: TextStyle(color: l.error ? scheme.error : null),
              ),
            ),
          if (_result != null) ...[
            const SizedBox(height: 12),
            Text('نتیجه', style: t.titleMedium),
            const SizedBox(height: 8),
            MetricGrid(m: _result!, profile: p),
          ],
          const SizedBox(height: 12),
          if (!_scanning && !_busy)
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _restart,
                  icon: const Icon(Icons.refresh),
                  label: Text(_result == null ? 'جستجوی دوباره' : 'اندازه‌گیری دوباره'),
                ),
                const Spacer(),
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('بازگشت')),
              ],
            ),
          if (_busy)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(onPressed: () => _session?.close(), child: const Text('پایان اتصال')),
            ),
          if (_result == null && !_busy) ...[
            const SizedBox(height: 16),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('اتصال دستی به دستگاه (پیشرفته)'),
              subtitle: const Text('فقط اگر وزن بالا خودکار نیامد'),
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _showAll,
                  onChanged: (v) => setState(() => _showAll = v),
                  title: const Text('نمایش همه‌ی دستگاه‌های بلوتوث'),
                ),
                for (final r in devices)
                  Card(
                    child: ListTile(
                      leading: Icon(_looksLikeScale(r) ? Icons.monitor_weight_outlined : Icons.bluetooth),
                      title: Text(_name(r).isEmpty ? 'بدون نام' : _name(r)),
                      subtitle: Text(
                        '${r.device.remoteId.str}${r.advertisementData.connectable ? '' : '  (فقط پخش)'}',
                        textDirection: TextDirection.ltr,
                      ),
                      trailing: Text('${r.rssi} dBm', textDirection: TextDirection.ltr),
                      onTap: r.advertisementData.connectable ? () => _connect(r.device) : null,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.bug_report_outlined),
              title: const Text('ضبط‌کننده‌ی بلوتوث'),
              subtitle: Text(faDigits('${_rec.lines.length} خط ضبط شده. برای عیب‌یابی «کپی لاگ» را بزنید.')),
              trailing: IconButton(
                tooltip: 'پاک کردن لاگ',
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: () => setState(_rec.clear),
              ),
              onTap: _copyLog,
            ),
          ),
        ],
      ),
    );
  }
}
