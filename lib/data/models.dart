/// Activity factors used to estimate AMR from BMR (levels 1..5).
const activityFactors = [1.2, 1.375, 1.55, 1.725, 1.9];

const activityDescriptions = [
  '۱ - بدون فعالیت',
  '۲ - فعالیت کم (پیاده‌روی، باغبانی سبک)',
  '۳ - متوسط (۲ تا ۴ بار در هفته، ۳۰ دقیقه)',
  '۴ - زیاد (۴ تا ۶ بار در هفته، ۳۰ دقیقه)',
  '۵ - بسیار زیاد (تمرین شدید روزانه، حداقل ۱ ساعت)',
];

class Profile {
  Profile({
    required this.id,
    required this.name,
    required this.initials,
    required this.birthYear,
    required this.birthMonth,
    required this.birthDay,
    required this.heightCm,
    required this.male,
    required this.activity,
    this.slot,
    this.consent,
    this.needsSync = true,
  });

  final String id;
  String name;
  String initials;
  // Gregorian date of birth (the UI shows it in the Jalali calendar).
  int birthYear;
  int birthMonth;
  int birthDay;
  int heightCm;
  bool male;
  int activity; // 1..5
  int? slot; // user index on the scale (P-01..P-08)
  int? consent; // 4 digit consent code (0..9999)
  bool needsSync; // body data must be written to the scale

  int get age {
    final now = DateTime.now();
    var a = now.year - birthYear;
    if (now.month < birthMonth || (now.month == birthMonth && now.day < birthDay)) {
      a--;
    }
    return a;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'initials': initials,
        'by': birthYear,
        'bm': birthMonth,
        'bd': birthDay,
        'h': heightCm,
        'male': male,
        'act': activity,
        'slot': slot,
        'consent': consent,
        'needsSync': needsSync,
      };

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: j['id'] as String,
        name: j['name'] as String,
        initials: j['initials'] as String,
        birthYear: j['by'] as int,
        birthMonth: j['bm'] as int,
        birthDay: j['bd'] as int,
        heightCm: j['h'] as int,
        male: j['male'] as bool,
        activity: j['act'] as int,
        slot: j['slot'] as int?,
        consent: j['consent'] as int?,
        needsSync: (j['needsSync'] as bool?) ?? false,
      );
}

/// A stored measurement. Raw values from the scale are kept; percentages
/// and derived values are computed from them on demand.
class Measurement {
  Measurement({required this.time});

  DateTime time;
  double? weight;
  double? scaleBmi;
  double? fatPct;
  double? musclePct;
  double? muscleMass;
  double? softLean;
  double? waterMass;
  double? bmrKcal;
  double? impedance;
  double? waterPctDirect; // when the scale reports water as a percentage
  double? boneDirect; // when the scale reports bone mass directly
  bool manual = false; // entered by hand
  String? estimate; // 'bia' = from impedance, 'bmi' = from BMI only

  void mergeFrom(Measurement o) {
    weight = o.weight ?? weight;
    scaleBmi = o.scaleBmi ?? scaleBmi;
    fatPct = o.fatPct ?? fatPct;
    musclePct = o.musclePct ?? musclePct;
    muscleMass = o.muscleMass ?? muscleMass;
    softLean = o.softLean ?? softLean;
    waterMass = o.waterMass ?? waterMass;
    bmrKcal = o.bmrKcal ?? bmrKcal;
    impedance = o.impedance ?? impedance;
    waterPctDirect = o.waterPctDirect ?? waterPctDirect;
    boneDirect = o.boneDirect ?? boneDirect;
    manual = manual && o.manual;
    estimate = o.estimate ?? estimate;
  }

  double? bmi(int heightCm) {
    if (scaleBmi != null && scaleBmi! > 0) return scaleBmi;
    final w = weight;
    if (w == null || heightCm <= 0) return null;
    final h = heightCm / 100.0;
    return w / (h * h);
  }

  double? get waterPct {
    if (waterPctDirect != null) return waterPctDirect;
    final w = weight;
    final m = waterMass;
    if (w == null || m == null || w <= 0) return null;
    return m / w * 100.0;
  }

  double? get muscle {
    if (musclePct != null) return musclePct;
    final w = weight;
    final m = muscleMass;
    if (w == null || m == null || w <= 0) return null;
    return m / w * 100.0;
  }

  /// Bone mass = lean body mass - soft lean mass.
  double? get bone {
    if (boneDirect != null) return boneDirect;
    final w = weight;
    final f = fatPct;
    final s = softLean;
    if (w == null || f == null || s == null || s <= 0) return null;
    final b = w * (1 - f / 100.0) - s;
    return (b > 0 && b < 15) ? b : null;
  }

  double? amr(int activity) {
    final b = bmrKcal;
    if (b == null) return null;
    return b * activityFactors[(activity - 1).clamp(0, 4).toInt()];
  }

  Map<String, dynamic> toJson() => {
        't': time.millisecondsSinceEpoch,
        'w': weight,
        'bmi': scaleBmi,
        'fat': fatPct,
        'mp': musclePct,
        'mm': muscleMass,
        'sl': softLean,
        'wm': waterMass,
        'bmr': bmrKcal,
        'z': impedance,
        'wp': waterPctDirect,
        'bn': boneDirect,
        'man': manual,
        'est': estimate,
      };

  static double? _d(dynamic v) => (v as num?)?.toDouble();

  factory Measurement.fromJson(Map<String, dynamic> j) =>
      Measurement(time: DateTime.fromMillisecondsSinceEpoch(j['t'] as int))
        ..weight = _d(j['w'])
        ..scaleBmi = _d(j['bmi'])
        ..fatPct = _d(j['fat'])
        ..musclePct = _d(j['mp'])
        ..muscleMass = _d(j['mm'])
        ..softLean = _d(j['sl'])
        ..waterMass = _d(j['wm'])
        ..bmrKcal = _d(j['bmr'])
        ..impedance = _d(j['z'])
        ..waterPctDirect = _d(j['wp'])
        ..boneDirect = _d(j['bn'])
        ..manual = (j['man'] as bool?) ?? false
        ..estimate = j['est'] as String?;
}
