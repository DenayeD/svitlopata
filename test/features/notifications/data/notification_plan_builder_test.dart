import 'package:flutter_test/flutter_test.dart';
import 'package:svitlopata/features/notifications/data/local_notification_service.dart';
import 'package:svitlopata/features/places/data/models/saved_location.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;

void main() {
  setUpAll(timezone_data.initializeTimeZones);

  test('plans reminders before outage and restoration', () {
    final plan = const NotificationPlanBuilder().build(
      locations: [_location()],
      schedules: [_schedule(date: '2026-12-11')],
      preferences: _preferences(),
      now: _kyivTime(2026, 12, 11, 8),
    );

    expect(plan, hasLength(2));
    expect(plan.map((item) => item.scheduledAt.hour), [9, 11]);
    expect(plan.map((item) => item.scheduledAt.minute), [30, 30]);
    expect(plan.map((item) => item.title), [
      'Незабаром вимкнуть світло',
      'Незабаром має з’явитися світло',
    ]);
  });

  test('does not schedule reminders during overnight quiet hours', () {
    final plan = const NotificationPlanBuilder().build(
      locations: [_location()],
      schedules: [
        _schedule(date: '2026-12-12', startMinute: 60, endMinute: 180),
      ],
      preferences: _preferences(
        quietHoursEnabled: true,
        quietStart: 23 * 60,
        quietEnd: 7 * 60,
      ),
      now: _kyivTime(2026, 12, 11, 20),
    );

    expect(plan, isEmpty);
  });

  test('does not schedule a location with reminders turned off', () {
    final plan = const NotificationPlanBuilder().build(
      locations: [
        const SavedLocation(
          id: 'home',
          name: 'Дім',
          subqueue: '1.1',
          isPrimary: true,
          notificationsEnabled: false,
        ),
      ],
      schedules: [_schedule(date: '2026-12-11')],
      preferences: _preferences(),
      now: _kyivTime(2026, 12, 11, 8),
    );

    expect(plan, isEmpty);
  });

  test('normalizes a 24:00 restoration to midnight on the next day', () {
    final plan = const NotificationPlanBuilder().build(
      locations: [_location()],
      schedules: [
        _schedule(date: '2026-12-11', startMinute: 1380, endMinute: 1440),
      ],
      preferences: _preferences(beforeOutage: false),
      now: _kyivTime(2026, 12, 11, 22),
    );

    expect(plan, hasLength(1));
    expect(plan.single.scheduledAt, _kyivTime(2026, 12, 11, 23, 30));
    expect(plan.single.body, contains('24:00'));
  });
}

NotificationSchedulePreferences _preferences({
  bool beforeOutage = true,
  bool beforeRestoration = true,
  bool quietHoursEnabled = false,
  int quietStart = 23 * 60,
  int quietEnd = 7 * 60,
}) => NotificationSchedulePreferences(
  enabled: true,
  beforeOutage: beforeOutage,
  beforeRestoration: beforeRestoration,
  scheduleChanges: true,
  reminderMinutes: 30,
  quietHoursEnabled: quietHoursEnabled,
  quietStart: quietStart,
  quietEnd: quietEnd,
);

SavedLocation _location() => const SavedLocation(
  id: 'home',
  name: 'Дім',
  subqueue: '1.1',
  isPrimary: true,
);

ScheduleSnapshot _schedule({
  required String date,
  int startMinute = 600,
  int endMinute = 720,
}) => ScheduleSnapshot(
  date: date,
  subqueue: '1.1',
  intervals: [ScheduleInterval(startMinute: startMinute, endMinute: endMinute)],
  status: 'світло є',
  statusCode: ScheduleStatus.on,
  totalOutageMinutes: endMinute - startMinute,
  scheduleHash: 'hash-$date',
  publishedAt: null,
  fetchedAt: DateTime.utc(2026, 12, 11),
  updatedAt: DateTime.utc(2026, 12, 11),
);

timezone.TZDateTime _kyivTime(
  int year,
  int month,
  int day,
  int hour, [
  int minute = 0,
]) => timezone.TZDateTime(
  timezone.getLocation('Europe/Kyiv'),
  year,
  month,
  day,
  hour,
  minute,
);
