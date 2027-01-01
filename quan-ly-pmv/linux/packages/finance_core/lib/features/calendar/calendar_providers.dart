import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../app/providers.dart';
import '../../core/database/record.dart';
import 'calendar_models.dart';
import 'calendar_native.dart';

final calendarNativeProvider = Provider<CalendarNative>(
  (_) => CalendarNative(),
);
final selectedMonthCalendarProvider = StateProvider<DateTime>(
  (_) => DateTime(DateTime.now().year, DateTime.now().month),
);

/// Occurrences of the visible month, keyed by wall day.
final calendarDaysProvider =
    FutureProvider<Map<DateTime, List<CalendarOccurrence>>>((ref) async {
      final month = ref.watch(selectedMonthCalendarProvider);
      final events = await ref.watch(
        recordsProvider(Entity.calendarEvents).future,
      );
      return groupByDay(
        events,
        DateTime.utc(month.year, month.month),
        DateTime.utc(month.year, month.month + 1),
      );
    });

/// Keeps the home-screen widget in step with local PMV data.
final calendarSnapshotProvider = FutureProvider<void>((ref) async {
  final native = ref.watch(calendarNativeProvider);
  // Signed out is explicit; a workspace that is still opening keeps the widget.
  if (ref.watch(sessionProvider.select((s) => s == null))) {
    await native.saveSnapshot(null);
    return;
  }
  final workspace = await ref.watch(workspaceProvider.future);
  if (workspace == null) return;
  final events = await ref.watch(recordsProvider(Entity.calendarEvents).future);
  final now = DateTime.now();
  final from = DateTime.utc(now.year, now.month - 1),
      to = DateTime.utc(now.year, now.month + 13);
  await native.saveSnapshot([
    for (final event in events) ...expandEvent(event, from, to),
  ]);
});
