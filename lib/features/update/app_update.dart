import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _latestReleaseUrl =
    'https://api.github.com/repos/DenayeD/svitlopata/releases/latest';
const _channel = MethodChannel('svitlopata/update');

class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.apkUrl,
    required this.notes,
    this.sha256,
  });

  final String version;
  final String apkUrl;
  final String notes;
  final String? sha256;
}

/// True when [latest] ("1.2.3" or "v1.2.3") is a higher version than [current].
bool isNewerVersion(String latest, String current) {
  List<int> parts(String v) => v
      .replaceFirst(RegExp(r'^v'), '')
      .split('+')
      .first
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final a = parts(latest);
  final b = parts(current);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Latest GitHub release if it is newer than the installed app and has an APK.
Future<AppUpdate?> fetchAvailableUpdate() async {
  final current = await _channel.invokeMethod<String>('appVersion');
  final response = await Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {'Accept': 'application/vnd.github+json'},
    ),
  ).get<Map<String, dynamic>>(_latestReleaseUrl);
  final data = response.data;
  if (current == null || data == null) return null;

  final tag = data['tag_name'] as String? ?? '';
  if (!isNewerVersion(tag, current)) return null;

  final assets = (data['assets'] as List? ?? const [])
      .cast<Map<String, dynamic>>();
  final apk = assets
      .where((a) => (a['name'] as String? ?? '').endsWith('.apk'))
      .firstOrNull;
  if (apk == null) return null;

  final digest = apk['digest'] as String?;
  return AppUpdate(
    version: tag.replaceFirst(RegExp(r'^v'), ''),
    apkUrl: apk['browser_download_url'] as String,
    notes: (data['body'] as String? ?? '').trim(),
    sha256: digest != null && digest.startsWith('sha256:')
        ? digest.substring(7)
        : null,
  );
}

/// Checks GitHub quietly; shows a dialog only when a newer version exists.
Future<void> offerUpdateIfAvailable(BuildContext context) async {
  final AppUpdate? update;
  try {
    update = await fetchAvailableUpdate();
  } on Exception {
    return; // No network or GitHub limit: try again on the next start.
  }
  if (update == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateDialog(update: update!),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.update});

  final AppUpdate update;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  double? _progress;
  bool _downloading = false;
  String? _error;

  Future<void> _install() async {
    setState(() {
      _downloading = true;
      _progress = null;
      _error = null;
    });
    try {
      final dir = await _channel.invokeMethod<String>('cacheDir');
      final path = '$dir/svitlopata-update.apk';
      await Dio().download(
        widget.update.apkUrl,
        path,
        onReceiveProgress: (received, total) {
          if (total > 0 && mounted) {
            setState(() => _progress = received / total);
          }
        },
      );
      await _channel.invokeMethod<void>('install', {
        'path': path,
        'sha256': widget.update.sha256,
      });
      if (mounted) Navigator.of(context).pop();
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = error is PlatformException
            ? (error.message ?? error.code)
            : 'Не вдалося завантажити оновлення. Перевірте інтернет.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = widget.update;
    return AlertDialog(
      title: Text('Доступна версія ${update.version}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (update.notes.isNotEmpty) Text(update.notes),
            if (_downloading) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 8),
              Text(
                _progress == null
                    ? 'Завантаження…'
                    : 'Завантаження ${(_progress! * 100).round()}%',
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _downloading ? null : () => Navigator.of(context).pop(),
          child: const Text('Пізніше'),
        ),
        FilledButton(
          onPressed: _downloading ? null : _install,
          child: Text(_error == null ? 'Оновити' : 'Спробувати ще'),
        ),
      ],
    );
  }
}
