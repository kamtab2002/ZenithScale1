import '../data/models.dart';

/// Summary of one metric over a date range.
class MetricStat {
  MetricStat(this.first, this.last, this.min, this.max, this.avg, this.count);
  final double first;
  final double last;
  final double min;
  final double max;
  final double avg;
  final int count;
  double get change => last - first;
}

/// A metric shown in reports.
class ReportMetric {
  const ReportMetric(this.label, this.unit, this.digits, this.value);
  final String label;
  final String unit;
  final int digits;
  final double? Function(Measurement m) value;
}

List<ReportMetric> reportMetrics(Profile p) => [
      ReportMetric('وزن', 'کیلوگرم', 1, (m) => m.weight),
      ReportMetric('BMI', '', 1, (m) => m.bmi(p.heightCm)),
      ReportMetric('چربی بدن', '٪', 1, (m) => m.fatPct),
      ReportMetric('آب بدن', '٪', 1, (m) => m.waterPct),
      ReportMetric('عضله', '٪', 1, (m) => m.muscle),
      ReportMetric('توده‌ی استخوان', 'کیلوگرم', 1, (m) => m.bone),
      ReportMetric('BMR', 'کیلوکالری', 0, (m) => m.bmrKcal),
      ReportMetric('AMR', 'کیلوکالری', 0, (m) => m.amr(p.activity)),
    ];

/// Measurements between the start of [from]'s day and the end of [to]'s day,
/// oldest first.
List<Measurement> filterRange(List<Measurement> all, DateTime from, DateTime to) {
  final start = DateTime(from.year, from.month, from.day);
  final end = DateTime(to.year, to.month, to.day).add(const Duration(days: 1));
  final out = all.where((m) => !m.time.isBefore(start) && m.time.isBefore(end)).toList();
  out.sort((a, b) => a.time.compareTo(b.time));
  return out;
}

/// [asc] must be oldest first.
MetricStat? computeStat(List<Measurement> asc, double? Function(Measurement m) f) {
  final vals = <double>[];
  for (final m in asc) {
    final v = f(m);
    if (v != null && v.isFinite) vals.add(v);
  }
  if (vals.isEmpty) return null;
  var mn = vals.first;
  var mx = vals.first;
  var sum = 0.0;
  for (final v in vals) {
    if (v < mn) mn = v;
    if (v > mx) mx = v;
    sum += v;
  }
  return MetricStat(vals.first, vals.last, mn, mx, sum / vals.length, vals.length);
}
