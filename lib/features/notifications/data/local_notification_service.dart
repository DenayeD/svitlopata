import 'package:flutter/foundation.dart';

import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/core/time/kyiv_time.dart';
import 'package:svitlopata/features/places/data/models/saved_location.dart';
import 'package:svitlopata/features/places/data/saved_location_store.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';
import 'package:svitlopata/features/schedule/data/schedule_cache.dart';
import 'package:timezone/timezone.dart' as timezone;

class NotificationAccessStatus {
  const NotificationAccessStatus({
    required this.notificationsEnabled,
    required this.exactAlarmsEnabled,
  });

  final bool notificationsEnabled;
  final bool exactAlarmsEnabled;
}

class PlannedLocalNotification {
  const PlannedLocalNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledAt,
  });

  final int id;
  final String title;
  final String body;
  final timezone.TZDateTime scheduledAt;
}

class NotificationSchedulePreferences {
  const NotificationSchedulePreferences({
    required this.enabled,
    required this.beforeOutage,
    required this.beforeRestoration,
    required this.scheduleChanges,
    required this.reminderMinutes,
    required this.quietHoursEnabled,
    required this.quietStart,
    required this.quietEnd,
  });

  factory NotificationSchedulePreferences.fromPreferences(
    SharedPreferences preferences,
  ) => NotificationSchedulePreferences(
    enabled: preferences.getBool('notification_enabled') ?? false,
    beforeOutage: preferences.getBool('notification_before_outage') ?? true,
    beforeRestoration:
        preferences.getBool('notification_before_restoration') ?? true,
    scheduleChanges:
        preferences.getBool('notification_schedule_changes') ?? true,
    reminderMinutes: preferences.getInt('reminder_minutes') ?? 30,
    quietHoursEnabled: preferences.getBool('quiet_hours_enabled') ?? false,
    quietStart: preferences.getInt('quiet_start') ?? 23 * 60,
    quietEnd: preferences.getInt('quiet_end') ?? 7 * 60,
  );

  final bool enabled;
  final bool beforeOutage;
  final bool beforeRestoration;
  final bool scheduleChanges;
  final int reminderMinutes;
  final bool quietHoursEnabled;
  final int quietStart;
  final int quietEnd;

  bool isQuietAt(timezone.TZDateTime time) {
    if (!quietHoursEnabled || quietStart == quietEnd) {
      return false;
    }
    final minute = time.hour * 60 + time.minute;
    if (quietStart < quietEnd) {
      return minute >= quietStart && minute < quietEnd;
    }
    return minute >= quietStart || minute < quietEnd;
  }
}

class NotificationPlanBuilder {
  const NotificationPlanBuilder();

  List<PlannedLocalNotification> build({
    required List<SavedLocation> locations,
    required List<ScheduleSnapshot> schedules,
    required NotificationSchedulePreferences preferences,
    required timezone.TZDateTime now,
  }) {
    if (!preferences.enabled) {
      return const [];
    }

    final planned = <int, PlannedLocalNotification>{};
    for (final location in locations) {
      if (!location.notificationsEnabled || location.subqueue == '0') {
        continue;
      }
      for (final schedule in schedules.where(
        (schedule) => schedule.subqueue == location.subqueue,
      )) {
        if (schedule.statusCode == ScheduleStatus.unpublished ||
            schedule.statusCode == ScheduleStatus.unknown) {
          continue;
        }
        for (final interval in schedule.intervals) {
          if (preferences.beforeOutage) {
            _addIfUpcoming(
              planned,
              location: location,
              schedule: schedule,
              eventMinute: interval.startMinute,
              reminderMinutes: preferences.reminderMinutes,
              isRestoration: false,
              now: now,
              preferences: preferences,
            );
          }
          if (preferences.beforeRestoration) {
            _addIfUpcoming(
              planned,
              location: location,
              schedule: schedule,
              eventMinute: interval.endMinute,
              reminderMinutes: preferences.reminderMinutes,
              isRestoration: true,
              now: now,
              preferences: preferences,
            );
          }
        }
      }
    }
    return planned.values.toList(growable: false);
  }

  void _addIfUpcoming(
    Map<int, PlannedLocalNotification> planned, {
    required SavedLocation location,
    required ScheduleSnapshot schedule,
    required int eventMinute,
    required int reminderMinutes,
    required bool isRestoration,
    required timezone.TZDateTime now,
    required NotificationSchedulePreferences preferences,
  }) {
    final scheduledAt = _timeForMinute(
      schedule.date,
      eventMinute - reminderMinutes,
    );
    if (!scheduledAt.isAfter(now) || preferences.isQuietAt(scheduledAt)) {
      return;
    }
    final eventTime = formatMinute(eventMinute);
    final kind = isRestoration ? 'restore' : 'outage';
    final id = _stableId(
      '${location.id}:${schedule.date}:$kind:$eventMinute:$reminderMinutes',
    );
    planned[id] = PlannedLocalNotification(
      id: id,
      title: isRestoration
          ? 'Незабаром має з’явитися світло'
          : 'Незабаром вимкнуть світло',
      body: '${location.name}: очікувана зміна о $eventTime.',
      scheduledAt: scheduledAt,
    );
  }

  timezone.TZDateTime _timeForMinute(String date, int minute) {
    final parsed = DateTime.parse(date);
    final dayOffset = (minute / 1440).floor();
    final minuteOfDay = minute - dayOffset * 1440;
    final adjustedDate = DateTime.utc(
      parsed.year,
      parsed.month,
      parsed.day + dayOffset,
    );
    final location = timezone.getLocation('Europe/Kyiv');
    return timezone.TZDateTime(
      location,
      adjustedDate.year,
      adjustedDate.month,
      adjustedDate.day,
      minuteOfDay ~/ 60,
      minuteOfDay % 60,
    );
  }
}

