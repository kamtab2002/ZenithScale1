import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/models.dart';
import '../health/standards.dart';
import '../util/jalali.dart';
import 'report_stats.dart';

// Layout is done left-to-right (predictable), every text is drawn RTL and
// table columns are reversed so the first column appears on the right.

const _accent = PdfColors.indigo700;

pw.Widget _t(
  String s, {
  double size = 10,
  bool bold = false,
  PdfColor? color,
  pw.TextAlign align = pw.TextAlign.right,
}) =>
    pw.Text(
      s,
      textDirection: pw.TextDirection.rtl,
      textAlign: align,
      style: pw.TextStyle(
        fontSize: size,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: color,
      ),
    );

pw.Widget _table(List<String> headers, List<List<String>> rows, {double fontSize = 9}) {
  pw.Widget cell(String s, bool header) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
        alignment: pw.Alignment.center,
        child: _t(s, size: fontSize, bold: header, align: pw.TextAlign.center),
      );

  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.indigo50),
        repeat: true,
        children: [for (final h in headers.reversed) cell(h, true)],
      ),
      for (var i = 0; i < rows.length; i++)
        pw.TableRow(
          decoration: i.isOdd ? const pw.BoxDecoration(color: PdfColors.grey100) : null,
          children: [for (final c in rows[i].reversed) cell(c, false)],
        ),
    ],
  );
}

pw.Widget _weightChart(List<Measurement> asc) {
  final pts = asc.where((m) => m.weight != null).toList();
  if (pts.length < 2) return pw.SizedBox();

  var minW = pts.map((m) => m.weight!).reduce((a, b) => a < b ? a : b);
  var maxW = pts.map((m) => m.weight!).reduce((a, b) => a > b ? a : b);
  if (maxW - minW < 1) {
    minW -= 0.5;
    maxW += 0.5;
  }
  final t0 = pts.first.time.millisecondsSinceEpoch.toDouble();
  final t1 = pts.last.time.millisecondsSinceEpoch.toDouble();
  final span = (t1 - t0) <= 0 ? 1.0 : (t1 - t0);
  const chartHeight = 150.0;

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.end,
    children: [
      _t('روند وزن (کیلوگرم)', size: 12, bold: true, color: _accent),
      pw.SizedBox(height: 6),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            height: chartHeight,
            width: 34,
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _t(fmtNum(maxW), size: 8),
                _t(fmtNum((maxW + minW) / 2), size: 8),
                _t(fmtNum(minW), size: 8),
              ],
            ),
          ),
          pw.SizedBox(width: 4),
          pw.Expanded(
            child: pw.Container(
              height: chartHeight,
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
              ),
              child: pw.CustomPaint(
                size: const PdfPoint(2000, chartHeight),
                painter: (PdfGraphics canvas, PdfPoint size) {
                  // PDF coordinates: origin at bottom-left.
                  const pad = 6.0;
                  final w = size.x - 2 * pad;
                  final h = size.y - 2 * pad;
                  double x(Measurement m) =>
                      pad + (m.time.millisecondsSinceEpoch - t0) / span * w;
                  double y(Measurement m) => pad + (m.weight! - minW) / (maxW - minW) * h;

                  canvas
                    ..setStrokeColor(PdfColors.grey300)
                    ..setLineWidth(0.4);
                  for (var i = 1; i < 4; i++) {
                    final gy = pad + h * i / 4;
                    canvas.drawLine(pad, gy, pad + w, gy);
                  }
                  canvas.strokePath();

                  canvas
                    ..setStrokeColor(_accent)
                    ..setLineWidth(1.5)
                    ..moveTo(x(pts.first), y(pts.first));
                  for (final m in pts.skip(1)) {
                    canvas.lineTo(x(m), y(m));
                  }
                  canvas.strokePath();

                  canvas.setFillColor(_accent);
                  for (final m in pts) {
                    canvas.drawEllipse(x(m), y(m), 1.8, 1.8);
                  }
                  canvas.fillPath();
                },
              ),
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 3),
      pw.Row(
        children: [
          pw.SizedBox(width: 38),
          _t(jalaliDate(pts.first.time), size: 8),
          pw.Spacer(),
          _t(jalaliDate(pts.last.time), size: 8),
        ],
      ),
    ],
  );
}

PdfColor _sevColor(Severity s) {
  switch (s) {
    case Severity.good:
      return PdfColors.green700;
    case Severity.info:
      return PdfColors.blue700;
    case Severity.warn:
      return PdfColors.orange800;
    case Severity.alert:
      return PdfColors.red700;
  }
}

