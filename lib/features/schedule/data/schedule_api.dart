import 'package:dio/dio.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';

class ScheduleApi {
  const ScheduleApi(this._dio);

  final Dio _dio;

  Future<List<ScheduleBatchItem>> fetchSchedules({
    required List<String> subqueues,
    required String date,
  }) async {
    if (subqueues.isEmpty || subqueues.length > 12) {
      throw ArgumentError.value(subqueues, 'subqueues');
    }
    final response = await _dio.get<Object?>(
      '/api/v1/schedules',
      queryParameters: {
        'subqueues': subqueues.join(','),
        'date': date,
      },
    );
    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Expected a schedules JSON object');
    }
    final results = data['results'];
    if (results is! List) {
      throw const FormatException('Invalid batch schedules response');
    }
    return results.map((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Invalid batch schedule item');
      }
      final subqueue = item['subqueue'];
      final scheduleJson = item['schedule'];
      if (subqueue is String &&
          scheduleJson is Map<String, dynamic>) {
        return ScheduleBatchItem(
          subqueue: subqueue,
          schedule: ScheduleSnapshot.fromJson(scheduleJson),
        );
      }
      return ScheduleBatchItem(
        subqueue: subqueue is String ? subqueue : '',
        error: item['error'] is String ? item['error'] as String : null,
        code: item['code'] is String ? item['code'] as String : null,
      );
    }).toList(growable: false);
  }

  Future<ScheduleSnapshot> fetchSchedule({
    required String subqueue,
    required String date,
  }) async {
    final response = await _dio.get<Object?>(
      '/api/v1/schedule',
      queryParameters: {
        'subqueue': subqueue,
        'date': date,
        'includeImage': false,
      },
    );

    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Expected a schedule JSON object');
    }
    return ScheduleSnapshot.fromJson(data);
  }
}

class ScheduleBatchItem {
  const ScheduleBatchItem({
    required this.subqueue,
    this.schedule,
    this.error,
    this.code,
  });

  final String subqueue;
  final ScheduleSnapshot? schedule;
  final String? error;
  final String? code;
}
