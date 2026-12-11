import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/core/network/dio_provider.dart';
import 'package:svitlopata/features/schedule/data/schedule_api.dart';
import 'package:svitlopata/features/schedule/data/schedule_cache.dart';

final scheduleApiProvider = Provider<ScheduleApi>(
  (ref) => ScheduleApi(ref.watch(dioProvider)),
);

final scheduleCacheProvider = FutureProvider<ScheduleCache>((ref) async {
  final preferences = await SharedPreferences.getInstance();
  return ScheduleCache(preferences);
});
