import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:svitlopata/features/schedule/data/schedule_repository.dart';
import 'package:svitlopata/features/schedule/providers/schedule_providers.dart';

typedef ScheduleQuery = ({String subqueue, String date});
typedef BatchScheduleQuery = ({List<String> subqueues, String date});

final scheduleRepositoryProvider = FutureProvider<ScheduleRepository>((
  ref,
) async {
  final api = ref.watch(scheduleApiProvider);
  final cache = await ref.watch(scheduleCacheProvider.future);
  return ScheduleRepository(api: api, cache: cache);
});

final scheduleDisplayProvider = FutureProvider.autoDispose
    .family<ScheduleDisplay, ScheduleQuery>((ref, query) async {
      final repository = await ref.watch(scheduleRepositoryProvider.future);
      return repository.load(subqueue: query.subqueue, date: query.date);
    });

final batchScheduleDisplayProvider = FutureProvider.autoDispose
    .family<List<ScheduleDisplay>, BatchScheduleQuery>((ref, query) async {
      final repository = await ref.watch(scheduleRepositoryProvider.future);
      return repository.loadBatch(
        subqueues: query.subqueues,
        date: query.date,
      );
    });
