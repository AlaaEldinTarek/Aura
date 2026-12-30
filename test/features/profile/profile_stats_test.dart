import 'dart:async';

import 'package:aura_app/core/models/task.dart';
import 'package:aura_app/core/providers/daily_prayer_status_provider.dart';
import 'package:aura_app/core/providers/task_provider.dart';
import 'package:aura_app/core/utils/desktop_refresh.dart';
import 'package:aura_app/core/models/prayer_record.dart';
import 'package:aura_app/features/profile/profile_stats.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fixed day, so the real prayer times and location services are not started.
class _FixedDayStatus extends DailyPrayerStatusNotifier {
  _FixedDayStatus(super.ref);

  @override
  DateTime computeEffectiveToday() => DateTime(2026, 12, 30);
}

void main() {
  testWidgets('T10: rebuilding Profile does not load the numbers again',
      (tester) async {
    var loads = 0;
    late StateSetter rebuild;
    late WidgetRef widgetRef;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserIdProvider.overrideWithValue('u1'),
        dailyPrayerStatusProvider.overrideWith(_FixedDayStatus.new),
        profileStatsLoaderProvider.overrideWithValue((uid) async {
          loads++;
          return (
            streak: loads,
            completionRate: 0.5,
            totalPrayers: 3,
            achievementCount: 1,
          );
        }),
      ],
      child: MaterialApp(
        home: StatefulBuilder(builder: (context, setState) {
          rebuild = setState;
          return Consumer(builder: (context, ref, _) {
            widgetRef = ref;
            return Text(
                '${ref.watch(profileStatsProvider).valueOrNull?.streak}');
          });
        }),
      ),
    ));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      rebuild(() {});
      await tester.pump();
    }
    expect(loads, 1);
    expect(find.text('1'), findsOneWidget);

    // A prayer marked anywhere in the app loads them once more, and the old
    // numbers stay on screen meanwhile.
    widgetRef
        .read(dailyPrayerStatusProvider.notifier)
        .updatePrayer('Fajr', PrayerStatus.onTime);
    await tester.pump();
    expect(find.text('null'), findsNothing);
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(find.text('2'), findsOneWidget);
  });

  test('task statistics count the 100 newest of the loaded list', () async {
    Task task(int i) => Task.fromJson({
          'id': '$i',
          'title': '$i',
          'isCompleted': i < 60 || i >= 100,
          'createdAt': DateTime(2026).toIso8601String(),
        });
    final container = ProviderContainer(overrides: [
      currentUserIdProvider.overrideWithValue('u1'),
      allTasksProvider.overrideWith(
          (ref) => Stream.value([for (var i = 0; i < 150; i++) task(i)])),
    ]);
    addTearDown(container.dispose);
    container.listen(taskStatisticsProvider, (_, __) {});
    await container.read(allTasksProvider.future);

    final stats = container.read(taskStatisticsProvider).requireValue;
    expect((stats.total, stats.completed, stats.pending), (100, 60, 40));
  });

  test('a failed refresh keeps the last task statistics', () async {
    final tasks = StreamController<List<Task>>();
    addTearDown(tasks.close);
    final container = ProviderContainer(overrides: [
      currentUserIdProvider.overrideWithValue('u1'),
      allTasksProvider.overrideWith((ref) => tasks.stream),
    ]);
    addTearDown(container.dispose);
    container.listen(taskStatisticsProvider, (_, __) {});
    tasks.add([
      Task.fromJson({
        'id': '1',
        'title': '1',
        'createdAt': DateTime(2026).toIso8601String(),
      }),
    ]);
    await Future<void>.delayed(Duration.zero);
    tasks.addError(Exception('unavailable'));
    await Future<void>.delayed(Duration.zero);

    expect(container.read(allTasksProvider).hasError, isTrue);
    expect(container.read(taskStatisticsProvider).requireValue.total, 1);
  });

  test('T12: today is read again after 5 minutes, or when the day changes', () {
    final last = DateTime(2026, 12, 30, 12);
    bool due(Duration since, {bool visible = true, bool dayChanged = false}) =>
        isPrayerRefreshDue(
          visible: visible,
          dayChanged: dayChanged,
          last: last,
          now: last.add(since),
        );
    expect(due(const Duration(minutes: 4, seconds: 59)), isFalse);
    expect(due(const Duration(minutes: 5)), isTrue);
    expect(due(const Duration(seconds: 30), dayChanged: true), isFalse,
        reason: 'the refresh on focus may still be running');
    expect(due(const Duration(minutes: 1), dayChanged: true), isTrue);
    expect(due(const Duration(hours: 9), visible: false, dayChanged: true),
        isFalse);
  });

  testWidgets('T12: no refresh while the window is hidden', (tester) async {
    var visible = true;
    var ticks = 0;
    final sub =
        desktopRefreshTicks(visible: () => visible).listen((_) => ticks++);

    await tester.pump(const Duration(minutes: 4, seconds: 59));
    expect(ticks, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(ticks, 1);

    visible = false;
    await tester.pump(const Duration(hours: 1));
    expect(ticks, 1);
    visible = true;
    await tester.pump(kDesktopRefreshInterval);
    expect(ticks, 2);
    // Not awaited: the future never completes in the test's fake time.
    unawaited(sub.cancel());
  });

  testWidgets('T12: hidden and minimized windows count as not visible',
      (tester) async {
    final binding = tester.binding;
    for (final (state, visible) in [
      (AppLifecycleState.resumed, true),
      (AppLifecycleState.inactive, true),
      (AppLifecycleState.hidden, false),
    ]) {
      binding.handleAppLifecycleStateChanged(state);
      expect(isAppVisible(), visible, reason: '$state');
    }
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
