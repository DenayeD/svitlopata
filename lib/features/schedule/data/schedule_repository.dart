import 'dart:async';

import 'package:dio/dio.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';
import 'package:svitlopata/features/schedule/data/schedule_api.dart';
import 'package:svitlopata/features/schedule/data/schedule_cache.dart';

class ScheduleDisplay {
  const ScheduleDisplay({
    required this.snapshot,
    required this.isCached,
    this.refreshError,
  });

  final ScheduleSnapshot snapshot;
  final bool isCached;
  final String? refreshError;
}

class ScheduleRepository {
  const ScheduleRepository({required this.api, required this.cache});

  final ScheduleApi api;
  final ScheduleCache cache;

  Future<ScheduleDisplay> load({
    required String subqueue,
    required String date,
  }) async {
    final cached = await cache.read(subqueue: subqueue, date: date);
    if (cached != null) {
      unawaited(refresh(subqueue: subqueue, date: date).catchError((
        Object error,
      ) {
        return ScheduleDisplay(
          snapshot: cached,
          isCached: true,
          refreshError: 'Не вдалося оновити графік.',
        );
      }));
      return ScheduleDisplay(
        snapshot: cached,
        isCached: true,
        refreshError: 'Показано збережений графік. Перевіряємо оновлення.',
      );
    }
    return refresh(subqueue: subqueue, date: date);
  }

  Future<List<ScheduleDisplay>> loadBatch({
    required List<String> subqueues,
    required String date,
  }) async {
    final unique = subqueues.toSet().toList(growable: false);
    if (unique.length > 12) {
      throw ArgumentError.value(subqueues, 'subqueues');
    }
    final cachedDisplays = <ScheduleDisplay>[];
    for (final subqueue in unique) {
      final cached = await cache.read(subqueue: subqueue, date: date);
      if (cached != null) {
        cachedDisplays.add(ScheduleDisplay(
          snapshot: cached,
          isCached: true,
          refreshError: 'Показано збережений графік.',
        ));
      }
    }

    try {
      final items = await api.fetchSchedules(
        subqueues: unique,
        date: date,
      );
      final result = <ScheduleDisplay>[];
      for (final item in items) {
        final schedule = item.schedule;
        if (schedule != null) {
          await cache.write(schedule);
          result.add(ScheduleDisplay(snapshot: schedule, isCached: false));
        } else {
        ScheduleDisplay? cached;
        for (final display in cachedDisplays) {
          if (display.snapshot.subqueue == item.subqueue) {
            cached = display;
            break;
          }
        }
          if (cached != null) {
            result.add(cached);
          }
        }
      }
      return result;
    } on DioException {
      if (cachedDisplays.isNotEmpty) {
        return cachedDisplays;
      }
      rethrow;
    }
  }

  Future<ScheduleDisplay> refresh({
    required String subqueue,
    required String date,
  }) async {
    final cached = await cache.read(subqueue: subqueue, date: date);
    try {
      final fresh = await api.fetchSchedule(subqueue: subqueue, date: date);
      await cache.write(fresh);
      return ScheduleDisplay(snapshot: fresh, isCached: false);
    } on DioException catch (error) {
      if (cached == null) {
        rethrow;
      }
      return ScheduleDisplay(
        snapshot: cached,
        isCached: true,
        refreshError: _friendlyNetworkError(error),
      );
    } on FormatException {
      if (cached == null) {
        rethrow;
      }
      return ScheduleDisplay(
        snapshot: cached,
        isCached: true,
        refreshError: 'Не вдалося прочитати оновлений графік.',
      );
    }
  }

  static String _friendlyNetworkError(DioException error) {
    if (error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return 'Немає зв’язку. Показано збережений графік.';
    }
    final data = error.response?.data;
    if (data is Map<String, dynamic> && data['error'] is String) {
      return '${data['error']} Показано збережений графік.';
    }
    return 'Не вдалося оновити графік. Показано збережені дані.';
  }
}
