import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/features/places/data/models/saved_location.dart';

class SavedLocationStore {
  const SavedLocationStore(this._preferences);

  static const _storageKey = 'saved_locations_v1';
  final SharedPreferences _preferences;

  List<SavedLocation> readAll() {
    final encoded = _preferences.getString(_storageKey);
    if (encoded == null) {
      return const [];
    }
    final decoded = jsonDecode(encoded);
    if (decoded is! List) {
      throw const FormatException('Saved locations must be a JSON list');
    }
    return decoded
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Invalid saved location entry');
          }
          return SavedLocation.fromJson(item);
        })
        .toList(growable: false);
  }

  Future<void> save(SavedLocation location) async {
    final locations = readAll();
    final updated = [
      ...locations,
      SavedLocation(
        id: location.id,
        name: location.name,
        subqueue: location.subqueue,
        isPrimary: locations.isEmpty,
        address: location.address,
        notificationsEnabled: location.notificationsEnabled,
      ),
    ];
    await _write(updated);
  }

  Future<void> setPrimary(String id) async {
    final locations = readAll();
    if (!locations.any((location) => location.id == id)) {
      throw StateError('Saved location not found');
    }
    await _write([
      for (final location in locations)
        SavedLocation(
          id: location.id,
          name: location.name,
          subqueue: location.subqueue,
          isPrimary: location.id == id,
          address: location.address,
          notificationsEnabled: location.notificationsEnabled,
        ),
    ]);
  }

  Future<void> rename(String id, String name) async {
    final normalizedName = name.trim();
    if (normalizedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Must not be empty');
    }
    final locations = readAll();
    if (!locations.any((location) => location.id == id)) {
      throw StateError('Saved location not found');
    }
    await _write([
      for (final location in locations)
        SavedLocation(
          id: location.id,
          name: location.id == id ? normalizedName : location.name,
          subqueue: location.subqueue,
          isPrimary: location.isPrimary,
          address: location.address,
          notificationsEnabled: location.notificationsEnabled,
        ),
    ]);
  }

  Future<void> setNotificationsEnabled(String id, bool enabled) async {
    final locations = readAll();
    if (!locations.any((location) => location.id == id)) {
      throw StateError('Saved location not found');
    }
    await _write([
      for (final location in locations)
        SavedLocation(
          id: location.id,
          name: location.name,
          subqueue: location.subqueue,
          isPrimary: location.isPrimary,
          address: location.address,
          notificationsEnabled: location.id == id
              ? enabled
              : location.notificationsEnabled,
        ),
    ]);
  }

  Future<void> delete(String id) async {
    final locations = readAll();
    if (!locations.any((location) => location.id == id)) {
      throw StateError('Saved location not found');
    }
    final remaining = locations
        .where((location) => location.id != id)
        .toList(growable: false);
    if (remaining.isNotEmpty &&
        !remaining.any((location) => location.isPrimary)) {
      final first = remaining.first;
      await _write([
        for (final location in remaining)
          SavedLocation(
            id: location.id,
            name: location.name,
            subqueue: location.subqueue,
            isPrimary: location.id == first.id,
            address: location.address,
            notificationsEnabled: location.notificationsEnabled,
          ),
      ]);
      return;
    }
    await _write(remaining);
  }

  Future<void> _write(List<SavedLocation> locations) async {
    await _preferences.setString(
      _storageKey,
      jsonEncode(locations.map((location) => location.toJson()).toList()),
    );
  }
}
