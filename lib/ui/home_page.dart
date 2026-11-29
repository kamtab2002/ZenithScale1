import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../util/jalali.dart';
import 'health_page.dart';
import 'profile_page.dart';
import 'report_page.dart';
import 'sync_page.dart';
import 'weight_chart.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Profile> _profiles = [];
  Profile? _active;
  List<Measurement> _ms = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final profiles = Store.profiles();
    Profile? active;
    for (final p in profiles) {
      if (p.id == Store.activeProfileId) active = p;
    }
    active ??= profiles.isEmpty ? null : profiles.first;
    setState(() {
      _profiles = profiles;
      _active = active;
      _ms = active == null ? [] : Store.measurements(active.id);
    });
  }

  Future<void> _editProfile([Profile? p]) async {
    final saved = await Navigator.of(context).push<Profile>(
      MaterialPageRoute(builder: (_) => ProfilePage(profile: p)),
    );
    if (saved != null) await Store.setActiveProfile(saved.id);
    _reload();
  }

  Future<void> _sync() async {
    final p = _active;
    if (p == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SyncPage(profile: p)),
    );
    _reload();
  }

  Future<void> _manualEntry() async {
    final p = _active;
    if (p == null) return;
    final weightCtl = TextEditingController();
    final fatCtl = TextEditingController();
    double? parse(String s) => double.tryParse(
        s.trim().replaceAll('٫', '.').replaceAll(',', '.').replaceAllMapped(
            RegExp('[۰-۹]'), (m) => (m[0]!.codeUnitAt(0) - 0x06F0).toString()));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ثبت دستی'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: weightCtl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'وزن (کیلوگرم)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: fatCtl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'درصد چربی (اختیاری)', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ثبت')),
        ],
      ),
    );
    final w = parse(weightCtl.text);
    final f = parse(fatCtl.text);
    if (ok != true) return;
    if (w == null || w < 5 || w > 250) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('وزن نامعتبر است.')));
      }
      return;
    }
    final m = Measurement(time: DateTime.now())
      ..weight = w
      ..fatPct = (f != null && f > 2 && f < 70) ? f : null
      ..manual = true;
    await Store.upsert(p.id, m);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final p = _active;
    return Scaffold(
      appBar: AppBar(
        title: Text(p == null ? 'ترازوی من' : p.name),
        actions: [
          if (_profiles.length > 1 || p != null)
            PopupMenuButton<String>(
              icon: const Icon(Icons.people_alt_outlined),
              tooltip: 'انتخاب کاربر',
              onSelected: (id) async {
                if (id == '+') {
                  await _editProfile();
                } else {
                  await Store.setActiveProfile(id);
                  _reload();
                }
              },
              itemBuilder: (_) => [
                for (final e in _profiles)
                  CheckedPopupMenuItem(value: e.id, checked: e.id == p?.id, child: Text(e.name)),
                const PopupMenuItem(value: '+', child: Text('+ کاربر جدید')),
              ],
            ),
          if (p != null)
            IconButton(
              icon: const Icon(Icons.assessment_outlined),
              tooltip: 'گزارش',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => ReportPage(profile: p)),
              ),
            ),
          if (p != null)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'ویرایش پروفایل',
              onPressed: () => _editProfile(p),
            ),
        ],
      ),
      floatingActionButton: p == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.small(
                  heroTag: 'manual',
                  tooltip: 'ثبت دستی وزن',
                  onPressed: _manualEntry,
                  child: const Icon(Icons.edit_note),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.extended(
                  heroTag: 'sync',
                  onPressed: _sync,
                  icon: const Icon(Icons.bluetooth_searching),
                  label: const Text('اندازه‌گیری'),
                ),
              ],
            ),
      body: p == null ? _empty() : _content(p),
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.monitor_weight_outlined, size: 72),
              const SizedBox(height: 16),
              const Text('برای شروع یک پروفایل بسازید.', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => _editProfile(), child: const Text('ساخت پروفایل')),
            ],
          ),
        ),
      );

  Widget _content(Profile p) {
    final last = _ms.isEmpty ? null : _ms.first;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        if (last == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('هنوز اندازه‌گیری‌ای ثبت نشده.')),
          )
        else ...[
          Text('آخرین اندازه‌گیری: ${jalaliDateTime(last.time)}',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          MetricGrid(m: last, profile: p, previous: _ms.length > 1 ? _ms[1] : null),
          const SizedBox(height: 8),
          HealthSummaryCard(profile: p, newestFirst: _ms),
          const SizedBox(height: 16),
          Text('روند وزن', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          WeightChart(measurements: _ms),
          const SizedBox(height: 16),
          Text('تاریخچه', style: Theme.of(context).textTheme.titleMedium),
          for (final m in _ms) _historyTile(p, m),
        ],
      ],
    );
  }

  Widget _historyTile(Profile p, Measurement m) => Card(
        child: ListTile(
          title: Text('${fmtNum(m.weight)} کیلوگرم'),
          subtitle: Text([
            jalaliDateTime(m.time),
            if (m.manual) 'دستی',
            if (m.estimate == 'bmi') 'چربی از BMI',
            if (m.estimate == 'bia') 'تخمین امپدانس',
          ].join('  ·  ')),
          trailing: Text(m.fatPct == null ? '' : 'چربی ${fmtNum(m.fatPct)}٪'),
          onTap: () => _showDetails(p, m),
        ),
      );

  void _showDetails(Profile p, Measurement m) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(jalaliDateTime(m.time), style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 12),
            MetricGrid(m: m, profile: p),
            const SizedBox(height: 12),
            TextButton.icon(
              icon: const Icon(Icons.delete_outline),
              label: const Text('حذف این اندازه‌گیری'),
              onPressed: () async {
                await Store.deleteMeasurement(p.id, m.time);
                if (ctx.mounted) Navigator.pop(ctx);
                _reload();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class MetricGrid extends StatelessWidget {
  const MetricGrid({super.key, required this.m, required this.profile, this.previous});

  final Measurement m;
  final Profile profile;
  final Measurement? previous;

  @override
  Widget build(BuildContext context) {
    String? delta(double? now, double? before) {
      if (now == null || before == null) return null;
      final d = now - before;
      if (d.abs() < 0.05) return null;
      return '${d > 0 ? '+' : '−'}${fmtNum(d.abs())}';
    }

    final items = <_Metric>[
      _Metric('وزن', fmtNum(m.weight), 'کیلوگرم', delta(m.weight, previous?.weight)),
      _Metric('BMI', fmtNum(m.bmi(profile.heightCm)), '', null),
      _Metric('چربی بدن', fmtNum(m.fatPct), '٪', delta(m.fatPct, previous?.fatPct)),
      _Metric('آب بدن', fmtNum(m.waterPct), '٪', null),
      _Metric('عضله', fmtNum(m.muscle), '٪', delta(m.muscle, previous?.muscle)),
      _Metric('توده‌ی استخوان', fmtNum(m.bone), 'کیلوگرم', null),
      _Metric('متابولیسم پایه (BMR)', fmtNum(m.bmrKcal, 0), 'کیلوکالری', null),
      _Metric('متابولیسم فعال (AMR)*', fmtNum(m.amr(profile.activity), 0), 'کیلوکالری', null),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 2.1,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          children: [for (final i in items) _tile(context, i)],
        ),
        const SizedBox(height: 4),
        Text('* AMR از روی BMR و سطح فعالیت تخمین زده می‌شود.',
            style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _tile(BuildContext context, _Metric i) {
    final t = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(i.label, style: t.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(i.value, style: t.titleLarge),
                const SizedBox(width: 4),
                Text(i.unit, style: t.bodySmall),
                const Spacer(),
                if (i.delta != null) Text(i.delta!, style: t.bodySmall),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric {
  _Metric(this.label, this.value, this.unit, this.delta);
  final String label;
  final String value;
  final String unit;
  final String? delta;
}
