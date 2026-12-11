import 'package:flutter_test/flutter_test.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';

void main() {
  group('ScheduleSnapshot', () {
    test('treats outage intervals as start-inclusive and end-exclusive', () {
      final schedule = ScheduleSnapshot.fromJson(_response());

      expect(schedule.statusAtMinute(599), ScheduleStatus.on);
      expect(schedule.statusAtMinute(600), ScheduleStatus.off);
      expect(schedule.statusAtMinute(719), ScheduleStatus.off);
      expect(schedule.statusAtMinute(720), ScheduleStatus.on);
    });

    test('accepts 24:00 as the end of day', () {
      expect(parseTimeToMinutes('24:00'), 1440);
      expect(formatMinute(1440), '24:00');
    });

    test('rejects invalid time and interval values', () {
      expect(() => parseTimeToMinutes('24:01'), throwsFormatException);
      expect(
        () => ScheduleInterval.fromJson({'startMinute': 720, 'endMinute': 600}),
        throwsFormatException,
      );
    });
  });
}

Map<String, dynamic> _response() => {
  'date': '2026-12-09',
  'subqueue': '1.1',
  'intervals': [
    {'start': '10:00', 'end': '12:00', 'startMinute': 600, 'endMinute': 720},
  ],
  'status': 'світло є',
  'statusCode': 'on',
  'nextChange': {'time': '10:00', 'inMinutes': 20, 'status': 'off'},
  'totalOutageMinutes': 120,
  'scheduleHash': 'hash',
  'publishedAt': null,
  'fetchedAt': '2026-12-09T08:30:00.000Z',
  'updatedAt': '2026-12-09T08:30:00.000Z',
};
