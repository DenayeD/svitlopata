import 'package:svitlopata/app/config/app_config.dart';
import 'package:timezone/timezone.dart' as timezone;

timezone.TZDateTime kyivNow() =>
    timezone.TZDateTime.now(timezone.getLocation(AppConfig.timeZone));

String scheduleDateKey(timezone.TZDateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

timezone.TZDateTime kyivDateForDay(int dayOffset) {
  final now = kyivNow();
  return timezone.TZDateTime(
    timezone.getLocation(AppConfig.timeZone),
    now.year,
    now.month,
    now.day + dayOffset,
  );
}
