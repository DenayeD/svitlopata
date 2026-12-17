import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/features/notifications/data/local_notification_service.dart';
import 'package:svitlopata/features/places/data/saved_location_store.dart';
import 'package:svitlopata/features/schedule/providers/schedule_providers.dart';

final localNotificationServiceProvider = Provider<LocalNotificationService>(
  (ref) => LocalNotificationService.instance,
);

final notificationSyncServiceProvider = FutureProvider<NotificationSyncService>(
  (ref) async {
    final preferences = await SharedPreferences.getInstance();
    final scheduleCache = await ref.watch(scheduleCacheProvider.future);
    return NotificationSyncService(
      preferences: preferences,
      locationStore: SavedLocationStore(preferences),
      scheduleCache: scheduleCache,
      notifications: ref.watch(localNotificationServiceProvider),
    );
  },
);

Future<bool?> requestNotificationsAfterFirstLocation(
  WidgetRef ref, {
  required int savedLocationCount,
}) async {
  final service = ref.read(localNotificationServiceProvider);
  if (!service.isSupported || savedLocationCount < 1) {
    return null;
  }

  final preferences = await SharedPreferences.getInstance();
  // v2: the first prompt in 1.2.0 and earlier failed (icon stripped from release build).
  if (preferences.getBool('notification_permission_prompted_v2') ?? false) {
    return null;
  }
  final recorded = await preferences.setBool(
    'notification_permission_prompted_v2',
    true,
  );
  if (!recorded) {
    throw StateError('Failed to store notification permission prompt state');
  }

  final currentStatus = await service.accessStatus();
  final granted =
      currentStatus.notificationsEnabled ||
      await service.requestNotificationPermission();
  if (granted) {
    final enabled = await preferences.setBool('notification_enabled', true);
    if (!enabled) {
      throw StateError('Failed to enable local notifications');
    }
  }
  return granted;
}

Future<void> rescheduleLocalNotifications(WidgetRef ref) async {
  try {
    final service = await ref.read(notificationSyncServiceProvider.future);
    await service.sync();
  } on Exception catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'local notifications',
        context: ErrorDescription('while updating scheduled notifications'),
      ),
    );
  }
}
