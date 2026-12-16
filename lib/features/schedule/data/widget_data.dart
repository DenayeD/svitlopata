import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/app/config/app_config.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';
import 'package:timezone/timezone.dart' as timezone;

/// Water is supplied on the schedule of subqueue 4.1: water is on while 4.1 has power.
const waterSubqueue = '4.1';

/// Stores raw schedule data for the Android home-screen widget.
/// The widget itself computes status and countdown from it every minute.
Future<void> saveWidgetData(
  SharedPreferences preferences,
  ScheduleSnapshot light,
  ScheduleSnapshot? water,
) async {
  String intervals(ScheduleSnapshot snapshot) => snapshot.intervals
      .map((interval) => '${interval.startMinute}:${interval.endMinute}')
      .join(',');
  final fetched = timezone.TZDateTime.from(
    light.fetchedAt,
    timezone.getLocation(AppConfig.timeZone),
  );
  String two(int value) => value.toString().padLeft(2, '0');

  await preferences.setString('widget_date', light.date);
  await preferences.setString('widget_status_code', light.statusCode.name);
  await preferences.setString('widget_timeline', intervals(light));
  await preferences.setString(
    'widget_updated',
    '${fetched.year}/${two(fetched.month)}/${two(fetched.day)}   '
        '${two(fetched.hour)}:${two(fetched.minute)}',
  );
  if (water != null && water.date == light.date) {
    await preferences.setString('widget_water_timeline', intervals(water));
    await preferences.setString('widget_water_status_code', water.statusCode.name);
  } else {
    await preferences.remove('widget_water_timeline');
    await preferences.remove('widget_water_status_code');
  }
}
