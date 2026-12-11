import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'package:svitlopata/app/app.dart';
import 'package:svitlopata/app/config/app_config.dart';
import 'package:svitlopata/core/time/kyiv_time.dart';
import 'package:svitlopata/features/places/data/saved_location_store.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;

const _widgetRefreshTask = 'svitlopata.widget.refresh';

@pragma('vm:entry-point')
void _backgroundWidgetDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    if (taskName != _widgetRefreshTask) {
      return true;
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      final locations = SavedLocationStore(preferences).readAll();
      final subqueues = locations
          .map((location) => location.subqueue)
          .where((subqueue) => RegExp(r'^[1-6]\.[12]$').hasMatch(subqueue))
          .toSet()
          .take(12)
          .toList(growable: false);
      if (subqueues.isEmpty) {
        return true;
      }

      final date = scheduleDateKey(kyivDateForDay(0));
      final dio = Dio(
        BaseOptions(
          baseUrl: AppConfig.baseUrl,
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 20),
        ),
      );
      final response = await dio.get<Object?>(
        '/api/v1/schedules',
        queryParameters: {
          'subqueues': subqueues.join(','),
          'date': date,
        },
      );
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        return false;
      }
      final results = data['results'];
      if (results is! List) {
        return false;
      }

      ScheduleSnapshot? primarySnapshot;
      for (final item in results) {
        if (item is! Map<String, dynamic>) {
          continue;
        }
        final subqueue = item['subqueue'];
        final scheduleJson = item['schedule'];
        if (subqueue is String && scheduleJson is Map<String, dynamic>) {
          final snapshot = ScheduleSnapshot.fromJson(scheduleJson);
          await preferences.setString(
            'schedule:$subqueue:$date',
            jsonEncode(snapshot.toJson()),
          );
          if (locations.any(
            (location) => location.isPrimary && location.subqueue == subqueue,
          )) {
            primarySnapshot = snapshot;
          }
        }
      }
      if (primarySnapshot != null) {
        await preferences.setString(
          'flutter.widget_status',
          switch (primarySnapshot.statusCode) {
            ScheduleStatus.on => 'Світло є',
            ScheduleStatus.off => 'Світла немає',
            ScheduleStatus.unpublished => 'Графік не опубліковано',
            ScheduleStatus.unknown => 'Статус невідомий',
          },
        );
        await preferences.setString(
          'flutter.widget_next_change',
          primarySnapshot.nextChange == null
              ? 'Наступної зміни немає'
              : 'Зміна о ${primarySnapshot.nextChange!.time}',
        );
        await preferences.setString(
          'flutter.widget_detail',
          'Підчерга ${primarySnapshot.subqueue}',
        );
      }
      return true;
    } on Exception {
      return false;
    }
  });
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(exception: error, stack: stack),
    );
    return true;
  };

  try {
    timezone_data.initializeTimeZones();
    timezone.setLocalLocation(timezone.getLocation('Europe/Kyiv'));
  } on Exception catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'startup',
        context: ErrorDescription('while initializing Kyiv timezone'),
      ),
    );
  }

  unawaited(
    SharedPreferences.getInstance().then((preferences) async {
      await preferences.setString('widget_base_url', AppConfig.baseUrl);
    }),
  );

  if (!kIsWeb) {
    unawaited(
      Workmanager().initialize(_backgroundWidgetDispatcher).then((_) {
        return Workmanager().registerPeriodicTask(
          'svitlopata-widget-periodic',
          _widgetRefreshTask,
          frequency: const Duration(minutes: 30),
          initialDelay: const Duration(minutes: 5),
          constraints: Constraints(networkType: NetworkType.connected),
        );
      }),
    );
  }

  runApp(const ProviderScope(child: SvitlopataApp()));
}
