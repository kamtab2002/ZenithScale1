// Reference ranges and assessments.
//
// Body fat, body water and muscle ranges are taken from the reference
// tables published in the Beurer BF 720 manual, by age band and gender.
// BMI categories follow the WHO adult classification. Trend rules follow the
// manual's "تحلیل زمانی نتایج" section.

import '../data/models.dart';

enum Severity { good, info, warn, alert }

class Assessment {
  Assessment({
    required this.title,
    required this.valueText,
    required this.status,
    required this.severity,
    required this.rangeText,
    this.advice,
  });

  final String title;
  final String valueText;
  final String status; // short label, e.g. «طبیعی»
  final Severity severity;
  final String rangeText; // the personal reference range
  final String? advice;
}

/// One band of a reference table.
class RangeBand {
  const RangeBand(this.label, this.min, this.max, this.severity);
  final String label;
  final double? min; // inclusive, null = open
  final double? max; // inclusive, null = open
  final Severity severity;

  bool contains(double v) =>
      (min == null || v >= min! - 0.05) && (max == null || v <= max! + 0.05);
}

// Age bands used by the manual: 10-14, 15-19, 20-29, 30-39 … 70-100.
int _ageIndex(int age) {
  if (age < 15) return 0;
  if (age < 20) return 1;
  if (age < 70) return 2 + (age - 20) ~/ 10;
  return 7;
}

const _ageLabels = ['۱۰ تا ۱۴', '۱۵ تا ۱۹', '۲۰ تا ۲۹', '۳۰ تا ۳۹', '۴۰ تا ۴۹', '۵۰ تا ۵۹', '۶۰ تا ۶۹', '۷۰ به بالا'];

String ageBandLabel(int age) => _ageLabels[_ageIndex(age)];

// ---- Body fat % (manual table) -------------------------------------------
// low: < lowMax, normal: lowMax..normalMax, medium: ..mediumMax, high: above.
const _fatMen = [
  [11.0, 16.0, 21.0], [12.0, 17.0, 22.0], [13.0, 18.0, 23.0], [14.0, 19.0, 24.0],
  [15.0, 20.0, 25.0], [16.0, 21.0, 26.0], [17.0, 22.0, 27.0], [18.0, 23.0, 28.0],
];
const _fatWomen = [
  [16.0, 21.0, 26.0], [17.0, 22.0, 27.0], [18.0, 23.0, 28.0], [19.0, 24.0, 29.0],
  [20.0, 25.0, 30.0], [21.0, 26.0, 31.0], [22.0, 27.0, 32.0], [23.0, 28.0, 33.0],
];

List<RangeBand> fatBands(int age, bool male) {
  final r = (male ? _fatMen : _fatWomen)[_ageIndex(age)];
  return [
    RangeBand('پایین', null, r[0] - 0.1, Severity.warn),
    RangeBand('طبیعی', r[0], r[1], Severity.good),
    RangeBand('متوسط', r[1] + 0.1, r[2], Severity.info),
    RangeBand('بالا', r[2] + 0.1, null, Severity.alert),
  ];
}

// ---- Muscle % (manual table) ---------------------------------------------
const _muscleMen = [
  [44.0, 57.0], [43.0, 56.0], [42.0, 54.0], [41.0, 52.0],
  [40.0, 50.0], [39.0, 48.0], [38.0, 47.0], [37.0, 46.0],
];
const _muscleWomen = [
  [36.0, 43.0], [35.0, 41.0], [34.0, 39.0], [33.0, 38.0],
  [31.0, 36.0], [29.0, 34.0], [28.0, 33.0], [27.0, 32.0],
];

List<RangeBand> muscleBands(int age, bool male) {
  final r = (male ? _muscleMen : _muscleWomen)[_ageIndex(age)];
  return [
    RangeBand('پایین', null, r[0] - 0.1, Severity.warn),
    RangeBand('طبیعی', r[0], r[1], Severity.good),
    RangeBand('بالا', r[1] + 0.1, null, Severity.good),
  ];
}

