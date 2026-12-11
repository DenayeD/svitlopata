import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:svitlopata/app/config/app_config.dart';

final dioProvider = Provider<Dio>((ref) {
  final baseUrl = AppConfig.baseUrl.trim().replaceFirst(RegExp(r'/$'), '');
  if (baseUrl.isEmpty) {
    throw StateError(
      'BASE_URL is not configured. Run Flutter with '
      '--dart-define=BASE_URL=https://your-backend.example',
    );
  }

  return Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(seconds: 12),
      headers: const {'Accept': 'application/json'},
      validateStatus: (status) => status != null && status >= 200 && status < 300,
    ),
  );
});
