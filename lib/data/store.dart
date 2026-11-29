import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Simple local storage on top of SharedPreferences (JSON).
class Store {
  static late SharedPreferences _p;

  static Future<void> init() async {
    _p = await SharedPreferences.getInstance();
  }

  // ---- Profiles -----------------------------------------------------------

  static List<Profile> profiles() {
    final s = _p.getString('profiles');
    if (s == null) return [];
    final list = jsonDecode(s) as List<dynamic>;
    return list.map((e) => Profile.fromJson(e as Map<String, dynamic>)).toList();
  }

  static Future<void> saveProfile(Profile p) async {
    final all = profiles();
    final i = all.indexWhere((e) => e.id == p.id);
    if (i >= 0) {
      all[i] = p;
    } else {
      all.add(p);
    }
    await _p.setString('profiles', jsonEncode(all.map((e) => e.toJson()).toList()));
  }

  static Future<void> deleteProfile(String id) async {
    final all = profiles()..removeWhere((e) => e.id == id);
    await _p.setString('profiles', jsonEncode(all.map((e) => e.toJson()).toList()));
    await _p.remove('m_$id');
    if (activeProfileId == id) await _p.remove('active');
  }

  static String? get activeProfileId => _p.getString('active');
  static Future<void> setActiveProfile(String id) => _p.setString('active', id);

  static String? get lastDeviceId => _p.getString('device');
  static Future<void> setLastDevice(String id) => _p.setString('device', id);

  // ---- Measurements -------------------------------------------------------

  static List<Measurement> measurements(String profileId) {
    final s = _p.getString('m_$profileId');
    if (s == null) return [];
    final list = jsonDecode(s) as List<dynamic>;
    final out = list.map((e) => Measurement.fromJson(e as Map<String, dynamic>)).toList();
    out.sort((a, b) => b.time.compareTo(a.time));
    return out;
  }

  static Future<void> _save(String profileId, List<Measurement> list) =>
      _p.setString('m_$profileId', jsonEncode(list.map((e) => e.toJson()).toList()));

  /// Weight and body composition arrive as separate packets; packets less
  /// than a minute apart are merged into one measurement.
  static Future<Measurement> upsert(String profileId, Measurement m) async {
    final list = measurements(profileId);
    for (final e in list) {
      if (e.time.difference(m.time).inSeconds.abs() <= 60) {
        e.mergeFrom(m);
        await _save(profileId, list);
        return e;
      }
    }
    list.add(m);
    await _save(profileId, list);
    return m;
  }

  static Future<void> deleteMeasurement(String profileId, DateTime time) async {
    final list = measurements(profileId)..removeWhere((e) => e.time == time);
    await _save(profileId, list);
  }
}
