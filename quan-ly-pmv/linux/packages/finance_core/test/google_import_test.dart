import 'package:finance_core/core/database/finance_repository.dart';
import 'package:finance_core/core/database/local_database.dart';
import 'package:finance_core/core/database/record.dart';
import 'package:finance_core/features/calendar/calendar_models.dart';
import 'package:finance_core/features/calendar/google_import.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> row(
  int id,
  DateTime start, [
  Map<String, dynamic>? more,
]) => {
  'id': id,
  'syncId': 'g$id',
  'title': 'Event $id',
  'start': start.millisecondsSinceEpoch,
  'end': start.add(const Duration(hours: 1)).millisecondsSinceEpoch,
  'allDay': false,
  'sameZone': true,
  'cancelled': false,
  'color': 0xFF1565C0,
  ...?more,
};

void main() {
  final start = DateTime.utc(2027, 1, 5, 9);
  late LocalDatabase db;
  late FinanceRepository repo;
  setUp(() => repo = FinanceRepository(db = LocalDatabase.memory(), 'user'));
  tearDown(() => db.close());

  test('rules PMV can express', () {
    expect(mapRule('FREQ=WEEKLY;BYDAY=TU,TH;WKST=SU', start, false), {
      'repeat_freq': 'weekly',
      'repeat_interval': 1,
      'repeat_weekdays': [2, 4],
      'repeat_until': null,
    });
    String? until(String rule, [DateTime? s, bool allDay = false]) =>
        mapRule(rule, s ?? start, allDay)?['repeat_until'] as String?;
    expect(until('FREQ=DAILY;COUNT=3'), '2027-01-07');
    expect(
      until('FREQ=MONTHLY;COUNT=3', DateTime.utc(2027, 1, 31, 9)),
      '2027-05-31',
    );
    expect(until('FREQ=DAILY;UNTIL=20270110T085959'), '2027-01-09');
    expect(until('FREQ=DAILY;UNTIL=20270110T090000'), '2027-01-10');
    expect(
      until('FREQ=DAILY;UNTIL=20270110', DateTime.utc(2027, 1, 5), true),
      '2027-01-10',
    );
  });

  test('rules PMV cannot express are not approximated', () {
    for (final rule in [
      'FREQ=MONTHLY;BYDAY=2TU',
      'FREQ=MONTHLY;BYMONTHDAY=-1',
      'FREQ=WEEKLY;BYDAY=MO',
      'FREQ=WEEKLY;INTERVAL=2;BYDAY=SU,TU;WKST=SU',
      'FREQ=HOURLY',
      'FREQ=YEARLY;BYMONTH=3',
      'FREQ=DAILY;BYSETPOS=1',
    ]) {
      expect(mapRule(rule, start, false), isNull, reason: rule);
    }
  });

  test('exceptions, all-day events and complex rules', () async {
    final local = DateTime(2027, 1, 5, 9);
    final plan = await planGoogleImport(
      repo,
      [
        row(1, local, {
          'rrule': 'FREQ=WEEKLY;BYDAY=TU',
          'end': null,
          'duration': 'P3600S',
          'exdate': '20270119T090000',
        }),
        row(2, DateTime(2027, 1, 13, 14), {
          'originalSyncId': 'g1',
          'originalTime': DateTime(2027, 1, 12, 9).millisecondsSinceEpoch,
        }),
        row(3, local, {
          'originalSyncId': 'g1',
          'originalTime': DateTime(2027, 1, 26, 9).millisecondsSinceEpoch,
          'cancelled': true,
        }),
        row(4, DateTime.utc(2027, 1, 8), {
          'allDay': true,
          'end': DateTime.utc(2027, 1, 10).millisecondsSinceEpoch,
        }),
        row(5, local, {'rrule': 'FREQ=MONTHLY;BYDAY=1TU'}),
        row(6, local, {'end': null, 'title': 'Broken'}),
      ],
      [
        for (final d in [DateTime(2027, 1, 5, 9), DateTime(2027, 2, 2, 9)])
          {
            'id': 5,
            'dtStart': d.millisecondsSinceEpoch,
            'dtEnd': d.add(const Duration(hours: 1)).millisecondsSinceEpoch,
          },
      ],
    );
    expect(plan.expanded, ['Event 5']);
    expect(plan.failed, ['Broken']);
    final byTitle = <String, List<Record>>{};
    for (final e in plan.events) {
      (byTitle[e.text('title')] ??= []).add(e);
    }
    expect(byTitle['Event 1']!.single.data['excluded_dates'], [
      '2027-01-12',
      '2027-01-19',
      '2027-01-26',
    ]);
    expect(byTitle['Event 1']!.single.text('ends_at'), '2027-01-05T10:00:00');
    expect(byTitle['Event 2']!.single.text('starts_at'), '2027-01-13T14:00:00');
    expect(byTitle['Event 3'], isNull);
    expect(byTitle['Event 4']!.single.text('starts_at'), '2027-01-08T00:00:00');
    expect(byTitle['Event 4']!.single.text('ends_at'), '2027-01-10T00:00:00');
    expect(byTitle['Event 5'], hasLength(2));
    expect(byTitle['Event 2']!.single.text('color'), 'blue');
    await saveGoogleImport(repo, plan);
    expect(
      expandEvent(
        byTitle['Event 1']!.single,
        DateTime.utc(2027),
        DateTime.utc(2027, 2),
      ),
      hasLength(1),
    );
  });

  test(
    'a second import keeps edits and deletions; batches stay within 100',
    () async {
      final rows = [
        for (var i = 0; i < 150; i++) row(i, start.add(Duration(days: i))),
      ];
      final first = await planGoogleImport(repo, rows, []);
      await saveGoogleImport(repo, first);
      expect((await db.pending()).map((p) => p.rows.length), [100, 50]);
      await repo.remove(first.events.first);
      await repo.save(first.events[1].patch({'title': 'Edited'}));
      final second = await planGoogleImport(repo, rows, []);
      expect(second.events, isEmpty);
      expect(second.alreadyImported, 150);
      expect(await db.list(Entity.calendarEvents), hasLength(149));
    },
  );
}
