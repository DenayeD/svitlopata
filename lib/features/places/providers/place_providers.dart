import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/features/places/data/models/saved_location.dart';
import 'package:svitlopata/features/places/data/saved_location_store.dart';
import 'package:svitlopata/features/places/data/queue_search_api.dart';
import 'package:svitlopata/core/network/dio_provider.dart';

final savedLocationStoreProvider = FutureProvider<SavedLocationStore>((
  ref,
) async {
  final preferences = await SharedPreferences.getInstance();
  return SavedLocationStore(preferences);
});

final savedLocationsProvider = FutureProvider<List<SavedLocation>>((ref) async {
  final store = await ref.watch(savedLocationStoreProvider.future);
  return store.readAll();
});

final queueSearchApiProvider = Provider<QueueSearchApi>(
  (ref) => QueueSearchApi(ref.watch(dioProvider)),
);