pw.Widget _assessmentSection(Profile profile, List<Measurement> asc) {
  final last = asc.last;
  final items = assess(last, profile);
  final trend = analyzeTrend(asc.reversed.toList());
  final rows = <pw.Widget>[];
  for (final a in items) {
    rows.add(pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 5),
      padding: const pw.EdgeInsets.all(6),
      decoration: pw.BoxDecoration(
        border: pw.Border(right: pw.BorderSide(color: _sevColor(a.severity), width: 3)),
        color: PdfColors.grey50,
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Row(
            children: [
              _t(a.status, size: 10, bold: true, color: _sevColor(a.severity)),
              pw.Spacer(),
              _t(faDigits('${a.title}:  ${a.valueText}'), size: 10, bold: true),
            ],
          ),
          _t(faDigits(a.rangeText), size: 8, color: PdfColors.grey700),
          if (a.advice != null) _t(faDigits(a.advice!), size: 8, color: _sevColor(a.severity)),
        ],
      ),
    ));
  }
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.end,
    children: [
      _t('ارزیابی آخرین اندازه‌گیری (${jalaliDateTime(last.time)})',
          size: 12, bold: true, color: _accent),
      pw.SizedBox(height: 6),
      ...rows,
      if (trend != null) ...[
        pw.SizedBox(height: 4),
        _t(faDigits('روند (مقایسه با ${trend.days} روز قبل):'), size: 10, bold: true),
        _t(faDigits(trend.text), size: 9, color: _sevColor(trend.severity)),
      ],
      pw.SizedBox(height: 4),
      _t(healthDisclaimer, size: 7, color: PdfColors.grey600),
    ],
  );
}

String _signed(double v, int digits) {
  final s = fmtNum(v.abs(), digits);
  if (v.abs() < 0.05) return s;
  return v > 0 ? '+$s' : '−$s';
}

/// Builds the report PDF for [profile] and the measurements in [asc]
/// (oldest first, already filtered to the range [from]..[to]).
Future<Uint8List> buildReportPdf({
  required Profile profile,
  required List<Measurement> asc,
  required DateTime from,
  required DateTime to,
}) async {
  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf'));

  final doc = pw.Document(title: 'ZenithMed report', author: profile.name);
  final metrics = reportMetrics(profile);

  final summaryRows = <List<String>>[];
  for (final m in metrics) {
    final s = computeStat(asc, m.value);
    if (s == null) continue;
    final label = m.unit.isEmpty ? m.label : '${m.label} (${m.unit})';
    summaryRows.add([
      label,
      fmtNum(s.first, m.digits),
      fmtNum(s.last, m.digits),
      _signed(s.change, m.digits),
      fmtNum(s.min, m.digits),
      fmtNum(s.max, m.digits),
      fmtNum(s.avg, m.digits),
    ]);
  }

  final detailRows = <List<String>>[
    for (final m in asc.reversed)
      [
        jalaliDateTime(m.time),
        fmtNum(m.weight),
        fmtNum(m.bmi(profile.heightCm)),
        fmtNum(m.fatPct),
        fmtNum(m.waterPct),
        fmtNum(m.muscle),
        fmtNum(m.bone),
        fmtNum(m.bmrKcal, 0),
      ],
  ];

  final now = DateTime.now();

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(32, 32, 32, 28),
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      footer: (ctx) => pw.Row(
        children: [
          _t(faDigits('صفحه ${ctx.pageNumber} از ${ctx.pagesCount}'), size: 8, color: PdfColors.grey600),
          pw.Spacer(),
          _t('مقادیر ترازو تقریبی است و جایگزین معاینه‌ی پزشکی نیست.',
              size: 8, color: PdfColors.grey600),
        ],
      ),
      build: (ctx) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _t('تهیه شده: ${jalaliDateTime(now)}', size: 8, color: PdfColors.grey600),
            pw.Spacer(),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                _t('گزارش ترازوی زنیت‌مد ZTH-A6W', size: 18, bold: true, color: _accent),
                pw.SizedBox(height: 4),
                _t(profile.name, size: 13, bold: true),
                _t(faDigits('سن ${profile.age} سال  ·  قد ${profile.heightCm} سانتی‌متر  ·  '
                    '${profile.male ? 'مرد' : 'زن'}  ·  سطح فعالیت ${profile.activity}')),
                _t('بازه‌ی گزارش: ${jalaliDate(from)}  تا  ${jalaliDate(to)}'),
                _t(faDigits('تعداد اندازه‌گیری: ${asc.length}')),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Divider(color: PdfColors.grey400, thickness: 0.5),
        pw.SizedBox(height: 8),
        if (asc.isEmpty)
          _t('در این بازه اندازه‌گیری‌ای ثبت نشده است.', size: 12)
        else ...[
          _t('خلاصه', size: 12, bold: true, color: _accent),
          pw.SizedBox(height: 6),
          _table(
            ['شاخص', 'اولین', 'آخرین', 'تغییر', 'کمینه', 'بیشینه', 'میانگین'],
            summaryRows,
          ),
          pw.SizedBox(height: 16),
          _assessmentSection(profile, asc),
          pw.SizedBox(height: 16),
          _weightChart(asc),
          pw.SizedBox(height: 16),
          _t('جزئیات اندازه‌گیری‌ها', size: 12, bold: true, color: _accent),
          pw.SizedBox(height: 6),
          _table(
            ['تاریخ', 'وزن', 'BMI', 'چربی ٪', 'آب ٪', 'عضله ٪', 'استخوان', 'BMR'],
            detailRows,
            fontSize: 8,
          ),
        ],
      ],
    ),
  );

  return doc.save();
}
