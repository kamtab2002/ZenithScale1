import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../report/report_pdf.dart';
import '../report/report_stats.dart';
import '../util/jalali.dart';
import 'jalali_picker.dart';
import 'weight_chart.dart';

class ReportPage extends StatefulWidget {
  const ReportPage({super.key, required this.profile});
  final Profile profile;

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  late List<Measurement> _all;
  late DateTime _from;
  late DateTime _to;
  String _preset = '30';
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _all = Store.measurements(widget.profile.id);
    _to = _today();
    _from = _presetStart('30');
  }

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  void _applyPreset(String p) {
    final from = _presetStart(p);
    setState(() {
      _preset = p;
      _from = from;
      _to = _today();
    });
  }

  DateTime _presetStart(String p) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime from;
    switch (p) {
      case '7':
        from = today.subtract(const Duration(days: 6));
      case '30':
        from = today.subtract(const Duration(days: 29));
      case '90':
        from = today.subtract(const Duration(days: 89));
      case 'year':
        final j = gregorianToJalali(now.year, now.month, now.day);
        final g = jalaliToGregorian(j[0], 1, 1);
        from = DateTime(g[0], g[1], g[2]);
      default: // all
        from = _all.isEmpty ? today : _all.last.time;
    }
    return from;
  }

  Future<void> _pick(bool isFrom) async {
    final d = await showJalaliDatePicker(context, isFrom ? _from : _to);
    if (d == null) return;
    setState(() {
      _preset = '';
      if (isFrom) {
        _from = d;
        if (_to.isBefore(_from)) _to = _from;
      } else {
        _to = d;
        if (_from.isAfter(_to)) _from = _to;
      }
    });
  }

  String get _fileName {
    String g(DateTime d) {
      final j = gregorianToJalali(d.year, d.month, d.day);
      return '${j[0]}${j[1].toString().padLeft(2, '0')}${j[2].toString().padLeft(2, '0')}';
    }

    return 'report_${g(_from)}_${g(_to)}.pdf';
  }

  Future<void> _export({required bool share}) async {
    setState(() => _working = true);
    try {
      final bytes = await buildReportPdf(
        profile: widget.profile,
        asc: filterRange(_all, _from, _to),
        from: _from,
        to: _to,
      );
      if (share) {
        await Printing.sharePdf(bytes: bytes, filename: _fileName);
      } else {
        await Printing.layoutPdf(onLayout: (_) async => bytes);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطا در ساخت PDF: $e')));
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final asc = filterRange(_all, _from, _to);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('گزارش — ${p.name}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in const [
                ['7', '۷ روز'],
                ['30', '۳۰ روز'],
                ['90', '۳ ماه'],
                ['year', 'امسال'],
                ['all', 'همه'],
              ])
                ChoiceChip(
                  label: Text(e[1]),
                  selected: _preset == e[0],
                  onSelected: (_) => _applyPreset(e[0]),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pick(true),
                  icon: const Icon(Icons.event),
                  label: Text('از ${jalaliDate(_from)}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pick(false),
                  icon: const Icon(Icons.event),
                  label: Text('تا ${jalaliDate(_to)}'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(faDigits('${asc.length} اندازه‌گیری در این بازه'), style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (asc.isNotEmpty) ...[
            _summaryTable(context, p, asc),
            const SizedBox(height: 16),
            Text('روند وزن', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            WeightChart(measurements: asc.reversed.toList()),
          ],
          const SizedBox(height: 24),
          if (_working) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _working ? null : () => _export(share: true),
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('دریافت فایل PDF'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _working ? null : () => _export(share: false),
            icon: const Icon(Icons.print_outlined),
            label: const Text('پیش‌نمایش / چاپ'),
          ),
          const SizedBox(height: 8),
          Text(
            'با «دریافت فایل PDF» می‌توانید فایل را در حافظه‌ی گوشی ذخیره کنید یا در تلگرام و … بفرستید.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _summaryTable(BuildContext context, Profile p, List<Measurement> asc) {
    final t = Theme.of(context).textTheme;
    final rows = <TableRow>[
      TableRow(
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest),
        children: [
          for (final h in ['شاخص', 'اولین', 'آخرین', 'تغییر', 'میانگین'])
            Padding(
              padding: const EdgeInsets.all(6),
              child: Text(h, style: t.labelMedium, textAlign: TextAlign.center),
            ),
        ],
      ),
    ];
    for (final m in reportMetrics(p)) {
      final s = computeStat(asc, m.value);
      if (s == null) continue;
      final change = s.change.abs() < 0.05
          ? fmtNum(0, m.digits)
          : '${s.change > 0 ? '+' : '−'}${fmtNum(s.change.abs(), m.digits)}';
      rows.add(TableRow(children: [
        for (final c in [
          m.label,
          fmtNum(s.first, m.digits),
          fmtNum(s.last, m.digits),
          change,
          fmtNum(s.avg, m.digits),
        ])
          Padding(
            padding: const EdgeInsets.all(6),
            child: Text(c, style: t.bodySmall, textAlign: TextAlign.center),
          ),
      ]));
    }
    return Table(
      border: TableBorder.all(color: Theme.of(context).dividerColor, width: 0.5),
      columnWidths: const {0: FlexColumnWidth(1.6)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: rows,
    );
  }
}