// ---- Body water % (manual table, all ages 10-100) --------------------------
List<RangeBand> waterBands(bool male) {
  final lo = male ? 50.0 : 45.0;
  final hi = male ? 65.0 : 60.0;
  return [
    RangeBand('کم', null, lo - 0.1, Severity.warn),
    RangeBand('خوب', lo, hi, Severity.good),
    RangeBand('خیلی خوب', hi + 0.1, null, Severity.good),
  ];
}

// ---- BMI (WHO, adults 18+) -------------------------------------------------
const bmiBands = [
  RangeBand('لاغری شدید', null, 15.9, Severity.alert),
  RangeBand('کمبود وزن', 16.0, 18.4, Severity.warn),
  RangeBand('طبیعی', 18.5, 24.9, Severity.good),
  RangeBand('اضافه وزن', 25.0, 29.9, Severity.warn),
  RangeBand('چاقی درجه ۱', 30.0, 34.9, Severity.alert),
  RangeBand('چاقی درجه ۲', 35.0, 39.9, Severity.alert),
  RangeBand('چاقی درجه ۳', 40.0, null, Severity.alert),
];

/// Healthy weight range for a height (BMI 18.5 – 24.9).
List<double> healthyWeightRange(int heightCm) {
  final h = heightCm / 100.0;
  return [18.5 * h * h, 24.9 * h * h];
}

RangeBand? classify(List<RangeBand> bands, double v) {
  for (final b in bands) {
    if (b.contains(v)) return b;
  }
  return null;
}

