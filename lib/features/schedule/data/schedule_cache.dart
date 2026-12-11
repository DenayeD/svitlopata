import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';

class ScheduleCache {
  const ScheduleCache(this._preferences);

  final SharedPreferences _preferences;

  Future<ScheduleSnapshot?> read({
    required String subqueue,
    required String date,
  }) async {
    final jsonString = _preferences.getString(_key(subqueue, date));
    if (jsonString == null) {
      return null;
    }
    final json = jsonDecode(jsonString);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Cached schedule is not a JSON object');
    }
    return ScheduleSnapshot.fromJson(json);
  }

  Future<void> write(ScheduleSnapshot snapshot) async {
    await _preferences.setString(
      _key(snapshot.subqueue, snapshot.date),
      jsonEncode(snapshot.toJson()),
    );
  }

  static String _key(String subqueue, String date) =>
      'schedule:$subqueue:$date';
}
