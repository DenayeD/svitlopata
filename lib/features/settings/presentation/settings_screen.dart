import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/features/notifications/providers/notification_providers.dart';

const _settingsChannel = MethodChannel('svitlopata/settings');

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  SharedPreferences? _preferences;
  bool _isLoading = true;
  bool _notificationsEnabled = false;
  bool _notificationsPermissionGranted = false;
  bool _exactAlarmPermissionGranted = false;
  bool _beforeOutage = true;
  bool _beforeRestoration = true;
  bool _scheduleChanges = true;
  bool _quietHoursEnabled = false;
  int _reminderMinutes = 30;
  int _quietStart = 23 * 60;
  int _quietEnd = 7 * 60;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) {
      return;
    }
    setState(() {
      _preferences = preferences;
      _notificationsEnabled =
          preferences.getBool('notification_enabled') ?? false;
      _beforeOutage = preferences.getBool('notification_before_outage') ?? true;
      _beforeRestoration =
          preferences.getBool('notification_before_restoration') ?? true;
      _scheduleChanges =
          preferences.getBool('notification_schedule_changes') ?? true;
      _quietHoursEnabled = preferences.getBool('quiet_hours_enabled') ?? false;
      _reminderMinutes = preferences.getInt('reminder_minutes') ?? 30;
      _quietStart = preferences.getInt('quiet_start') ?? 23 * 60;
      _quietEnd = preferences.getInt('quiet_end') ?? 7 * 60;
      _isLoading = false;
    });

    try {
      final access = await ref
          .read(localNotificationServiceProvider)
          .accessStatus()
          .timeout(const Duration(seconds: 5));
      if (!mounted) {
        return;
      }
      setState(() {
        _notificationsPermissionGranted = access.notificationsEnabled;
        _exactAlarmPermissionGranted = access.exactAlarmsEnabled;
      });
    } on Exception {
      if (mounted) {
        setState(() {
          _notificationsPermissionGranted = false;
          _exactAlarmPermissionGranted = false;
        });
      }
    }
  }

  Future<void> _setBool(String key, bool value, void Function() update) async {
    final preferences = _preferences;
    if (preferences == null) {
      return;
    }
    setState(update);
    final saved = await preferences.setBool(key, value);
    if (!saved && mounted) {
      _showMessage('Не вдалося зберегти налаштування.');
      return;
    }
    await _rescheduleNotifications();
  }

  Future<void> _setNotificationsEnabled(bool value) async {
    final preferences = _preferences;
    if (preferences == null) {
      return;
    }
    if (value) {
      final granted = await ref
          .read(localNotificationServiceProvider)
          .requestNotificationPermission();
      if (!granted) {
        await _refreshNotificationAccess();
        if (mounted) {
          _showMessage(
            'Дозвольте сповіщення в системних налаштуваннях Android.',
          );
        }
        return;
      }
    }
    setState(() => _notificationsEnabled = value);
    final saved = await preferences.setBool('notification_enabled', value);
    if (!saved && mounted) {
      _showMessage('Не вдалося зберегти налаштування.');
      return;
    }
    await _refreshNotificationAccess();
    await _rescheduleNotifications();
  }

  Future<void> _requestExactAlarmPermission() async {
    final granted = await ref
        .read(localNotificationServiceProvider)
        .requestExactAlarmPermission();
    await _refreshNotificationAccess();
    if (granted) {
      await _rescheduleNotifications();
    } else if (mounted) {
      _showMessage('Доступ до точного часу не надано.');
    }
  }

  Future<void> _openSystemSettings() async {
    try {
      await _settingsChannel.invokeMethod<void>('openNotificationSettings');
    } on PlatformException {
      // Android settings should be available; keep the refresh below as fallback.
    }
    await _refreshNotificationAccess();
    await _rescheduleNotifications();
  }

  Future<void> _refreshNotificationAccess() async {
    final access = await ref
        .read(localNotificationServiceProvider)
        .accessStatus();
    if (mounted) {
      setState(() {
        _notificationsPermissionGranted = access.notificationsEnabled;
        _exactAlarmPermissionGranted = access.exactAlarmsEnabled;
      });
    }
  }

  Future<void> _rescheduleNotifications() async {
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
      if (mounted) {
        _showMessage('Не вдалося перепланувати сповіщення.');
      }
    }
  }

  Future<void> _setReminder(int minutes) async {
    final preferences = _preferences;
    if (preferences == null) {
      return;
    }
    setState(() => _reminderMinutes = minutes);
    final saved = await preferences.setInt('reminder_minutes', minutes);
    if (!saved && mounted) {
      _showMessage('Не вдалося зберегти час нагадування.');
      return;
    }
    await _rescheduleNotifications();
  }

  Future<void> _setQuietTime({required bool isStart}) async {
    final currentMinutes = isStart ? _quietStart : _quietEnd;
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: currentMinutes ~/ 60,
        minute: currentMinutes % 60,
      ),
    );
    if (selected == null || _preferences == null) {
      return;
    }
    final minutes = selected.hour * 60 + selected.minute;
    final key = isStart ? 'quiet_start' : 'quiet_end';
    setState(() {
      if (isStart) {
        _quietStart = minutes;
      } else {
        _quietEnd = minutes;
      }
    });
    final saved = await _preferences!.setInt(key, minutes);
    if (!saved && mounted) {
      _showMessage('Не вдалося зберегти тихі години.');
      return;
    }
    await _rescheduleNotifications();
  }

  Future<void> _setCustomReminder() async {
    final value = await showDialog<int>(
      context: context,
      builder: (_) => _CustomReminderDialog(minutes: _reminderMinutes),
    );
    if (value == null) {
      _showMessage('Вкажіть ціле число від 1 до 720 хвилин.');
      return;
    }
    await _setReminder(value);
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Налаштування')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
              children: [
                _SectionCard(
                  title: 'Сповіщення',
                  icon: Icons.notifications_active_outlined,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Увімкнути нагадування'),
                      subtitle: const Text('Локальні сповіщення без акаунта.'),
                      value: _notificationsEnabled,
                      onChanged: _setNotificationsEnabled,
                    ),
                    if (!_notificationsPermissionGranted) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Android не дозволяє показувати сповіщення.',
                        style: TextStyle(color: colors.error),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _openSystemSettings,
                          child: const Text('Системні налаштування'),
                        ),
                      ),
                    ],
                    if (_notificationsPermissionGranted &&
                        !_exactAlarmPermissionGranted) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Без доступу до точних будильників Android може '
                        'затримувати нагадування.',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _requestExactAlarmPermission,
                          child: const Text('Дозволити точний час'),
                        ),
                      ),
                    ],
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Перед вимкненням'),
                      value: _beforeOutage,
                      onChanged: _notificationsEnabled
                          ? (value) => _setBool(
                              'notification_before_outage',
                              value,
                              () => _beforeOutage = value,
                            )
                          : null,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Перед відновленням'),
                      value: _beforeRestoration,
                      onChanged: _notificationsEnabled
                          ? (value) => _setBool(
                              'notification_before_restoration',
                              value,
                              () => _beforeRestoration = value,
                            )
                          : null,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('При зміні графіка'),
                      value: _scheduleChanges,
                      onChanged: _notificationsEnabled
                          ? (value) => _setBool(
                              'notification_schedule_changes',
                              value,
                              () => _scheduleChanges = value,
                            )
                          : null,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Нагадати за',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final minutes in [15, 30, 60])
                          ChoiceChip(
                            label: Text('$minutes хв'),
                            selected: _reminderMinutes == minutes,
                            onSelected: _notificationsEnabled
                                ? (_) => _setReminder(minutes)
                                : null,
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.edit_outlined, size: 16),
                          label: Text(
                            [15, 30, 60].contains(_reminderMinutes)
                                ? 'Свій час'
                                : '$_reminderMinutes хв',
                          ),
                          onPressed: _notificationsEnabled
                              ? _setCustomReminder
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _SectionCard(
                  title: 'Тихі години',
                  icon: Icons.bedtime_outlined,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Не надсилати в цей час'),
                      value: _quietHoursEnabled,
                      onChanged: (value) => _setBool(
                        'quiet_hours_enabled',
                        value,
                        () => _quietHoursEnabled = value,
                      ),
                    ),
                    if (_quietHoursEnabled)
                      Row(
                        children: [
                          Expanded(
                            child: _QuietTimeTile(
                              label: 'Початок',
                              value: _formatTime(_quietStart),
                              onTap: () => _setQuietTime(isStart: true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _QuietTimeTile(
                              label: 'Кінець',
                              value: _formatTime(_quietEnd),
                              onTap: () => _setQuietTime(isStart: false),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _SectionCard(
                  title: 'Фонове оновлення',
                  icon: Icons.sync_rounded,
                  children: [
                    Text(
                      'Графік оновлюється під час відкриття застосунку або '
                      'вручну. Автоматична фонова перевірка ще не підключена; '
                      'вже заплановані локальні нагадування зберігаються '
                      'в Android.',
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _SectionCard(
                  title: 'Про застосунок',
                  icon: Icons.info_outline,
                  children: [
                    const Text('Світлопата · графіки Хмельницькобленерго'),
                    const SizedBox(height: 6),
                    Text(
                      'Джерело даних: ХОЕ. Графік може оновлюватися із затримкою.',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _CustomReminderDialog extends StatefulWidget {
  const _CustomReminderDialog({required this.minutes});

  final int minutes;

  @override
  State<_CustomReminderDialog> createState() => _CustomReminderDialogState();
}

class _CustomReminderDialogState extends State<_CustomReminderDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.minutes.toString());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Власний час нагадування'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.number,
      decoration: const InputDecoration(
        labelText: 'Хвилин до зміни',
        helperText: 'Від 1 до 720 хвилин',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Скасувати'),
      ),
      FilledButton(
        onPressed: () {
          final minutes = int.tryParse(_controller.text);
          Navigator.pop(
            context,
            minutes != null && minutes >= 1 && minutes <= 720 ? minutes : null,
          );
        },
        child: const Text('Застосувати'),
      ),
    ],
  );
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 9),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    ),
  );
}

class _QuietTimeTile extends StatelessWidget {
  const _QuietTimeTile({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    child: Column(
      children: [
        Text(label),
        const SizedBox(height: 4),
        Text(value, style: Theme.of(context).textTheme.titleMedium),
      ],
    ),
  );
}

String _formatTime(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';
