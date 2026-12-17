import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:svitlopata/core/time/kyiv_time.dart';
import 'package:svitlopata/features/places/data/models/saved_location.dart';
import 'package:svitlopata/features/places/presentation/add_location_screen.dart';
import 'package:svitlopata/features/places/providers/place_providers.dart';
import 'package:svitlopata/features/notifications/providers/notification_providers.dart';
import 'package:svitlopata/features/schedule/data/models/schedule_snapshot.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/features/schedule/data/schedule_repository.dart';
import 'package:svitlopata/features/schedule/data/widget_data.dart';
import 'package:svitlopata/features/schedule/providers/schedule_display_provider.dart';
import 'package:svitlopata/features/update/app_update.dart';
import 'package:timezone/timezone.dart' as timezone;

const _widgetChannel = MethodChannel('svitlopata/widget');

Future<void> _updateHomeWidget(
  ScheduleSnapshot snapshot,
  ScheduleSnapshot? water,
) async {
  // The widget computes "now" itself, so only today's schedule belongs there.
  if (snapshot.date != scheduleDateKey(kyivDateForDay(0))) {
    return;
  }
  await saveWidgetData(await SharedPreferences.getInstance(), snapshot, water);
  try {
    await _widgetChannel.invokeMethod<void>('update');
  } on PlatformException {
    // The widget is optional on platforms where the Android channel is unavailable.
  } on MissingPluginException {
    // The widget is optional on platforms where the Android channel is unavailable.
  }
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  Timer? _clockTimer;
  String? _activeLocationId;
  int _selectedDay = 0;
  bool _isAddingLocation = false;
  ScheduleQuery? _manualOverrideQuery;
  ScheduleDisplay? _manualOverride;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) {
        setState(() {});
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _askNotificationsOnce();
      if (mounted) await offerUpdateIfAvailable(context);
    });
  }

  // Users who already have places were never asked (or the old prompt failed).
  Future<void> _askNotificationsOnce() async {
    try {
      final store = await ref.read(savedLocationStoreProvider.future);
      final granted = await requestNotificationsAfterFirstLocation(
        ref,
        savedLocationCount: store.readAll().length,
      );
      if (granted == true) {
        await rescheduleLocalNotifications(ref);
      }
    } on Exception {
      // Settings screen still lets the user enable notifications.
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  Future<void> _addLocation() async {
    if (_isAddingLocation) {
      return;
    }
    setState(() => _isAddingLocation = true);
    try {
      final location = await Navigator.of(context).push<SavedLocation>(
        MaterialPageRoute(builder: (_) => const AddLocationScreen()),
      );
      if (location == null || !mounted) {
        return;
      }
      final store = await ref.read(savedLocationStoreProvider.future);
      await store.save(location);
      ref.invalidate(savedLocationsProvider);
      try {
        final permissionResult = await requestNotificationsAfterFirstLocation(
          ref,
          savedLocationCount: store.readAll().length,
        );
        if (permissionResult == true) {
          await rescheduleLocalNotifications(ref);
        } else if (permissionResult == false && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Сповіщення не дозволені. Їх можна ввімкнути в налаштуваннях.',
              ),
            ),
          );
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
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Місце збережено, але не вдалося налаштувати сповіщення.',
              ),
            ),
          );
        }
      }
      if (mounted) {
        setState(() {
          _activeLocationId = location.id;
          _selectedDay = 0;
        });
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не вдалося зберегти місце. Спробуйте ще.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isAddingLocation = false);
      }
    }
  }

  Future<void> _refresh(ScheduleQuery query) async {
    try {
      final repository = await ref.read(scheduleRepositoryProvider.future);
      final display = await repository.refresh(
        subqueue: query.subqueue,
        date: query.date,
      );
      await rescheduleLocalNotifications(ref);
      ScheduleSnapshot? water;
      try {
        water = (await repository.refresh(
          subqueue: waterSubqueue,
          date: query.date,
        )).snapshot;
        ref.invalidate(
          scheduleDisplayProvider((subqueue: waterSubqueue, date: query.date)),
        );
      } on Exception {
        // Water row is secondary: the light schedule is already refreshed.
      }
      unawaited(_updateHomeWidget(display.snapshot, water));
      if (mounted) {
        setState(() {
          _manualOverrideQuery = query;
          _manualOverride = display;
        });
      }
    } on DioException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_scheduleError(error))));
    } on FormatException {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не вдалося прочитати графік.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final locationsAsync = ref.watch(savedLocationsProvider);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Positioned(
              top: -130,
              right: -120,
              child: _Glow(color: colors.primary.withValues(alpha: 0.13)),
            ),
            Positioned(
              bottom: -180,
              left: -100,
              child: _Glow(color: colors.secondary.withValues(alpha: 0.07)),
            ),
            locationsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _LoadError(
                // Error text helps diagnose from a user's screenshot.
                message: 'Не вдалося завантажити збережені місця.\n\n$error',
                onRetry: () => ref.invalidate(savedLocationsProvider),
              ),
              data: (locations) => locations.isEmpty
                  ? _OnboardingEmpty(
                      isAdding: _isAddingLocation,
                      onAdd: _addLocation,
                    )
                  : _buildHome(context, locations),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHome(BuildContext context, List<SavedLocation> locations) {
    final batchSubqueues = locations
        .map((location) => location.subqueue)
        .where((subqueue) => RegExp(r'^[1-6]\.[12]$').hasMatch(subqueue))
        .toSet()
        .take(12)
        .toList(growable: false);
    if (batchSubqueues.isNotEmpty) {
      ref.watch(batchScheduleDisplayProvider((
        subqueues: batchSubqueues,
        date: scheduleDateKey(kyivDateForDay(_selectedDay)),
      )));
    }
    final activeLocation = locations.firstWhere(
      (location) => location.id == _activeLocationId,
      orElse: () => locations.firstWhere(
        (location) => location.isPrimary,
        orElse: () => locations.first,
      ),
    );
    final date = kyivDateForDay(_selectedDay);
    final dateKey = scheduleDateKey(date);
    final query = (subqueue: activeLocation.subqueue, date: dateKey);
    final colors = Theme.of(context).colorScheme;

    return RefreshIndicator(
      onRefresh: () => _refresh(query),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 104),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: 50,
                            width: 140,
                            child: SvgPicture.asset(
                              'assets/icon/logo.svg',
                              alignment: Alignment.centerLeft,
                              fit: BoxFit.contain,
                            ),
                          ),
                          Text(
                            'Графік відключень · ХОЕ',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Оновити графік',
                      onPressed: () => _refresh(query),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 42,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final location in locations)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(
                              '${location.name} · ${location.subqueue}',
                            ),
                            selected: activeLocation.id == location.id,
                            onSelected: (_) {
                              setState(() {
                                _activeLocationId = location.id;
                                _selectedDay = 0;
                              });
                            },
                          ),
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 18),
                        label: const Text('Додати'),
                        onPressed: _isAddingLocation ? null : _addLocation,
                      ),
                    ],
                  ),
                ),
                if (activeLocation.subqueue == '0')
                  const _UnknownQueueCard()
                else
                  _SchedulePanel(
                    key: ValueKey('${activeLocation.id}:$dateKey'),
                    query: query,
                    dayOffset: _selectedDay,
                    displayOverride: _manualOverrideQuery == query
                        ? _manualOverride
                        : null,
                    onRefresh: () => _refresh(query),
                    onDayChanged: (day) => setState(() => _selectedDay = day),
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _OnboardingEmpty extends StatelessWidget {
  const _OnboardingEmpty({required this.isAdding, required this.onAdd});

  final bool isAdding;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bolt_rounded, size: 56, color: colors.secondary),
            const SizedBox(height: 16),
            Text(
              'Світлопата',
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Text(
              'Дізнавайтеся, коли буде світло. '
              'Додайте адресу або підчергу, щоб почати.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: isAdding ? null : onAdd,
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Додати перше місце'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SchedulePanel extends ConsumerWidget {
  const _SchedulePanel({
    super.key,
    required this.query,
    required this.dayOffset,
    required this.displayOverride,
    required this.onRefresh,
    required this.onDayChanged,
  });

  final ScheduleQuery query;
  final int dayOffset;
  final ScheduleDisplay? displayOverride;
  final VoidCallback onRefresh;
  final ValueChanged<int> onDayChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waterQuery = (subqueue: waterSubqueue, date: query.date);
    final water = ref.watch(scheduleDisplayProvider(waterQuery)).value?.snapshot;
    ref.listen<AsyncValue<ScheduleDisplay>>(scheduleDisplayProvider(query), (
      previous,
      next,
    ) {
      if (next is AsyncData<ScheduleDisplay>) {
        unawaited(rescheduleLocalNotifications(ref));
        unawaited(_updateHomeWidget(next.value.snapshot, water));
      }
    });
    ref.listen<AsyncValue<ScheduleDisplay>>(scheduleDisplayProvider(waterQuery), (
      previous,
      next,
    ) {
      final light = displayOverride ?? ref.read(scheduleDisplayProvider(query)).value;
      if (next is AsyncData<ScheduleDisplay> && light != null) {
        unawaited(_updateHomeWidget(light.snapshot, next.value.snapshot));
      }
    });
    if (displayOverride != null) {
      return _ScheduleCard(
        display: displayOverride!,
        water: water,
        dayOffset: dayOffset,
        onDayChanged: onDayChanged,
      );
    }
    final scheduleAsync = ref.watch(scheduleDisplayProvider(query));
    return scheduleAsync.when(
      loading: () => const _ScheduleLoading(),
      error: (error, _) => _ScheduleError(
        message: error is DioException
            ? _scheduleError(error)
            : 'Не вдалося прочитати графік.',
        isNotPublished:
            error is DioException &&
            (error.response?.statusCode == 404 ||
                _apiErrorCode(error) == 'SCHEDULE_NOT_FOUND'),
        onRetry: onRefresh,
      ),
      data: (display) => _ScheduleCard(
        display: display,
        water: water,
        dayOffset: dayOffset,
        onDayChanged: onDayChanged,
      ),
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.display,
    required this.water,
    required this.dayOffset,
    required this.onDayChanged,
  });

  final ScheduleDisplay display;
  final ScheduleSnapshot? water;
  final int dayOffset;
  final ValueChanged<int> onDayChanged;

  @override
  Widget build(BuildContext context) {
    final schedule = display.snapshot;
    final colors = Theme.of(context).colorScheme;
    final isToday = dayOffset == 0;
    final now = kyivNow();
    final currentMinute = now.hour * 60 + now.minute;
    final status = isToday ? schedule.statusAtMinute(currentMinute) : null;
    final nextChange = isToday ? _nextChange(schedule, currentMinute) : null;
    final isOff = status == ScheduleStatus.off;
    final statusColor = isOff
        ? const Color(0xFFFF7B7B)
        : const Color(0xFF69D7A5);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (display.isCached)
              _InfoBanner(
                icon: Icons.cloud_off_outlined,
                text: display.refreshError ?? 'Показано збережений графік.',
              ),
            if (!display.isCached && display.refreshError != null)
              _InfoBanner(
                icon: Icons.info_outline,
                text: display.refreshError!,
              ),
            if (isToday && status != null)
              Row(
                children: [
                  Icon(
                    status == ScheduleStatus.off
                        ? Icons.power_off_rounded
                        : Icons.bolt_rounded,
                    color: statusColor,
                    size: 28,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _statusText(status),
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ],
              )
            else
              Text(
                'Графік на завтра',
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            const SizedBox(height: 8),
            if (isToday)
              Text(
                nextChange == null
                    ? 'Змін до кінця доби більше немає'
                    : '${_changeText(nextChange.status)} о '
                          '${formatMinute(nextChange.minute)} · '
                          '${_countdown(nextChange.minute - currentMinute)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            const SizedBox(height: 18),
            _ScheduleTimeline(
              intervals: schedule.intervals,
              waterIntervals: water?.intervals,
              now: now,
              showCurrentTime: isToday,
            ),
            if (isToday && water != null) ...[
              const SizedBox(height: 12),
              Text(
                switch (water!.statusAtMinute(currentMinute)) {
                  ScheduleStatus.on => 'Вода: є',
                  ScheduleStatus.off => 'Вода: планове відключення',
                  _ => 'Вода: графік невідомий',
                },
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
            const SizedBox(height: 18),
            Text(
              schedule.intervals.isEmpty
                  ? 'Планових відключень немає'
                  : 'Інтервали відключень',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (schedule.intervals.isNotEmpty)
              ...schedule.intervals.map(
                (interval) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.power_off_outlined,
                        size: 18,
                        color: Color(0xFFFF7B7B),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${formatMinute(interval.startMinute)} – '
                        '${formatMinute(interval.endMinute)}',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ],
                  ),
                ),
              ),
            const Divider(height: 24),
            Text(
              'Відключення за добу · ${_duration(schedule.totalOutageMinutes)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            _TimestampRow(
              label: 'Дані ХОЕ',
              value: schedule.publishedAt == null
                  ? 'Час публікації невідомий'
                  : _kyivTime(schedule.publishedAt!),
            ),
            const SizedBox(height: 4),
            _TimestampRow(
              label: display.isCached ? 'Кеш графіка' : 'Перевірено',
              value: _kyivTime(schedule.fetchedAt),
            ),
            if (!isToday)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Для завтрашньої дати показано інтервали; '
                  'статус зараз стосується сьогодні.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
              ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  ),
                  textStyle: WidgetStatePropertyAll(
                    Theme.of(context).textTheme.labelMedium,
                  ),
                ),
                segments: const [
                  ButtonSegment(value: 0, label: Text('Сьогодні')),
                  ButtonSegment(value: 1, label: Text('Завтра')),
                ],
                selected: {dayOffset},
                onSelectionChanged: (selection) =>
                    onDayChanged(selection.first),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScheduleTimeline extends StatelessWidget {
  const _ScheduleTimeline({
    required this.intervals,
    required this.waterIntervals,
    required this.now,
    required this.showCurrentTime,
  });

  final List<ScheduleInterval> intervals;
  final List<ScheduleInterval>? waterIntervals;
  final DateTime now;
  final bool showCurrentTime;

  @override
  Widget build(BuildContext context) {
    final time = formatMinute(now.hour * 60 + now.minute);
    String describe(List<ScheduleInterval> items) => items.isEmpty
        ? 'немає'
        : items
              .map(
                (item) =>
                    '${formatMinute(item.startMinute)}–${formatMinute(item.endMinute)}',
              )
              .join(', ');
    final water = waterIntervals;
    return Semantics(
      label:
          'Шкала на 24 години. Зараз $time. '
          'Інтервали відключення світла: ${describe(intervals)}.'
          '${water == null ? '' : ' Вода відсутня: ${describe(water)}.'}',
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.schedule_rounded, size: 18),
              const SizedBox(width: 7),
              Text(
                showCurrentTime ? 'Зараз · $time' : 'Графік за 24 години',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: water == null ? 76 : 96,
            child: CustomPaint(
              painter: _ScheduleTimelinePainter(
                intervals: intervals,
                waterIntervals: water,
                currentMinute: now.hour * 60 + now.minute,
                showCurrentTime: showCurrentTime,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              const _TimelineLegend(color: _lightOnColor, label: 'Світло є'),
              const _TimelineLegend(color: _lightOffColor, label: 'Світла немає'),
              if (water != null) ...const [
                _TimelineLegend(color: _waterOnColor, label: 'Вода є'),
                _TimelineLegend(color: _waterOffColor, label: 'Води немає'),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

// Colors from the widget design (Віджети/*.png).
const _lightOnColor = Color(0xFF2AFF7B);
const _lightOffColor = Color(0xFFFF5659);
const _waterOnColor = Color(0xFF2AD8FF);
const _waterOffColor = Color(0xFF8D8D8D);
const _nowColor = Color(0xFFF6FF00);

class _ScheduleTimelinePainter extends CustomPainter {
  const _ScheduleTimelinePainter({
    required this.intervals,
    required this.waterIntervals,
    required this.currentMinute,
    required this.showCurrentTime,
  });

  final List<ScheduleInterval> intervals;
  final List<ScheduleInterval>? waterIntervals;
  final int currentMinute;
  final bool showCurrentTime;

  static const _textColor = Color(0xFFC8D5EA);

  @override
  void paint(Canvas canvas, Size size) {
    const horizontalInset = 12.0;
    const trackTop = 26.0;
    final water = waterIntervals;
    final rowHeight = water == null ? 24.0 : 20.0;
    final trackLeft = horizontalInset;
    final trackWidth = math.max(0.0, size.width - horizontalInset * 2);
    final trackBottom = trackTop + rowHeight * (water == null ? 1 : 2);
    double xOf(int minute) => trackLeft + trackWidth * minute / 1440;

    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(trackLeft, trackTop, trackLeft + trackWidth, trackBottom),
        const Radius.circular(8),
      ),
    );
    void drawRow(
      List<ScheduleInterval> items,
      double top,
      Color onColor,
      Color offColor,
    ) {
      final bottom = top + rowHeight;
      canvas.drawRect(
        Rect.fromLTRB(trackLeft, top, trackLeft + trackWidth, bottom),
        Paint()..color = onColor,
      );
      for (final interval in items) {
        canvas.drawRect(
          Rect.fromLTRB(xOf(interval.startMinute), top, xOf(interval.endMinute), bottom),
          Paint()..color = offColor,
        );
      }
    }

    drawRow(intervals, trackTop, _lightOnColor, _lightOffColor);
    if (water != null) {
      drawRow(water, trackTop + rowHeight, _waterOnColor, _waterOffColor);
    }
    canvas.restore();

    final tickPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..strokeWidth = 1.2;
    List<int> boundaries(List<ScheduleInterval> items) => {
      for (final interval in items) ...[interval.startMinute, interval.endMinute],
    }.where((minute) => minute > 0 && minute < 1440).toList()..sort();

    void drawLabels(List<int> minutes, {required bool above}) {
      var lastRight = double.negativeInfinity;
      for (final minute in minutes) {
        final x = xOf(minute);
        canvas.drawLine(
          Offset(x, above ? trackTop - 5 : trackBottom - rowHeight),
          Offset(x, above ? trackTop + rowHeight : trackBottom + 5),
          tickPaint,
        );
        final text = TextPainter(
          text: TextSpan(
            text: formatMinute(minute),
            style: const TextStyle(
              color: _textColor,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final labelX = (x - text.width / 2).clamp(
          trackLeft,
          trackLeft + trackWidth - text.width,
        );
        // Skip a label that would overlap the previous one; the tick still shows.
        if (labelX < lastRight + 2) {
          continue;
        }
        lastRight = labelX + text.width;
        text.paint(
          canvas,
          Offset(labelX, above ? trackTop - 21 : trackBottom + 7),
        );
      }
    }

    drawLabels(boundaries(intervals), above: true);
    if (water != null) {
      drawLabels(boundaries(water), above: false);
    }

    if (showCurrentTime) {
      final x = xOf(currentMinute);
      final paint = Paint()..color = _nowColor;
      canvas.drawLine(
        Offset(x, trackTop - 8),
        Offset(x, trackBottom),
        paint..strokeWidth = 3,
      );
      canvas.drawCircle(Offset(x, trackTop - 8), 4.5, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ScheduleTimelinePainter oldDelegate) =>
      oldDelegate.intervals != intervals ||
      oldDelegate.waterIntervals != waterIntervals ||
      oldDelegate.currentMinute != currentMinute ||
      oldDelegate.showCurrentTime != showCurrentTime;
}

class _TimelineLegend extends StatelessWidget {
  const _TimelineLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _TimestampRow extends StatelessWidget {
  const _TimestampRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

class _ScheduleLoading extends StatelessWidget {
  const _ScheduleLoading();

  @override
  Widget build(BuildContext context) => const Card(
    child: Padding(
      padding: EdgeInsets.all(30),
      child: Center(
        child: Column(
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 14),
            Text('Завантажуємо графік…'),
          ],
        ),
      ),
    ),
  );
}

class _ScheduleError extends StatelessWidget {
  const _ScheduleError({
    required this.message,
    required this.isNotPublished,
    required this.onRetry,
  });

  final String message;
  final bool isNotPublished;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        children: [
          Icon(
            isNotPublished
                ? Icons.event_busy_outlined
                : Icons.cloud_off_outlined,
            size: 32,
          ),
          const SizedBox(height: 10),
          Text(
            isNotPublished ? 'Графік не опубліковано' : message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (!isNotPublished) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Спробувати ще'),
            ),
          ],
        ],
      ),
    ),
  );
}

class _UnknownQueueCard extends StatelessWidget {
  const _UnknownQueueCard();

  @override
  Widget build(BuildContext context) => const Card(
    child: Padding(
      padding: EdgeInsets.all(22),
      child: Text(
        'ХОЕ не визначило підчергу для цього місця. '
        'Погодинний графік недоступний.',
        textAlign: TextAlign.center,
      ),
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Повторити')),
        ],
      ),
    ),
  );
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: 280,
      height: 280,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: color, blurRadius: 100, spreadRadius: 40)],
      ),
    ),
  );
}

({int minute, ScheduleStatus status})? _nextChange(
  ScheduleSnapshot schedule,
  int currentMinute,
) {
  final changes = <({int minute, ScheduleStatus status})>[];
  for (final interval in schedule.intervals) {
    if (interval.startMinute > currentMinute) {
      changes.add((minute: interval.startMinute, status: ScheduleStatus.off));
    }
    if (interval.endMinute > currentMinute) {
      changes.add((minute: interval.endMinute, status: ScheduleStatus.on));
    }
  }
  changes.sort((a, b) => a.minute.compareTo(b.minute));
  return changes.isEmpty ? null : changes.first;
}

String _statusText(ScheduleStatus status) => switch (status) {
  ScheduleStatus.on => 'Світло є',
  ScheduleStatus.off => 'Світла немає',
  ScheduleStatus.unpublished => 'Графік не опубліковано',
  ScheduleStatus.unknown => 'Статус невідомий',
};

String _changeText(ScheduleStatus status) => switch (status) {
  ScheduleStatus.off => 'Вимкнення',
  ScheduleStatus.on => 'Відновлення',
  _ => 'Зміна',
};

String _countdown(int minutes) {
  if (minutes < 60) {
    return 'через $minutes хв';
  }
  final hours = minutes ~/ 60;
  final remainder = minutes % 60;
  return remainder == 0 ? 'через $hours год' : 'через $hours год $remainder хв';
}

String _duration(int minutes) {
  if (minutes == 0) {
    return '0 хв';
  }
  final hours = minutes ~/ 60;
  final remainder = minutes % 60;
  return hours == 0
      ? '$remainder хв'
      : remainder == 0
      ? '$hours год'
      : '$hours год $remainder хв';
}

String _kyivTime(DateTime timestamp) {
  final local = timezone.TZDateTime.from(
    timestamp,
    timezone.getLocation('Europe/Kyiv'),
  );
  return '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')} '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

String? _apiErrorCode(DioException error) {
  final data = error.response?.data;
  return data is Map<String, dynamic> ? data['code'] as String? : null;
}

String _scheduleError(DioException error) {
  final data = error.response?.data;
  if (data is Map<String, dynamic> && data['error'] is String) {
    return data['error'] as String;
  }
  if (error.type == DioExceptionType.connectionError ||
      error.type == DioExceptionType.connectionTimeout ||
      error.type == DioExceptionType.receiveTimeout) {
    return 'Немає зв’язку. Перевірте інтернет і спробуйте ще.';
  }
  return 'Не вдалося завантажити графік. Спробуйте ще.';
}
