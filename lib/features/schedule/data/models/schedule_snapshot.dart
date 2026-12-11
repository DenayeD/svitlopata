enum ScheduleStatus {
  on,
  off,
  unpublished,
  unknown;

  static ScheduleStatus fromCode(Object? value) {
    return switch (value) {
      'on' => ScheduleStatus.on,
      'off' => ScheduleStatus.off,
      'unpublished' || 'not_published' => ScheduleStatus.unpublished,
      _ => ScheduleStatus.unknown,
    };
  }
}

class ScheduleInterval {
  const ScheduleInterval({required this.startMinute, required this.endMinute});

  factory ScheduleInterval.fromJson(Map<String, dynamic> json) {
    final startMinute = _readInt(json, 'startMinute');
    final endMinute = _readInt(json, 'endMinute');
    if (startMinute < 0 || startMinute >= 1440) {
      throw FormatException('Invalid interval startMinute: $startMinute');
    }
    if (endMinute <= startMinute || endMinute > 1440) {
      throw FormatException('Invalid interval endMinute: $endMinute');
    }

    return ScheduleInterval(startMinute: startMinute, endMinute: endMinute);
  }

  final int startMinute;
  final int endMinute;

  int get durationMinutes => endMinute - startMinute;

  Map<String, dynamic> toJson() => {
    'startMinute': startMinute,
    'endMinute': endMinute,
    'start': formatMinute(startMinute),
    'end': formatMinute(endMinute),
  };
}

class ScheduleNextChange {
  const ScheduleNextChange({
    required this.time,
    required this.inMinutes,
    required this.status,
  });

  factory ScheduleNextChange.fromJson(Map<String, dynamic> json) {
    final time = json['time'];
    final inMinutes = _readInt(json, 'inMinutes');
    if (time is! String || inMinutes < 0) {
      throw const FormatException('Invalid nextChange object');
    }
    parseTimeToMinutes(time);

    return ScheduleNextChange(
      time: time,
      inMinutes: inMinutes,
      status: ScheduleStatus.fromCode(json['status']),
    );
  }

  final String time;
  final int inMinutes;
  final ScheduleStatus status;

  Map<String, dynamic> toJson() => {
    'time': time,
    'inMinutes': inMinutes,
    'status': status.name,
  };
}

class ScheduleSnapshot {
  const ScheduleSnapshot({
    required this.date,
    required this.subqueue,
    required this.intervals,
    required this.status,
    required this.statusCode,
    required this.totalOutageMinutes,
    required this.scheduleHash,
    required this.publishedAt,
    required this.fetchedAt,
    required this.updatedAt,
    this.nextChange,
  });

  factory ScheduleSnapshot.fromJson(Map<String, dynamic> json) {
    final date = json['date'];
    final subqueue = json['subqueue'];
    final intervalsJson = json['intervals'];
    final status = json['status'];
    final hash = json['scheduleHash'];
    if (date is! String ||
        !_isDateOnly(date) ||
        subqueue is! String ||
        intervalsJson is! List ||
        status is! String ||
        hash is! String) {
      throw const FormatException('Invalid schedule response');
    }

    final intervals = intervalsJson
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Invalid schedule interval');
          }
          return ScheduleInterval.fromJson(item);
        })
        .toList(growable: false);

    final nextChangeJson = json['nextChange'];
    final nextChange = nextChangeJson == null
        ? null
        : nextChangeJson is Map<String, dynamic>
        ? ScheduleNextChange.fromJson(nextChangeJson)
        : throw const FormatException('Invalid nextChange object');

    return ScheduleSnapshot(
      date: date,
      subqueue: subqueue,
      intervals: intervals,
      status: status,
      statusCode: ScheduleStatus.fromCode(json['statusCode']),
      nextChange: nextChange,
      totalOutageMinutes: _readInt(json, 'totalOutageMinutes'),
      scheduleHash: hash,
      publishedAt: _readNullableDateTime(json['publishedAt'], 'publishedAt'),
      fetchedAt: _readDateTime(json, 'fetchedAt'),
      updatedAt: _readDateTime(json, 'updatedAt'),
    );
  }

  final String date;
  final String subqueue;
  final List<ScheduleInterval> intervals;
  final String status;
  final ScheduleStatus statusCode;
  final ScheduleNextChange? nextChange;
  final int totalOutageMinutes;
  final String scheduleHash;
  final DateTime? publishedAt;
  final DateTime fetchedAt;
  final DateTime updatedAt;

  ScheduleStatus statusAtMinute(int minute) {
    if (minute < 0 || minute >= 1440) {
      throw RangeError.range(minute, 0, 1439, 'minute');
    }
    if (statusCode == ScheduleStatus.unpublished ||
        statusCode == ScheduleStatus.unknown) {
      return statusCode;
    }
    return intervals.any(
          (interval) =>
              minute >= interval.startMinute && minute < interval.endMinute,
        )
        ? ScheduleStatus.off
        : ScheduleStatus.on;
  }

  Map<String, dynamic> toJson() => {
    'date': date,
    'subqueue': subqueue,
    'intervals': intervals.map((interval) => interval.toJson()).toList(),
    'status': status,
    'statusCode': statusCode.name,
    'nextChange': nextChange?.toJson(),
    'totalOutageMinutes': totalOutageMinutes,
    'scheduleHash': scheduleHash,
    'publishedAt': publishedAt?.toIso8601String(),
    'fetchedAt': fetchedAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };
}

int parseTimeToMinutes(String value) {
  final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(value);
  if (match == null) {
    throw FormatException('Invalid time: $value');
  }
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (minute > 59 || hour > 24 || (hour == 24 && minute != 0)) {
    throw FormatException('Invalid time: $value');
  }
  return hour * 60 + minute;
}

String formatMinute(int minute) {
  if (minute < 0 || minute > 1440) {
    throw RangeError.range(minute, 0, 1440, 'minute');
  }
  final hour = (minute ~/ 60).toString().padLeft(2, '0');
  final minutes = (minute % 60).toString().padLeft(2, '0');
  return '$hour:$minutes';
}

int _readInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) {
    return value;
  }
  throw FormatException('Expected integer at "$key"');
}

DateTime _readDateTime(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('Expected date-time at "$key"');
  }
  return DateTime.parse(value);
}

DateTime? _readNullableDateTime(Object? value, String key) {
  if (value == null) {
    return null;
  }
  if (value is! String) {
    throw FormatException('Expected date-time or null at "$key"');
  }
  return DateTime.parse(value);
}

bool _isDateOnly(String value) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (match == null) {
    return false;
  }
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime.utc(year, month, day);
  return date.year == year && date.month == month && date.day == day;
}
