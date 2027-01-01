import 'package:finance_core/core/database/finance_repository.dart';
import 'package:finance_core/core/database/local_database.dart';
import 'package:finance_core/core/database/record.dart';
import 'package:finance_core/features/calendar/calendar_models.dart';
import 'package:finance_core/features/calendar/calendar_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late LocalDatabase db;
  late FinanceRepository repo;
  late CalendarService service;
  const weekly = {
    'title': 'Họp',
    'starts_at': '2027-01-05T09:00:00',
    'ends_at': '2027-01-05T10:00:00',
    'repeat_freq': 'weekly',
    'repeat_interval': 1,
    'repeat_weekdays': [2],
    'repeat_until': null,
  };
  setUp(() {
    db = LocalDatabase.memory();
    repo = FinanceRepository(db, 'user');
    service = CalendarService(repo);
  });
  tearDown(() => db.close());
  Future<List<CalendarOccurrence>> january() async => [
    for (final e in await db.list(Entity.calendarEvents))
      ...expandEvent(e, DateTime.utc(2027), DateTime.utc(2027, 2)),
  ]..sort((a, b) => a.start.compareTo(b.start));
  Future<List<String>> labels() async => [
    for (final o in await january()) '${o.start.day} ${o.label}',
  ];
  Future<CalendarOccurrence> only(int day) async =>
      (await january()).firstWhere((o) => o.start.day == day);

  test('moving a plain event keeps its clock and length', () async {
    await service.create({
      'title': 'Chuyến đi',
      'starts_at': '2027-01-10T22:00:00',
      'ends_at': '2027-01-12T06:30:00',
    });
    await service.moveAll((await january()).single, -3);
    final e = (await db.list(Entity.calendarEvents)).single;
    expect(e.text('starts_at'), '2027-01-07T22:00:00');
    expect(e.text('ends_at'), '2027-01-09T06:30:00');
  });

  test('moving one occurrence leaves the rest in place', () async {
    await service.create(weekly);
    await service.moveOne(await only(12), 2);
    expect(await labels(), [
      '5 Họp (09:00 - 10:00)',
      '14 Họp (09:00 - 10:00)',
      '19 Họp (09:00 - 10:00)',
      '26 Họp (09:00 - 10:00)',
    ]);
    expect(await db.pending(), hasLength(2));
  });

  test('moving a series carries weekdays, end and skipped dates', () async {
    await service.create({
      ...weekly,
      'repeat_weekdays': [2, 7],
      'repeat_until': '2027-01-20',
      'excluded_dates': ['2027-01-12'],
    });
    // 5, 10, 17 and 19 remain; the 12th was skipped.
    await service.moveAll(await only(10), 1);
    expect([for (final o in await january()) o.start.day], [6, 11, 18, 20]);
    final e = (await db.list(Entity.calendarEvents)).single;
    expect(e.data['repeat_weekdays'], [1, 3]);
    expect(e.data['repeat_until'], '2027-01-21');
    expect(e.data['excluded_dates'], ['2027-01-13']);
  });

  test('a series moves as one only when every date can follow', () {
    bool can(String freq, int interval, List<int> weekdays, int days) {
      final e = repo.create(Entity.calendarEvents, {
        ...weekly,
        'repeat_freq': freq,
        'repeat_interval': interval,
        'repeat_weekdays': weekdays,
      });
      return CalendarService.canMoveAll(
        expandEvent(e, DateTime.utc(2027), DateTime.utc(2027, 2)).first,
        days,
      );
    }

    expect(can('weekly', 2, [2, 7], 1), isFalse);
    expect(can('weekly', 2, [2, 7], -2), isFalse);
    expect(can('weekly', 2, [2, 4], 1), isTrue);
    expect(can('weekly', 2, [2], 9), isTrue);
    expect(can('weekly', 1, [2, 7], 1), isTrue);
    expect(can('daily', 3, [], 40), isTrue);
    expect(can('monthly', 1, [], 26), isTrue);
    expect(can('monthly', 1, [], 27), isFalse);
    expect(can('yearly', 1, [], -5), isFalse);
    expect(can('yearly', 1, [], 365), isFalse);
  });

  test('moving a note keeps its clock time', () async {
    final note = repo.create(Entity.notes, {
      'title': 'Gọi mẹ',
      'content': '',
      'reminder_at': DateTime(2027, 1, 5, 14, 30).toUtc().toIso8601String(),
    });
    await repo.save(note);
    await service.moveNote(note, DateTime(2027, 2, 1));
    expect(
      (await db.list(Entity.notes)).single.date('reminder_at').toLocal(),
      DateTime(2027, 2, 1, 14, 30),
    );
  });

  test(
    'editing one occurrence leaves the others and is one operation',
    () async {
      await service.create(weekly);
      await service.updateOne((await january())[1], {
        ...weekly,
        'title': 'Dời',
        'starts_at': '2027-01-13T14:00:00',
        'ends_at': '2027-01-13T15:00:00',
      });
      expect(await labels(), [
        '5 Họp (09:00 - 10:00)',
        '13 Dời (14:00 - 15:00)',
        '19 Họp (09:00 - 10:00)',
        '26 Họp (09:00 - 10:00)',
      ]);
      expect((await db.pending()).last.rows, hasLength(2));
    },
  );

  test('deleting one occurrence survives a later edit of all', () async {
    await service.create(weekly);
    await service.deleteOne((await january())[1]);
    final third = (await january())[1];
    expect(third.start.day, 19);
    final values = {
      ...weekly,
      'starts_at': '2027-01-19T11:00:00',
      'ends_at': '2027-01-19T12:30:00',
    };
    expect(CalendarService.resetsExclusions(third, values), isFalse);
    await service.updateAll(third, values);
    expect(await labels(), [
      '5 Họp (11:00 - 12:30)',
      '19 Họp (11:00 - 12:30)',
      '26 Họp (11:00 - 12:30)',
    ]);
  });

  test('moving all to another weekday clears skipped dates', () async {
    await service.create(weekly);
    await service.deleteOne((await january())[1]);
    final o = (await january()).first;
    final values = {
      ...weekly,
      'starts_at': '2027-01-06T09:00:00',
      'ends_at': '2027-01-06T10:00:00',
      'repeat_weekdays': [3],
    };
    expect(CalendarService.resetsExclusions(o, values), isTrue);
    await service.updateAll(o, values);
    expect((await january()).map((o) => o.start.day), [6, 13, 20, 27]);
  });

  test('invalid events never enter the outbox', () async {
    for (final bad in [
      {'title': ' '},
      {'ends_at': '2027-01-05T08:00:00'},
      {'all_day': true},
      {'repeat_weekdays': <int>[]},
      {'repeat_until': '2027-01-01'},
    ]) {
      await expectLater(
        service.create({...weekly, ...bad}),
        throwsFormatException,
      );
    }
    expect(await db.pending(), isEmpty);
  });
}
