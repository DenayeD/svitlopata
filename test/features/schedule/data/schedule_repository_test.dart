import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';
import 'package:svitlopata/features/schedule/data/schedule_api.dart';
import 'package:svitlopata/features/schedule/data/schedule_cache.dart';
import 'package:svitlopata/features/schedule/data/schedule_repository.dart';

void main() {
  test('returns cached data without waiting for network on app open', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final cache = ScheduleCache(preferences);
    await cache.write(ScheduleSnapshot.fromJson(_response()));

    var requests = 0;
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests++;
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError,
            ),
          );
        },
      ),
    );
    final repository = ScheduleRepository(api: ScheduleApi(dio), cache: cache);

    final display = await repository.load(subqueue: '1.1', date: '2026-12-11');

    expect(display.isCached, isTrue);
    expect(display.snapshot.scheduleHash, 'stored-hash');
    expect(requests, 0);

    final refreshed = await repository.refresh(
      subqueue: '1.1',
      date: '2026-12-11',
    );
    expect(refreshed.isCached, isTrue);
    expect(refreshed.refreshError, contains('Немає зв’язку'));
    expect(requests, 1);
  });
}

Map<String, dynamic> _response() => {
  'date': '2026-12-11',
  'subqueue': '1.1',
  'intervals': [],
  'status': 'світло є',
  'statusCode': 'on',
  'nextChange': null,
  'totalOutageMinutes': 0,
  'scheduleHash': 'stored-hash',
  'publishedAt': null,
  'fetchedAt': '2026-12-11T08:30:00.000Z',
  'updatedAt': '2026-12-11T08:30:00.000Z',
};
