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
