import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/features/places/data/models/saved_location.dart';
import 'package:svitlopata/features/places/data/saved_location_store.dart';

void main() {
  test(
    'loads locations saved before per-location notifications existed',
    () async {
      SharedPreferences.setMockInitialValues({
        'saved_locations_v1': jsonEncode([
          {'id': 'home', 'name': 'Дім', 'subqueue': '2.1', 'isPrimary': true},
        ]),
      });
      final preferences = await SharedPreferences.getInstance();

      final location = SavedLocationStore(preferences).readAll().single;

      expect(location.notificationsEnabled, isTrue);
    },
  );

  test('keeps the existing primary location when adding another', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = SavedLocationStore(preferences);

    await store.save(
      const SavedLocation(
        id: 'home',
        name: 'Дім',
        subqueue: '2.1',
        isPrimary: false,
        address: 'Хмельницький, Подільська, 1',
      ),
    );
    await store.save(
      const SavedLocation(
        id: 'work',
        name: 'Робота',
        subqueue: '4.2',
        isPrimary: false,
      ),
    );

    final locations = store.readAll();
    expect(locations, hasLength(2));
    expect(locations.first.isPrimary, isTrue);
    expect(locations.first.address, 'Хмельницький, Подільська, 1');
    expect(locations.first.notificationsEnabled, isTrue);
    expect(locations.last.isPrimary, isFalse);
  });

  test(
    'promotes a location and assigns a new primary after deletion',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final store = SavedLocationStore(preferences);
      await store.save(
        const SavedLocation(
          id: 'home',
          name: 'Дім',
          subqueue: '2.1',
          isPrimary: false,
        ),
      );
      await store.save(
        const SavedLocation(
          id: 'work',
          name: 'Робота',
          subqueue: '4.2',
          isPrimary: false,
        ),
      );

      await store.setPrimary('work');
      await store.rename('work', 'Офіс');
      await store.setNotificationsEnabled('work', false);
      var locations = store.readAll();
      expect(locations.first.isPrimary, isFalse);
      expect(locations.last.name, 'Офіс');
      expect(locations.last.isPrimary, isTrue);
      expect(locations.last.notificationsEnabled, isFalse);

      await store.delete('work');
      locations = store.readAll();
      expect(locations, hasLength(1));
      expect(locations.single.id, 'home');
      expect(locations.single.isPrimary, isTrue);
    },
  );
}