String _n(double v, [int digits = 1]) {
  final s = v.toStringAsFixed(digits);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

String bandText(RangeBand b, String unit) {
  if (b.min == null) return 'کمتر از ${_n(b.max! + 0.1)}$unit';
  if (b.max == null) return 'بیشتر از ${_n(b.min! - 0.1)}$unit';
  return '${_n(b.min!)} تا ${_n(b.max!)}$unit';
}

String _normalText(List<RangeBand> bands, String unit) {
  final good = bands.where((b) => b.severity == Severity.good).toList();
  if (good.isEmpty) return '';
  final lo = good.first.min;
  final hi = good.last.max;
  if (lo != null && hi != null) return 'محدوده‌ی مطلوب: ${_n(lo)} تا ${_n(hi)}$unit';
  if (lo != null) return 'محدوده‌ی مطلوب: ${_n(lo)}$unit و بیشتر';
  return 'محدوده‌ی مطلوب: تا ${_n(hi!)}$unit';
}

/// Compares one measurement with the reference ranges for this profile.
List<Assessment> assess(Measurement m, Profile p) {
  final out = <Assessment>[];
  final age = p.age;
  final adult = age >= 18;

  // Weight / BMI
  final bmi = m.bmi(p.heightCm);
  final hw = healthyWeightRange(p.heightCm);
  if (bmi != null) {
    if (adult) {
      final b = classify(bmiBands, bmi)!;
      String? advice;
      final w = m.weight;
      if (w != null && w > hw[1]) {
        advice = 'برای رسیدن به BMI طبیعی حدود ${_n(w - hw[1])} کیلوگرم کاهش وزن لازم است.';
      } else if (w != null && w < hw[0]) {
        advice = 'برای رسیدن به BMI طبیعی حدود ${_n(hw[0] - w)} کیلوگرم افزایش وزن لازم است.';
      }
      out.add(Assessment(
        title: 'BMI',
        valueText: _n(bmi),
        status: b.label,
        severity: b.severity,
        rangeText: 'طبیعی: ۱۸٫۵ تا ۲۴٫۹  ·  وزن سالم برای قد ${p.heightCm}: '
            '${_n(hw[0])} تا ${_n(hw[1])} کیلوگرم',
        advice: advice,
      ));
    } else {
      out.add(Assessment(
        title: 'BMI',
        valueText: _n(bmi),
        status: 'نیاز به جدول سنی',
        severity: Severity.info,
        rangeText: 'دسته‌بندی BMI بزرگسالان برای زیر ۱۸ سال معتبر نیست؛ '
            'باید با منحنی رشد سن و جنسیت سنجیده شود.',
      ));
    }
  }

  // Body fat
  final fat = m.fatPct;
  if (fat != null) {
    final bands = fatBands(age, p.male);
    final b = classify(bands, fat)!;
    String? advice;
    if (b.label == 'پایین') {
      advice = 'طبق جدول مرجع، چربی خیلی پایین ممکن است برای سلامتی خطرناک باشد '
          '(در ورزشکاران حرفه‌ای طبیعی‌تر است).';
    } else if (b.label == 'بالا') {
      advice = 'چربی بدن بالاتر از محدوده‌ی سنی شماست. ترکیب رژیم غذایی با '
          'فعالیت بدنی و تمرین قدرتی توصیه می‌شود.';
    } else if (b.label == 'متوسط') {
      advice = 'کمی بالاتر از محدوده‌ی طبیعی.';
    }
    out.add(Assessment(
      title: 'چربی بدن',
      valueText: '${_n(fat)}٪',
      status: b.label,
      severity: b.severity,
      rangeText: '${_normalText(bands, '٪')} (سن ${ageBandLabel(age)}، ${p.male ? 'مرد' : 'زن'})',
      advice: advice,
    ));
  }

  // Body water
  final water = m.waterPct;
  if (water != null) {
    final bands = waterBands(p.male);
    final b = classify(bands, water)!;
    out.add(Assessment(
      title: 'آب بدن',
      valueText: '${_n(water)}٪',
      status: b.label,
      severity: b.severity,
      rangeText: _normalText(bands, '٪'),
      advice: b.severity == Severity.warn
          ? (fat != null && classify(fatBands(age, p.male), fat)!.label == 'بالا'
              ? 'چربی بدن آب کمی دارد؛ با چربی بالا، آب بدن معمولاً کمتر از استاندارد است.'
              : 'آب بدن کمتر از محدوده است. نوشیدن آب کافی را در نظر بگیرید.')
          : null,
    ));
  }

  // Muscle
  final muscle = m.muscle;
  if (muscle != null) {
    final bands = muscleBands(age, p.male);
    final b = classify(bands, muscle)!;
    out.add(Assessment(
      title: 'عضله',
      valueText: '${_n(muscle)}٪',
      status: b.label,
      severity: b.severity,
      rangeText: '${_normalText(bands, '٪')} (سن ${ageBandLabel(age)})',
      advice: b.severity == Severity.warn
          ? 'درصد عضله پایین است. تمرین قدرتی و پروتئین کافی به افزایش آن کمک می‌کند.'
          : null,
    ));
  }

  // Bone: the manual gives no reference values.
  final bone = m.bone;
  if (bone != null) {
    out.add(Assessment(
      title: 'توده‌ی استخوان',
      valueText: '${_n(bone)} کیلوگرم',
      status: 'بدون مرجع',
      severity: Severity.info,
      rangeText: 'برای توده‌ی استخوان مقدار استاندارد پذیرفته‌شده‌ای وجود ندارد و '
          'نباید آن را با تراکم استخوان اشتباه گرفت.',
    ));
  }

  // Energy
  final bmr = m.bmrKcal;
  final amr = m.amr(p.activity);
  if (bmr != null && amr != null) {
    out.add(Assessment(
      title: 'کالری روزانه',
      valueText: '${_n(amr, 0)} کیلوکالری',
      status: 'راهنما',
      severity: Severity.info,
      rangeText: 'برای حفظ وزن فعلی حدود ${_n(amr, 0)} کیلوکالری در روز (AMR). '
          'دریافت طولانی‌مدت کمتر از ${_n(bmr, 0)} کیلوکالری (BMR) به سلامتی آسیب می‌زند.',
    ));
  }

  return out;
}

// ---- Trend (manual: «تحلیل زمانی نتایج») -----------------------------------

class TrendResult {
  TrendResult(this.text, this.severity, this.days, this.dWeight, this.dFat);
  final String text;
  final Severity severity;
  final int days;
  final double dWeight;
  final double? dFat;
}

/// [newestFirst] as returned by Store. Compares the latest measurement with
/// one about two weeks earlier (at least 5 days, at most 60 days).
TrendResult? analyzeTrend(List<Measurement> newestFirst) {
  if (newestFirst.length < 2) return null;
  final last = newestFirst.first;
  final w1 = last.weight;
  if (w1 == null) return null;

  Measurement? ref;
  var bestDiff = 1 << 30;
  for (final m in newestFirst.skip(1)) {
    final days = last.time.difference(m.time).inHours / 24.0;
    if (days < 5 || days > 60 || m.weight == null) continue;
    final diff = (days - 14).abs().round();
    if (diff < bestDiff) {
      bestDiff = diff;
      ref = m;
    }
  }
  if (ref == null) return null;

  final days = (last.time.difference(ref.time).inHours / 24.0).round();
  final dw = w1 - ref.weight!;
  final f1 = last.fatPct;
  final f0 = ref.fatPct;
  final df = (f1 != null && f0 != null) ? f1 - f0 : null;

  final perWeekPct = (dw.abs() / ref.weight!) * 100 / (days / 7.0);
  String text;
  Severity sev;

  if (dw.abs() < 0.3 && (df == null || df.abs() < 0.3)) {
    text = 'وزن و چربی در $days روز گذشته تقریباً ثابت مانده است.';
    sev = Severity.good;
  } else if (df == null) {
    text = 'وزن در $days روز گذشته ${dw > 0 ? 'افزایش' : 'کاهش'} داشته '
        '(${dw > 0 ? '+' : '−'}${_n(dw.abs())} کیلوگرم).';
    sev = Severity.info;
  } else if (dw < 0 && df < -0.2) {
    text = 'وزن و درصد چربی هر دو کاهش یافته‌اند؛ در حال از دست دادن چربی هستید و رژیم مؤثر بوده است.';
    sev = Severity.good;
  } else if (dw < 0) {
    text = 'وزن کم شده اما درصد چربی ثابت مانده یا بالا رفته؛ احتمالاً بیشتر آب از دست رفته '
        '(مثلاً بعد از ورزش، سونا یا رژیم سریع).';
    sev = Severity.warn;
  } else if (df <= 0.2) {
    text = 'وزن بالا رفته اما درصد چربی ثابت مانده یا کم شده؛ ممکن است توده‌ی عضلانی ساخته باشید.';
    sev = Severity.good;
  } else {
    text = 'وزن و درصد چربی هر دو افزایش یافته‌اند.';
    sev = Severity.warn;
  }

  if (perWeekPct > 1.5) {
    text = '$text\nسرعت تغییر وزن زیاد است (بیش از ۱٫۵٪ وزن در هفته).';
    if (sev != Severity.alert) sev = Severity.warn;
  }

  return TrendResult(text, sev, days, dw, df);
}

/// Short-term note: changes within a few days are mostly body water.
String? shortTermNote(List<Measurement> newestFirst) {
  if (newestFirst.length < 2) return null;
  final a = newestFirst[0];
  final b = newestFirst[1];
  if (a.weight == null || b.weight == null) return null;
  final days = a.time.difference(b.time).inHours / 24.0;
  if (days > 3) return null;
  if ((a.weight! - b.weight!).abs() < 1.0) return null;
  return 'تغییر بیش از ۱ کیلوگرم در کمتر از ۳ روز معمولاً به خاطر آب بدن است؛ روند بلندمدت مهم است.';
}

const healthDisclaimer =
    'این ارزیابی بر اساس جدول‌های مرجع Beurer و معیار WHO است و تقریبی است. '
    'برای کودکان زیر ۱۰ سال، ورزشکاران حرفه‌ای، بارداری، تب، دیالیز، ادم، پوکی استخوان '
    'و مصرف داروهای قلبی‌عروقی ممکن است نتایج نادرست باشد. برای تشخیص پزشکی با پزشک مشورت کنید.';
