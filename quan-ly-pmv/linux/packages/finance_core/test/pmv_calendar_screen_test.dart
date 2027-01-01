import 'dart:io';
import 'dart:ui' as ui;
import 'package:finance_core/app/providers.dart';
import 'package:finance_core/app/theme.dart';
import 'package:finance_core/core/database/finance_repository.dart';
import 'package:finance_core/core/database/local_database.dart';
import 'package:finance_core/core/database/record.dart';
import 'package:finance_core/core/sync/sync_engine.dart';
import 'package:finance_core/features/calendar/calendar_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'repository_test.dart' show FakeRemote;
import 'widget_test.dart' show TestWorkspace;

Map<String, dynamic> timed(String title, String day, int from, int to) => {
  'title': title,
  'starts_at': '${day}T${'$from'.padLeft(2, '0')}:00:00',
  'ends_at': '${day}T${'$to'.padLeft(2, '0')}:00:00',
};

class CalendarHarness {
  final WidgetTester tester;
  late final LocalDatabase db;
  late final FinanceRepository repo;
  CalendarHarness(this.tester);

  Future<void> open(
    DateTime date, {
    List<Map<String, dynamic>> events = const [],
    List<Map<String, dynamic>> notes = const [],
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    db = LocalDatabase.memory();
    repo = FinanceRepository(db, 'user');
    for (final e in events) {
      await repo.save(repo.create(Entity.calendarEvents, e));
    }
    for (final n in notes) {
      await repo.save(repo.create(Entity.notes, n));
    }
    final workspace = UserWorkspace(db, repo, SyncEngine(db, FakeRemote()));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithValue(preferences),
          workspaceProvider.overrideWith(() => TestWorkspace(workspace)),
        ],
        child: RepaintBoundary(
          key: const ValueKey('shot'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('vi'),
            supportedLocales: const [Locale('vi'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: financeTheme(brightness),
            home: CalendarScreen(initialDate: date),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<List<Record>> all(Entity entity) => db.list(entity);

  /// Writes a PNG only when PMV_SHOTS points to a folder.
  Future<void> shot(String name) async {
    final folder = Platform.environment['PMV_SHOTS'];
    if (folder == null) return;
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('shot')),
      );
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }
}

Future<void> loadShotFonts() async {
  if (Platform.environment['PMV_SHOTS'] == null) return;
  final root =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  for (final (family, file) in [
    ('Roboto', 'Roboto-Regular.ttf'),
    ('MaterialIcons', 'MaterialIcons-Regular.otf'),
  ]) {
    final bytes = File('$root/$file').readAsBytesSync();
    await (FontLoader(
      family,
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('vi');
    await loadShotFonts();
  });

  testWidgets('month shows events only; day shows two sorted columns', (
    tester,
  ) async {
    final h = CalendarHarness(tester);
    await h.open(
      DateTime(2027, 1, 5),
      events: [
        timed('Ăn tối', '2027-01-05', 19, 21),
        timed('Họp nhóm', '2027-01-05', 9, 10),
        {
          'title': 'Sinh nhật mẹ',
          'all_day': true,
          'starts_at': '2027-01-05T00:00:00',
          'ends_at': '2027-01-06T00:00:00',
          'color': 'yellow',
        },
      ],
      notes: [
        for (final (title, pinned) in [
          ('Mang hợp đồng', false),
          ('Mua bánh', true),
        ])
          {
            'title': title,
            'is_pinned': pinned,
            'reminder_at': DateTime(2027, 1, 5).toUtc().toIso8601String(),
          },
        {'title': 'Không có ngày'},
      ],
    );
    await h.shot('app-month');
    // The detail column lists each note once; the month grid never does.
    expect(find.text('Mua bánh'), findsOneWidget);
    expect(find.text('Không có ngày'), findsNothing);
    double y(String text) => tester.getTopLeft(find.text(text).last).dy;
    expect(y('Sinh nhật mẹ'), lessThan(y('Họp nhóm (09:00 - 10:00)')));
    expect(
      y('Họp nhóm (09:00 - 10:00)'),
      lessThan(y('Ăn tối (19:00 - 21:00)')),
    );
    expect(y('Mua bánh'), lessThan(y('Mang hợp đồng')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('six-week month keeps its final day and follows deep links', (
    tester,
  ) async {
    final h = CalendarHarness(tester);
    await h.open(
      DateTime(2026, 11, 2),
      events: [timed('Cuối tháng', '2026-11-30', 9, 10)],
    );
    expect(find.text('30').hitTestable(), findsOneWidget);
    await tester.tap(find.text('30'));
    await tester.pumpAndSettle();
    expect(find.text('Cuối tháng (09:00 - 10:00)'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'switching type keeps the title; note title falls back to content',
    (tester) async {
      final h = CalendarHarness(tester);
      await h.open(DateTime(2027, 1, 5));
      await tester.tap(find.byTooltip('Thêm sự kiện'));
      await tester.pumpAndSettle();
      await h.shot('app-event-form');
      await tester.enterText(find.byType(TextField).first, 'Đã gõ');
      await tester.tap(find.text('Ghi chú').last);
      await tester.pumpAndSettle();
      expect(find.text('Đã gõ'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '');
      await tester.enterText(find.byType(TextField).last, 'Dòng đầu\nDòng hai');
      await h.shot('app-note-form');
      await tester.tap(find.text('Lưu'));
      await tester.pumpAndSettle();
      final note = (await h.all(Entity.notes)).single;
      expect(note.text('title'), 'Dòng đầu');
      expect(note.date('reminder_at'), DateTime(2027, 1, 5));
      expect(find.text('Dòng đầu'), findsOneWidget);
    },
  );

  testWidgets('create uses 09:00 for another day; empty title is refused', (
    tester,
  ) async {
    final h = CalendarHarness(tester);
    await h.open(DateTime(2024, 1, 5));
    await tester.longPress(find.text('10'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập tiêu đề sự kiện.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Khám răng');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    final event = (await h.all(Entity.calendarEvents)).single;
    expect(event.text('starts_at'), '2024-01-10T09:00:00');
    expect(event.text('ends_at'), '2024-01-10T10:00:00');
  });

  testWidgets('times are typed in 24-hour form', (tester) async {
    final h = CalendarHarness(tester);
    await h.open(DateTime(2024, 1, 5));
    await tester.longPress(find.text('10'));
    await tester.pumpAndSettle();
    final start = find.byType(TextField).at(1),
        end = find.byType(TextField).at(2);
    String shown(Finder f) => tester.widget<TextField>(f).controller!.text;
    await tester.enterText(find.byType(TextField).first, 'Xem phim');
    await tester.enterText(start, '1930');
    await tester.pumpAndSettle();
    expect(shown(end), '20:30');
    // Half-typed is not reported until the field is left or saved.
    await tester.enterText(end, '2');
    await tester.pumpAndSettle();
    expect(find.textContaining('Kết thúc phải sau'), findsNothing);
    await tester.enterText(end, '25:00');
    await tester.pumpAndSettle();
    await h.shot('app-time-typing');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Giờ phải từ 00:00 đến 23:59'), findsWidgets);
    expect(await h.all(Entity.calendarEvents), isEmpty);
    await tester.enterText(end, '22h15');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    final event = (await h.all(Entity.calendarEvents)).single;
    expect(event.text('starts_at'), '2024-01-10T19:30:00');
    expect(event.text('ends_at'), '2024-01-10T22:15:00');
  });

  Future<TestGesture> pickUp(WidgetTester tester, Finder item) async {
    final g = await tester.startGesture(tester.getCenter(item));
    await tester.pump(const Duration(milliseconds: 400));
    return g;
  }

  Future<void> dragTo(WidgetTester tester, Finder item, String day) async {
    final g = await pickUp(tester, item);
    await g.moveTo(tester.getCenter(find.text(day)));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
  }

  testWidgets(
    'dragging moves an event from the grid and a note from its list',
    (tester) async {
      final h = CalendarHarness(tester);
      await h.open(
        DateTime(2027, 1, 5),
        events: [timed('Họp', '2027-01-05', 9, 10)],
        notes: [
          {
            'title': 'Mua bánh',
            'content': '',
            'reminder_at': DateTime(2027, 1, 5, 8).toUtc().toIso8601String(),
          },
        ],
      );
      final g = await pickUp(tester, find.text('Mua bánh'));
      await g.moveTo(tester.getCenter(find.text('20')));
      await tester.pump();
      await h.shot('app-drag');
      await g.up();
      await tester.pumpAndSettle();
      expect(
        (await h.all(Entity.notes)).single.date('reminder_at').toLocal(),
        DateTime(2027, 1, 20, 8),
      );
      // The target day is selected, so the note is still in sight.
      expect(find.text('Mua bánh'), findsOneWidget);
      await dragTo(tester, find.text('Họp (09:00 - 10:00)').first, '13');
      final e = (await h.all(Entity.calendarEvents)).single;
      expect(e.text('starts_at'), '2027-01-13T09:00:00');
      expect(e.text('ends_at'), '2027-01-13T10:00:00');
      // Dropping on its own day changes nothing and opens no form.
      await dragTo(tester, find.text('Họp (09:00 - 10:00)').first, '13');
      expect(find.text('Lưu'), findsNothing);
      expect(
        (await h.all(Entity.calendarEvents)).single.text('updated_at'),
        e.text('updated_at'),
      );
    },
  );

  testWidgets('a pinned note is red in the month and can be dragged there', (
    tester,
  ) async {
    final h = CalendarHarness(tester);
    await h.open(
      DateTime(2027, 1, 20),
      events: [timed('Họp', '2027-01-05', 9, 10)],
      notes: [
        for (final (title, pinned) in [('Nộp thuế', true), ('Mua bánh', false)])
          {
            'title': title,
            'content': '',
            'is_pinned': pinned,
            'reminder_at': DateTime(2027, 1, 5).toUtc().toIso8601String(),
          },
      ],
    );
    final chip = find.textContaining('Nộp thuế');
    expect(chip, findsOneWidget);
    expect(find.textContaining('Mua bánh'), findsNothing);
    final box = tester.widget<Container>(
      find.ancestor(of: chip, matching: find.byType(Container)).first,
    );
    expect((box.decoration! as BoxDecoration).color, const Color(0xFFC62828));
    // The pinned note comes before the event.
    expect(
      tester.getCenter(chip).dy,
      lessThan(tester.getCenter(find.textContaining('Họp')).dy),
    );
    await tester.tap(find.text('5'));
    await tester.pumpAndSettle();
    await h.shot('app-pinned');
    await dragTo(tester, chip.first, '13');
    final note = (await h.all(
      Entity.notes,
    )).firstWhere((n) => n.flag('is_pinned'));
    expect(note.date('reminder_at').toLocal(), DateTime(2027, 1, 13));
  });

  testWidgets('dragging a repeated event asks which ones to move', (
    tester,
  ) async {
    final h = CalendarHarness(tester);
    await h.open(
      DateTime(2027, 1, 12),
      events: [
        {
          ...timed('Lớp', '2027-01-05', 9, 10),
          'repeat_freq': 'weekly',
          'repeat_weekdays': [2],
        },
      ],
    );
    final item = find.text('Lớp (09:00 - 10:00)');
    await dragTo(tester, item.last, '14');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(await h.all(Entity.calendarEvents), hasLength(1));
    await dragTo(tester, item.last, '14');
    await tester.tap(find.text('Chỉ lần này'));
    await tester.pumpAndSettle();
    expect(await h.all(Entity.calendarEvents), hasLength(2));
    await tester.tap(find.text('19'));
    await tester.pumpAndSettle();
    await dragTo(tester, item.last, '20');
    await tester.tap(find.text('Tất cả các lần'));
    await tester.pumpAndSettle();
    final series = (await h.all(
      Entity.calendarEvents,
    )).firstWhere((e) => e.text('repeat_freq') == 'weekly');
    expect(series.text('starts_at'), '2027-01-06T09:00:00');
    expect(series.data['excluded_dates'], ['2027-01-13']);
  });

  testWidgets('holding over an arrow turns the month before dropping', (
    tester,
  ) async {
    final h = CalendarHarness(tester);
    await h.open(
      DateTime(2027, 1, 5),
      events: [timed('Họp', '2027-01-05', 9, 10)],
    );
    final g = await pickUp(tester, find.text('Họp (09:00 - 10:00)').first);
    await g.moveTo(tester.getCenter(find.byTooltip('Tháng sau')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump(const Duration(milliseconds: 100));
    await g.moveTo(tester.getCenter(find.text('10')));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(
      (await h.all(Entity.calendarEvents)).single.text('starts_at'),
      '2027-02-10T09:00:00',
    );
  });

  testWidgets('editing and deleting one weekly occurrence', (tester) async {
    final h = CalendarHarness(tester);
    await h.open(
      DateTime(2027, 1, 12),
      events: [
        {
          ...timed('Lớp', '2027-01-05', 9, 10),
          'repeat_freq': 'weekly',
          'repeat_weekdays': [2],
        },
      ],
    );
    await tester.tap(find.text('Lớp (09:00 - 10:00)').last);
    await tester.pumpAndSettle();
    await h.shot('app-event-repeat');
    await tester.enterText(find.byType(TextField).first, 'Lớp bù');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chỉ lần này'));
    await tester.pumpAndSettle();
    expect(await h.all(Entity.calendarEvents), hasLength(2));
    expect(find.text('Lớp bù (09:00 - 10:00)'), findsWidgets);
    await tester.tap(find.text('19'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lớp (09:00 - 10:00)').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Xóa sự kiện'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa sự kiện'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chỉ lần này'));
    await tester.pumpAndSettle();
    final series = (await h.all(
      Entity.calendarEvents,
    )).firstWhere((e) => e.text('title') == 'Lớp');
    expect(series.data['excluded_dates'], ['2027-01-12', '2027-01-19']);
  });

  testWidgets('closing with unsaved text asks first', (tester) async {
    final h = CalendarHarness(tester);
    await h.open(DateTime(2027, 1, 5));
    await tester.tap(find.byTooltip('Thêm ghi chú'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Dở dang');
    await tester.tapAt(const Offset(195, 10));
    await tester.pumpAndSettle();
    expect(find.text('Bỏ nội dung đang nhập?'), findsOneWidget);
    await tester.tap(find.text('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.text('Dở dang'), findsOneWidget);
  });
}
