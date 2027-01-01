import 'dart:convert';
import 'package:flutter/services.dart';
import 'calendar_models.dart';

/// Android bridge: publishes the widget snapshot and reads Google once for import.
class CalendarNative {
  static const _channel = MethodChannel('personal_finance/calendar');

  /// Null clears the previous owner's events.
  Future<void> saveSnapshot(List<CalendarOccurrence>? occurrences) =>
      _channel.invokeMethod<void>('saveSnapshot', {
        'events': occurrences == null
            ? null
            : jsonEncode([
                for (final o in occurrences)
                  {
                    'title': o.title,
                    'start': formatWall(o.start),
                    'end': formatWall(o.end),
                    'allDay': o.allDay,
                  },
              ]),
      });

  Future<bool> requestPermission() async =>
      await _channel.invokeMethod<bool>('requestPermission') ?? false;
  Future<List<Map<String, dynamic>>> calendars() => _rows('getCalendars');
  Future<List<int>> selectedIds() async =>
      await _channel.invokeListMethod<int>('loadSelectedIds') ?? [];
  Future<List<Map<String, dynamic>>> events(List<int> calendarIds) =>
      _rows('getGoogleEvents', {'calendarIds': calendarIds});
  Future<List<Map<String, dynamic>>> instances(
    List<int> calendarIds,
    DateTime start,
    DateTime end,
  ) => _rows('getInstances', {
    'calendarIds': calendarIds,
    'startMs': start.millisecondsSinceEpoch,
    'endMs': end.millisecondsSinceEpoch,
  });

  Future<List<Map<String, dynamic>>> _rows(
    String method, [
    Object? args,
  ]) async => (await _channel.invokeListMethod<Map>(method, args) ?? [])
      .map((m) => Map<String, dynamic>.from(m))
      .toList();
}
