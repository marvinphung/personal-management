import 'dart:convert';
import 'dart:io';
import 'package:finance_core/core/database/record.dart';
import 'package:finance_core/features/calendar/calendar_models.dart';
import 'package:flutter_test/flutter_test.dart';

Record event(Map<String, dynamic> data) =>
    Record.create(Entity.calendarEvents, 'u', {'title': 'E', ...data});

void main() {
  final cases =
      jsonDecode(
            File(
              '../../../calendar-fixtures/recurrence.json',
            ).readAsStringSync(),
          )
          as List;
  test('shared typed times', () {
    final times =
        jsonDecode(
              File(
                '../../../calendar-fixtures/time-input.json',
              ).readAsStringSync(),
            )
            as Map;
    for (final e in (times['valid'] as Map).entries) {
      final time = parseTime(e.key)!;
      expect(formatTime(DateTime.utc(2027).add(time)), e.value, reason: e.key);
    }
    for (final text in times['invalid'] as List) {
      expect(parseTime(text), isNull, reason: text);
    }
  });
  for (final c in cases) {
    test('shared recurrence: ${c['name']}', () {
      final found = expandEvent(
        event(Map<String, dynamic>.from(c['event'])),
        DateTime.parse('${c['from']}T00:00:00Z'),
        DateTime.parse('${c['to']}T00:00:00Z'),
      );
      expect([
        for (final o in found) [formatWall(o.start), formatWall(o.end)],
      ], c['expected']);
    });
  }

  test('days: midnight end, overnight, all-day first then by time', () {
    final days = groupByDay(
      [
        event({
          'title': 'Late',
          'starts_at': '2027-01-05T19:00:00',
          'ends_at': '2027-01-06T00:00:00',
        }),
        event({
          'title': 'Night',
          'starts_at': '2027-01-05T08:00:00',
          'ends_at': '2027-01-06T01:00:00',
        }),
        event({
          'title': 'Holiday',
          'all_day': true,
          'starts_at': '2027-01-05T00:00:00',
          'ends_at': '2027-01-06T00:00:00',
        }),
      ],
      DateTime.utc(2027, 1),
      DateTime.utc(2027, 2),
    );
    expect(days[DateTime.utc(2027, 1, 5)]!.map((o) => o.label), [
      'Holiday',
      'Night (08:00 - 01:00)',
      'Late (19:00 - 00:00)',
    ]);
    expect(days[DateTime.utc(2027, 1, 6)]!.map((o) => o.title), ['Night']);
  });
}
