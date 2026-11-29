// Unit tests for the Senssun protocol, measurement math, standards and Jalali dates.
import 'package:zenith_app/ble/broadcast_protocol.dart';
import 'package:zenith_app/ble/senssun_protocol.dart';
import 'package:zenith_app/health/bia.dart';
import 'package:zenith_app/data/models.dart';
import 'package:zenith_app/health/standards.dart';
import 'package:zenith_app/report/report_stats.dart';
import 'package:zenith_app/util/jalali.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Senssun protocol', () {
    test('stable weight frame', () {
      // FF A5 | 02 E9 (74.5 kg) | 00 00 | AA
      final f = Senssun.parse([0xFF, 0xA5, 0x02, 0xE9, 0x00, 0x00, 0xAA, 0x00])!;
      expect(f.kind, SenssunKind.weightStable);
      expect(f.a, closeTo(74.5, 1e-9));
    });

    test('live weight, fat/water, muscle/bone, kcal, error', () {
      expect(Senssun.parse([0xFF, 0xA5, 0x02, 0xE0, 0, 0, 0xA0])!.kind, SenssunKind.weightLive);
      final fw = Senssun.parse([0xFF, 0xA5, 0x00, 0xFA, 0x02, 0x08, 0xB0])!;
      expect(fw.kind, SenssunKind.fatWater);
      expect(fw.a, closeTo(25.0, 1e-9));
      expect(fw.b, closeTo(52.0, 1e-9));
      // bone is little-endian: 0x1E 0x00 -> 3.0 kg
      final mb = Senssun.parse([0xFF, 0xA5, 0x01, 0x90, 0x1E, 0x00, 0xC0])!;
      expect(mb.a, closeTo(40.0, 1e-9));
      expect(mb.b, closeTo(3.0, 1e-9));
      final k = Senssun.parse([0xFF, 0xA5, 0x07, 0x08, 0, 0, 0xD0])!;
      expect(k.a, 1800);
      expect(Senssun.parse([0xFF, 0xA5, 0, 0, 0, 0, 0xBE])!.kind, SenssunKind.error);
    });

    test('foreign packets are ignored', () {
      expect(Senssun.parse([0x01, 0x02]), isNull);
      expect(Senssun.parse([0xFF, 0xA5, 0, 0, 0, 0, 0x55]), isNull);
      expect(Senssun.parse([0xA5, 0x02, 0xE9, 0, 0, 0xAA, 0]), isNull);
    });

    test('commands with checksum', () {
      final u = Senssun.userCommand(userId: 1, male: true, age: 35, heightCm: 180);
      expect(u, [0xA5, 0x10, 0xF1, 35, 180, 0, 0, (0x10 + 0xF1 + 35 + 180) & 0xff, 0]);
      final d = Senssun.dateCommand(DateTime(2026, 11, 29)); // day 333
      expect(d, [0xA5, 0x30, 26, 0x01, 0x4D, 0, 0, (0x30 + 26 + 0x01 + 0x4D) & 0xff, 0]);
      final t = Senssun.timeCommand(DateTime(2026, 1, 1, 15, 20, 5));
      expect(t, [0xA5, 0x31, 15, 20, 5, 0, 0, (0x31 + 15 + 20 + 5) & 0xff, 0]);
      expect(Senssun.userCommand(userId: 3, male: false, age: 30, heightCm: 165)[2], 0x03);
    });

    test('hex helper', () {
      expect(hex([0xff, 0x0a, 1]), 'FF 0A 01');
    });
  });

  group('Senssun broadcast (IF_B7)', () {
    List<int> payload({required int w100, int z = 0, int status = 0xA1}) {
      final d = List<int>.filled(17, 0);
      d[10] = (w100 >> 8) & 0xff;
      d[11] = w100 & 0xff;
      d[13] = z;
      d[14] = status;
      return d;
    }

    test('stable advert with impedance', () {
      final f = SenssunBroadcast.parse({0x1234: payload(w100: 0x1FB8, z: 165)})!;
      expect(f.weightKg, closeTo(81.20, 1e-9));
      expect(f.impedanceRaw, 165);
      expect(f.stable, isTrue);
      expect(f.companyId, 0x1234);
    });

    test('settling advert and no foot contact', () {
      final s = SenssunBroadcast.parse({1: payload(w100: 7450, status: 0x01)})!;
      expect(s.stable, isFalse);
      expect(s.weightKg, closeTo(74.5, 1e-9));
      expect(SenssunBroadcast.parse({1: payload(w100: 7450, z: 0)})!.impedanceRaw, isNull);
    });

    test('foreign adverts are rejected', () {
      expect(SenssunBroadcast.parse({1: payload(w100: 7450, status: 0x33)}), isNull);
      expect(SenssunBroadcast.parse({1: List<int>.filled(10, 1)}), isNull);
      expect(SenssunBroadcast.parse({1: payload(w100: 65000)}), isNull);
      // with the scale's name any status is accepted
      expect(SenssunBroadcast.parse({1: payload(w100: 7450, status: 0x33)}, name: 'IF_B7'), isNotNull);
    });

    test('weigh-in assembler', () {
      final a = WeighInAssembler();
      final t0 = DateTime(2026, 11, 29, 18);
      BroadcastFrame fr(double w, {int? z, bool stable = true}) => BroadcastFrame(w, z, stable, 1);
      expect(a.add(fr(70, stable: false), t0), isNull);
      expect(a.add(fr(74.5, z: 160), t0.add(const Duration(seconds: 1))), isNull);
      expect(a.add(fr(74.5, z: 165), t0.add(const Duration(seconds: 2))), isNull);
      final done = a.add(fr(74.55), t0.add(const Duration(seconds: 3)))!;
      expect(done.weightKg, closeTo(74.55, 1e-9));
      expect(done.impedanceRaw, 165);
      // repeats right after are ignored
      expect(a.add(fr(74.5), t0.add(const Duration(seconds: 4))), isNull);
      expect(a.tick(t0.add(const Duration(seconds: 20))), isNull);
      // quiet scale: one stable frame is used after the timeout
      final b = WeighInAssembler();
      expect(b.add(fr(60), t0), isNull);
      expect(b.tick(t0.add(const Duration(seconds: 2))), isNull);
      expect(b.tick(t0.add(const Duration(seconds: 5)))!.weightKg, 60);
    });
  });

  group('BIA', () {
    test('impedance route (Wu et al.)', () {
      final r = computeBody(weightKg: 71.65, impedanceRaw: 165, heightCm: 175, age: 35, male: true);
      expect(r.fromImpedance, isTrue);
      expect(r.fatPct, closeTo(16.81, 0.01));
      expect(r.waterPct, closeTo(60.89, 0.01));
      expect(r.boneKg, closeTo(3.105, 0.001));
      expect(r.bmrKcal, closeTo(1640.25, 0.01));
    });

    test('BMI fallback (Deurenberg) without impedance', () {
      final r = computeBody(weightKg: 60, impedanceRaw: null, heightCm: 165, age: 30, male: false);
      expect(r.fromImpedance, isFalse);
      expect(r.fatPct, closeTo(27.95, 0.01));
      expect(r.bmrKcal, closeTo(1320.25, 0.01));
    });

    test('out-of-range impedance falls back', () {
      final r = computeBody(weightKg: 70, impedanceRaw: 50, heightCm: 175, age: 35, male: true);
      expect(r.fromImpedance, isFalse);
    });
  });

  group('Measurement direct values', () {
    test('water % and bone from the scale win over computed ones', () {
      final m = Measurement(time: DateTime(2026, 11, 29))
        ..weight = 80
        ..fatPct = 25
        ..waterPctDirect = 52
        ..boneDirect = 3.1;
      expect(m.waterPct, 52);
      expect(m.bone, 3.1);
      final back = Measurement.fromJson(m.toJson());
      expect(back.waterPct, 52);
      expect(back.bone, 3.1);
      expect(back.manual, isFalse);
    });
  });

  group('Jalali', () {
    test('known dates', () {
      expect(gregorianToJalali(2026, 3, 21), [1405, 1, 1]);
      expect(gregorianToJalali(2026, 11, 29), [1405, 9, 8]);
      expect(jalaliToGregorian(1357, 11, 22), [1979, 2, 11]);
    });

    test('round trip 1930..2090', () {
      var d = DateTime.utc(1930, 1, 1);
      final end = DateTime.utc(2090, 1, 1);
      while (d.isBefore(end)) {
        final j = gregorianToJalali(d.year, d.month, d.day);
        expect(jalaliToGregorian(j[0], j[1], j[2]), [d.year, d.month, d.day]);
        d = d.add(const Duration(days: 1));
      }
    });

    test('Persian digits', () {
      expect(faDigits('80.5 kg.'), '۸۰٫۵ kg.');
    });
  });

  group('Report', () {
    Measurement m(DateTime t, double w) => Measurement(time: t)..weight = w;

    test('filterRange is inclusive by day and sorted oldest first', () {
      final all = [
        m(DateTime(2026, 11, 30, 7), 79.0),
        m(DateTime(2026, 11, 20, 23, 59), 80.0),
        m(DateTime(2026, 11, 10, 0, 0), 81.0),
        m(DateTime(2026, 11, 9, 23, 59), 82.0),
      ];
      final r = filterRange(all, DateTime(2026, 11, 10, 15), DateTime(2026, 11, 20));
      expect(r.map((e) => e.weight), [81.0, 80.0]);
    });

    test('computeStat', () {
      final asc = [
        m(DateTime(2026, 11, 1), 82.0),
        Measurement(time: DateTime(2026, 11, 2)), // no weight
        m(DateTime(2026, 11, 3), 80.0),
        m(DateTime(2026, 11, 4), 81.0),
      ];
      final s = computeStat(asc, (e) => e.weight)!;
      expect(s.first, 82.0);
      expect(s.last, 81.0);
      expect(s.min, 80.0);
      expect(s.max, 82.0);
      expect(s.avg, closeTo(81.0, 1e-9));
      expect(s.change, -1.0);
      expect(s.count, 3);
      expect(computeStat(asc, (e) => e.fatPct), isNull);
    });
  });

  group('Standards', () {
    Profile prof({required int age, bool male = true, int h = 180}) {
      final now = DateTime.now();
      return Profile(
        id: 'x', name: 'x', initials: 'X',
        birthYear: now.year - age, birthMonth: 1, birthDay: 1,
        heightCm: h, male: male, activity: 3,
      );
    }

    test('fat bands follow the manual table', () {
      // man 30-39: low <14, normal 14-19, medium 19.1-24, high >24
      expect(classify(fatBands(35, true), 13.9)!.label, 'پایین');
      expect(classify(fatBands(35, true), 14.0)!.label, 'طبیعی');
      expect(classify(fatBands(35, true), 19.0)!.label, 'طبیعی');
      expect(classify(fatBands(35, true), 19.1)!.label, 'متوسط');
      expect(classify(fatBands(35, true), 24.0)!.label, 'متوسط');
      expect(classify(fatBands(35, true), 24.1)!.label, 'بالا');
      // woman 70+: normal 23-28
      expect(classify(fatBands(75, false), 27.5)!.label, 'طبیعی');
      // computed (non 0.1-step) values never fall in a gap
      for (var v = 5.0; v < 50; v += 0.013) {
        expect(classify(fatBands(42, false), v), isNotNull);
        expect(classify(muscleBands(42, false), v), isNotNull);
        expect(classify(waterBands(true), v + 20), isNotNull);
        expect(classify(bmiBands, v), isNotNull);
      }
    });

    test('muscle / water / BMI', () {
      expect(classify(muscleBands(25, true), 41.9)!.label, 'پایین');
      expect(classify(muscleBands(25, true), 50.0)!.label, 'طبیعی');
      expect(classify(muscleBands(25, false), 39.5)!.label, 'بالا');
      expect(classify(waterBands(false), 44.9)!.label, 'کم');
      expect(classify(waterBands(false), 52)!.label, 'خوب');
      expect(classify(bmiBands, 24.9)!.label, 'طبیعی');
      expect(classify(bmiBands, 25.0)!.label, 'اضافه وزن');
      final hw = healthyWeightRange(180);
      expect(hw[0], closeTo(59.94, 0.01));
      expect(hw[1], closeTo(80.68, 0.01));
    });

    test('assess produces warnings', () {
      final m = Measurement(time: DateTime(2026, 11, 29))
        ..weight = 95
        ..fatPct = 28
        ..waterMass = 45
        ..musclePct = 38;
      final a = assess(m, prof(age: 35));
      String status(String title) => a.firstWhere((e) => e.title == title).status;
      expect(status('BMI'), 'اضافه وزن');
      expect(status('چربی بدن'), 'بالا');
      expect(status('آب بدن'), 'کم'); // 47.4 %
      expect(status('عضله'), 'پایین');
      expect(a.firstWhere((e) => e.title == 'BMI').advice, contains('14.3'));
      // under 18: no adult BMI category
      expect(assess(m, prof(age: 15)).firstWhere((e) => e.title == 'BMI').severity, Severity.info);
    });

    test('trend rules', () {
      Measurement mm(int day, double w, double f) =>
          Measurement(time: DateTime(2026, 11, day))..weight = w..fatPct = f;
      // weight and fat down -> fat loss (good)
      var t = analyzeTrend([mm(29, 80, 24), mm(15, 81, 25)])!;
      expect(t.severity, Severity.good);
      expect(t.days, 14);
      // weight down, fat up -> water loss (warn)
      t = analyzeTrend([mm(29, 80, 25.5), mm(15, 81, 25)])!;
      expect(t.severity, Severity.warn);
      // too recent reference only -> null
      expect(analyzeTrend([mm(29, 80, 24), mm(27, 81, 25)]), isNull);
    });
  });
}