class LocalNotificationService {
  LocalNotificationService._();

  static final instance = LocalNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  bool get isSupported => !kIsWeb && Platform.isAndroid;

  Future<void> initialize() async {
    if (!isSupported || _initialized) {
      return;
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('notification_icon'),
      ),
    );
    _initialized = true;
  }

  Future<NotificationAccessStatus> accessStatus() async {
    if (!isSupported) {
      return const NotificationAccessStatus(
        notificationsEnabled: false,
        exactAlarmsEnabled: false,
      );
    }
    await initialize();
    final android = _androidPlugin;
    return NotificationAccessStatus(
      notificationsEnabled: await android?.areNotificationsEnabled() ?? false,
      exactAlarmsEnabled:
          await android?.canScheduleExactNotifications() ?? false,
    );
  }

  Future<bool> requestNotificationPermission() async {
    if (!isSupported) {
      return false;
    }
    await initialize();
    return await _androidPlugin?.requestNotificationsPermission() ?? false;
  }

  Future<bool> requestExactAlarmPermission() async {
    if (!isSupported) {
      return false;
    }
    await initialize();
    final android = _androidPlugin;
    if (android == null) {
      return false;
    }
    await android.requestExactAlarmsPermission();
    return await android.canScheduleExactNotifications() ?? false;
  }

  Future<void> cancelAll() async {
    if (isSupported) {
      await initialize();
      await _plugin.cancelAll();
    }
  }

  Future<void> schedule(
    PlannedLocalNotification notification, {
    required bool exactAlarmsEnabled,
  }) async {
    await initialize();
    await _plugin.zonedSchedule(
      id: notification.id,
      title: notification.title,
      body: notification.body,
      scheduledDate: notification.scheduledAt,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'schedule_changes',
          'Графік відключень',
          channelDescription: 'Нагадування про зміни електропостачання.',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: exactAlarmsEnabled
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  Future<void> showScheduleChanged({
    required int id,
    required String locationName,
  }) async {
    await initialize();
    await _plugin.show(
      id: id,
      title: 'Графік оновлено',
      body: 'Перевірте актуальний графік для «$locationName».',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'schedule_changes',
          'Графік відключень',
          channelDescription: 'Нагадування про зміни електропостачання.',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }

  AndroidFlutterLocalNotificationsPlugin? get _androidPlugin => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
}

class NotificationSyncService {
  NotificationSyncService({
    required this.preferences,
    required this.locationStore,
    required this.scheduleCache,
    required this.notifications,
  });

  final SharedPreferences preferences;
  final SavedLocationStore locationStore;
  final ScheduleCache scheduleCache;
  final LocalNotificationService notifications;
  Future<void> _syncTail = Future<void>.value();

  Future<void> sync() {
    final next = _syncTail.then((_) => _performSync());
    _syncTail = next.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return next;
  }

  Future<void> _performSync() async {
    if (!notifications.isSupported) {
      return;
    }

    final settings = NotificationSchedulePreferences.fromPreferences(
      preferences,
    );
    final locations = locationStore.readAll();
    final dates = [
      scheduleDateKey(kyivDateForDay(0)),
      scheduleDateKey(kyivDateForDay(1)),
    ];
    final schedules = <ScheduleSnapshot>[];
    final changedSchedules = <({int id, String locationName})>[];
    final hashUpdates = <({String key, String hash})>[];

    for (final location in locations) {
      if (location.subqueue == '0') {
        continue;
      }
      for (final date in dates) {
        final schedule = await scheduleCache.read(
          subqueue: location.subqueue,
          date: date,
        );
        if (schedule == null) {
          continue;
        }
        schedules.add(schedule);
        final key =
            'notification_schedule_hash:${location.id}:${schedule.date}';
        final previousHash = preferences.getString(key);
        if (location.notificationsEnabled &&
            previousHash != null &&
            previousHash != schedule.scheduleHash) {
          changedSchedules.add((
            id: _stableId(
              '${location.id}:${schedule.date}:${schedule.scheduleHash}',
            ),
            locationName: location.name,
          ));
        }
        hashUpdates.add((key: key, hash: schedule.scheduleHash));
      }
    }

    final access = await notifications.accessStatus();
    final canNotify = settings.enabled && access.notificationsEnabled;
    final plan = NotificationPlanBuilder().build(
      locations: locations,
      schedules: schedules,
      preferences: settings,
      now: kyivNow(),
    );

    await notifications.cancelAll();
    if (canNotify) {
      for (final notification in plan) {
        await notifications.schedule(
          notification,
          exactAlarmsEnabled: access.exactAlarmsEnabled,
        );
      }
      if (settings.scheduleChanges) {
        for (final change in changedSchedules) {
          if (!settings.isQuietAt(kyivNow())) {
            await notifications.showScheduleChanged(
              id: change.id,
              locationName: change.locationName,
            );
          }
        }
      }
    }

    for (final update in hashUpdates) {
      final saved = await preferences.setString(update.key, update.hash);
      if (!saved) {
        throw StateError('Failed to store a notification schedule hash');
      }
    }
  }
}

int _stableId(String value) {
  var hash = 0x811c9dc5;
  for (final byte in value.codeUnits) {
    hash = ((hash ^ byte) * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}
