import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:svitlopata/features/schedule/data/schedule_api.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';

void main() {
  test('requests the schedule with the documented query parameters', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.path, '/api/v1/schedule');
          expect(options.queryParameters, {
            'subqueue': '2.1',
            'date': '2026-12-09',
            'includeImage': false,
          });
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: _response(),
            ),
          );
        },
      ),
    );

    final result = await ScheduleApi(dio)
        .fetchSchedule(subqueue: '2.1', date: '2026-12-09');

    expect(result.subqueue, '2.1');
    expect(result.statusCode, ScheduleStatus.on);
  });
}

Map<String, dynamic> _response() => {
  'date': '2026-12-09',
  'subqueue': '2.1',
  'intervals': [],
  'status': 'світло є',
  'statusCode': 'on',
  'nextChange': null,
  'totalOutageMinutes': 0,
  'scheduleHash': 'hash',
  'publishedAt': null,
  'fetchedAt': '2026-12-09T08:30:00.000Z',
  'updatedAt': '2026-12-09T08:30:00.000Z',
};
