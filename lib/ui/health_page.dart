import 'package:flutter/material.dart';

import '../data/models.dart';
import '../health/standards.dart';
import '../util/jalali.dart';

Color severityColor(BuildContext context, Severity s) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  switch (s) {
    case Severity.good:
      return dark ? Colors.green.shade300 : Colors.green.shade700;
    case Severity.info:
      return dark ? Colors.blue.shade300 : Colors.blue.shade700;
    case Severity.warn:
      return dark ? Colors.orange.shade300 : Colors.orange.shade800;
    case Severity.alert:
      return dark ? Colors.red.shade300 : Colors.red.shade700;
  }
}

IconData severityIcon(Severity s) {
  switch (s) {
    case Severity.good:
      return Icons.check_circle_outline;
    case Severity.info:
      return Icons.info_outline;
    case Severity.warn:
      return Icons.warning_amber_rounded;
    case Severity.alert:
      return Icons.error_outline;
  }
}

/// Compact card for the home page: shows warnings, links to [HealthPage].
class HealthSummaryCard extends StatelessWidget {
  const HealthSummaryCard({super.key, required this.profile, required this.newestFirst});

  final Profile profile;
  final List<Measurement> newestFirst;

  @override
  Widget build(BuildContext context) {
    if (newestFirst.isEmpty) return const SizedBox.shrink();
    final items = assess(newestFirst.first, profile);
    final trend = analyzeTrend(newestFirst);
    final problems = items
        .where((a) => a.severity == Severity.warn || a.severity == Severity.alert)
        .toList();
    final trendBad = trend != null && trend.severity == Severity.warn;
    final allGood = problems.isEmpty && !trendBad;
    final color = severityColor(context, allGood ? Severity.good : Severity.warn);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => HealthPage(profile: profile, newestFirst: newestFirst),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(allGood ? Icons.verified_outlined : Icons.warning_amber_rounded, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      allGood
                          ? 'همه‌ی شاخص‌ها در محدوده‌ی استاندارد'
                          : faDigits('${problems.length + (trendBad ? 1 : 0)} مورد نیاز به توجه'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color),
                    ),
                  ),
                  const Icon(Icons.chevron_left),
                ],
              ),
              for (final a in problems)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(faDigits('• ${a.title}: ${a.valueText} (${a.status})')),
                ),
              if (trendBad)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(faDigits('• روند: ${trend!.text.split('\n').first}')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class HealthPage extends StatelessWidget {
  const HealthPage({super.key, required this.profile, required this.newestFirst});

  final Profile profile;
  final List<Measurement> newestFirst;

  @override
  Widget build(BuildContext context) {
    final last = newestFirst.first;
    final items = assess(last, profile);
    final trend = analyzeTrend(newestFirst);
    final shortNote = shortTermNote(newestFirst);
    final t = Theme.of(context).textTheme;
    final age = profile.age;
    final hw = healthyWeightRange(profile.heightCm);

    return Scaffold(
      appBar: AppBar(title: const Text('وضعیت سلامت')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
        children: [
          Text(
            faDigits('${profile.name} · ${profile.male ? 'مرد' : 'زن'} · $age سال · قد ${profile.heightCm}'),
            style: t.titleMedium,
          ),
          Text('بر اساس اندازه‌گیری ${jalaliDateTime(last.time)}', style: t.bodySmall),
          const SizedBox(height: 12),
          for (final a in items) _assessmentCard(context, a),
          if (trend != null || shortNote != null) ...[
            const SizedBox(height: 8),
            Text('روند', style: t.titleMedium),
            const SizedBox(height: 4),
            if (trend != null)
              _noteCard(
                context,
                trend.severity,
                faDigits('مقایسه با ${trend.days} روز قبل'),
                faDigits(trend.text),
              ),
            if (shortNote != null) _noteCard(context, Severity.info, 'نوسان کوتاه‌مدت', shortNote),
          ],
          const SizedBox(height: 12),
          Text('محدوده‌های استاندارد شما', style: t.titleMedium),
          const SizedBox(height: 4),
          _rangesTable(context, 'چربی بدن (٪) — سن ${ageBandLabel(age)}', fatBands(age, profile.male), '٪'),
          _rangesTable(context, 'آب بدن (٪)', waterBands(profile.male), '٪'),
          _rangesTable(context, 'عضله (٪) — سن ${ageBandLabel(age)}', muscleBands(age, profile.male), '٪'),
          if (age >= 18) _rangesTable(context, 'BMI (معیار WHO)', bmiBands, ''),
          Card(
            child: ListTile(
              title: const Text('وزن سالم برای قد شما'),
              subtitle: Text(faDigits('${fmtNum(hw[0])} تا ${fmtNum(hw[1])} کیلوگرم (BMI ۱۸٫۵ تا ۲۴٫۹)')),
            ),
          ),
          const SizedBox(height: 12),
          Text(healthDisclaimer, style: t.bodySmall),
        ],
      ),
    );
  }

  Widget _assessmentCard(BuildContext context, Assessment a) {
    final color = severityColor(context, a.severity);
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(severityIcon(a.severity), color: color, size: 20),
                const SizedBox(width: 6),
                Text(a.title, style: t.titleSmall),
                const Spacer(),
                Text(faDigits(a.valueText), style: t.titleMedium),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(a.status, style: t.labelMedium?.copyWith(color: color)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(faDigits(a.rangeText), style: t.bodySmall),
            if (a.advice != null) ...[
              const SizedBox(height: 4),
              Text(faDigits(a.advice!), style: t.bodyMedium?.copyWith(color: color)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _noteCard(BuildContext context, Severity s, String title, String body) {
    final color = severityColor(context, s);
    return Card(
      child: ListTile(
        leading: Icon(severityIcon(s), color: color),
        title: Text(title),
        subtitle: Text(body),
      ),
    );
  }

  Widget _rangesTable(BuildContext context, String title, List<RangeBand> bands, String unit) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(faDigits(title), style: t.titleSmall),
            const SizedBox(height: 6),
            for (final b in bands)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 10, color: severityColor(context, b.severity)),
                    const SizedBox(width: 6),
                    SizedBox(width: 110, child: Text(b.label)),
                    Text(faDigits(bandText(b, unit))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
