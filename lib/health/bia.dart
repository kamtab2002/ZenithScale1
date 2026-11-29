// Body composition from weight + foot-to-foot impedance.
//
// - Fat-free mass: Wu et al., Nutr J 2015;14:52 (foot-to-foot BIA, adults
//   16-75, DXA reference, SEE 3.17 kg, impedance 325-735 ohm).
// - Fallback body fat from BMI: Deurenberg et al., Br J Nutr 1991;65:105.
// - Body water = 73.2 % of fat-free mass (Pace & Rathbun 1945).
// - BMR: Mifflin-St Jeor 1990.
// - Bone ≈ 5.21 % (men) / 4.90 % (women) of fat-free mass (heuristic).
//
// The scale sends a raw impedance code, not ohms; the conversion factor
// below is an assumption from the ha-anko-body-scale project and is not
// calibrated. All results are estimates (about ±5 percentage points of fat).

const assumedOhmPerCount = 2.56;

class BiaResult {
  BiaResult({
    required this.fatPct,
    required this.waterPct,
    required this.boneKg,
    required this.bmrKcal,
    required this.fromImpedance,
  });
  final double fatPct;
  final double waterPct;
  final double boneKg;
  final double bmrKcal;
  final bool fromImpedance; // false = BMI fallback
}

BiaResult computeBody({
  required double weightKg,
  required int? impedanceRaw,
  required int heightCm,
  required int age,
  required bool male,
}) {
  final h = heightCm / 100.0;
  final bmi = weightKg / (h * h);
  final sex = male ? 1 : 0;

  double? ffm;
  if (impedanceRaw != null && age >= 16) {
    final ohm = impedanceRaw * assumedOhmPerCount;
    if (ohm >= 325 && ohm <= 735) {
      final c = 13.055 +
          0.204 * weightKg +
          0.394 * heightCm * heightCm / ohm -
          0.136 * age +
          8.125 * sex;
      if (c >= 0.5 * weightKg && c <= 0.95 * weightKg) ffm = c;
    }
  }
  final fromImpedance = ffm != null;
  if (ffm == null) {
    var bf = age < 16
        ? 1.51 * bmi - 0.70 * age - 3.6 * sex + 1.4
        : 1.20 * bmi + 0.23 * age - 10.8 * sex - 5.4;
    bf = bf.clamp(3.0, 60.0).toDouble();
    ffm = weightKg * (1 - bf / 100.0);
  }

  final fatPct = (weightKg - ffm) / weightKg * 100.0;
  final waterPct = ffm * 0.732 / weightKg * 100.0;
  final boneKg = ffm * (male ? 0.0521 : 0.0490);
  final bmr = 10 * weightKg + 6.25 * heightCm - 5 * age + (male ? 5 : -161);

  return BiaResult(
    fatPct: fatPct,
    waterPct: waterPct,
    boneKg: boneKg,
    bmrKcal: bmr,
    fromImpedance: fromImpedance,
  );
}
