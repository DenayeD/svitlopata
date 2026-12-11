import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:svitlopata/features/places/presentation/add_location_screen.dart';
import 'package:svitlopata/features/places/data/models/saved_location.dart';
import 'package:svitlopata/features/places/data/saved_location_store.dart';
import 'package:svitlopata/features/places/providers/place_providers.dart';
import 'package:svitlopata/features/notifications/providers/notification_providers.dart';

class LocationsScreen extends ConsumerStatefulWidget {
  const LocationsScreen({super.key});

  @override
  ConsumerState<LocationsScreen> createState() => _LocationsScreenState();
}

class _LocationsScreenState extends ConsumerState<LocationsScreen> {
  Future<void> _addLocation() async {
    final location = await Navigator.of(context).push<SavedLocation>(
      MaterialPageRoute(builder: (_) => const AddLocationScreen()),
    );
    if (location == null || !mounted) {
      return;
    }
    final SavedLocationStore store;
    try {
      store = await ref.read(savedLocationStoreProvider.future);
      await store.save(location);
    } on Exception {
      if (mounted) {
        _showMessage('Не вдалося зберегти місце. Спробуйте ще.');
      }
      return;
    }
    ref.invalidate(savedLocationsProvider);
    var message = '${location.name} збережено.';
    try {
      final permissionResult = await requestNotificationsAfterFirstLocation(
        ref,
        savedLocationCount: store.readAll().length,
      );
      if (permissionResult == true) {
        message = '${location.name} збережено. Нагадування увімкнено.';
      } else if (permissionResult == false) {
        message =
            '${location.name} збережено. Дозвольте сповіщення в налаштуваннях.';
      }
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'local notifications',
          context: ErrorDescription(
            'while requesting permission after adding a location',
          ),
        ),
      );
      message = '${location.name} збережено, але сповіщення не налаштовано.';
    }
    final synced = await _syncNotifications();
    if (mounted) {
      _showMessage(
        synced
            ? message
            : '${location.name} збережено, але не вдалося оновити сповіщення.',
      );
    }
  }

  Future<void> _setPrimary(SavedLocation location) async {
    await _update(
      (store) => store.setPrimary(location.id),
      successMessage: '${location.name} — основне місце.',
    );
  }

  Future<void> _rename(SavedLocation location) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameLocationDialog(name: location.name),
    );
    if (name == null) {
      return;
    }
    if (name.trim().isEmpty) {
      _showMessage('Назва місця не може бути порожньою.');
      return;
    }
    await _update(
      (store) => store.rename(location.id, name),
      successMessage: 'Назву місця оновлено.',
    );
  }

  Future<void> _setLocationNotifications(
    SavedLocation location,
    bool enabled,
  ) async {
    await _update(
      (store) => store.setNotificationsEnabled(location.id, enabled),
      successMessage: enabled
          ? 'Нагадування для «${location.name}» увімкнено.'
          : 'Нагадування для «${location.name}» вимкнено.',
    );
  }

  Future<void> _delete(SavedLocation location) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Видалити місце?'),
        content: Text('«${location.name}» буде видалено з цього пристрою.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Видалити'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    await _update(
      (store) => store.delete(location.id),
      successMessage: 'Місце видалено.',
    );
  }

  Future<void> _update(
    Future<void> Function(SavedLocationStore store) action, {
    required String successMessage,
  }) async {
    try {
      final store = await ref.read(savedLocationStoreProvider.future);
      await action(store);
      ref.invalidate(savedLocationsProvider);
    } on Exception {
      if (mounted) {
        _showMessage('Не вдалося зберегти зміни. Спробуйте ще раз.');
      }
      return;
    }
    final synced = await _syncNotifications();
    if (mounted) {
      _showMessage(
        synced
            ? successMessage
            : 'Зміни збережено, але не вдалося оновити сповіщення.',
      );
    }
  }

  Future<bool> _syncNotifications() async {
    try {
      final service = await ref.read(notificationSyncServiceProvider.future);
      await service.sync();
      return true;
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'local notifications',
          context: ErrorDescription('while updating scheduled notifications'),
        ),
      );
      return false;
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final locationsAsync = ref.watch(savedLocationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мої місця'),
        actions: [
          IconButton(
            tooltip: 'Додати місце',
            onPressed: _addLocation,
            icon: const Icon(Icons.add_location_alt_outlined),
          ),
        ],
      ),
      body: locationsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Не вдалося завантажити місця.'),
              TextButton(
                onPressed: () => ref.invalidate(savedLocationsProvider),
                child: const Text('Повторити'),
              ),
            ],
          ),
        ),
        data: (locations) => locations.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Збережених місць поки немає.'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _addLocation,
                      icon: const Icon(Icons.add_location_alt_outlined),
                      label: const Text('Додати місце'),
                    ),
                  ],
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
                itemCount: locations.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final location = locations[index];
                  return Card(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ListTile(
                          contentPadding: const EdgeInsets.only(
                            left: 16,
                            right: 4,
                            top: 4,
                            bottom: 4,
                          ),
                          leading: CircleAvatar(
                            child: Icon(
                              location.subqueue == '0'
                                  ? Icons.location_searching
                                  : Icons.bolt_rounded,
                            ),
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  location.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (location.isPrimary) ...[
                                const SizedBox(width: 8),
                                const _PrimaryLabel(),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            location.address == null
                                ? 'Підчерга ${location.subqueue}'
                                : '${location.address} · ${location.subqueue}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: PopupMenuButton<_LocationAction>(
                            tooltip: 'Дії для місця',
                            onSelected: (action) => switch (action) {
                              _LocationAction.makePrimary => _setPrimary(
                                location,
                              ),
                              _LocationAction.rename => _rename(location),
                              _LocationAction.delete => _delete(location),
                            },
                            itemBuilder: (context) => [
                              if (!location.isPrimary)
                                const PopupMenuItem(
                                  value: _LocationAction.makePrimary,
                                  child: Text('Зробити основним'),
                                ),
                              const PopupMenuItem(
                                value: _LocationAction.rename,
                                child: Text('Перейменувати'),
                              ),
                              const PopupMenuItem(
                                value: _LocationAction.delete,
                                child: Text('Видалити'),
                              ),
                            ],
                          ),
                        ),
                        if (location.subqueue != '0')
                          SwitchListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                            ),
                            title: const Text('Нагадування для цієї адреси'),
                            value: location.notificationsEnabled,
                            onChanged: (enabled) =>
                                _setLocationNotifications(location, enabled),
                          ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

enum _LocationAction { makePrimary, rename, delete }

class _RenameLocationDialog extends StatefulWidget {
  const _RenameLocationDialog({required this.name});

  final String name;

  @override
  State<_RenameLocationDialog> createState() => _RenameLocationDialogState();
}

class _RenameLocationDialogState extends State<_RenameLocationDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.name);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Перейменувати місце'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Назва'),
      onSubmitted: (value) => Navigator.of(context).pop(value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Скасувати'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_controller.text),
        child: const Text('Зберегти'),
      ),
    ],
  );
}

class _PrimaryLabel extends StatelessWidget {
  const _PrimaryLabel();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(
        'Основне',
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: Theme.of(context).colorScheme.onPrimaryContainer),
      ),
    ),
  );
}
