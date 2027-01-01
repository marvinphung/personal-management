import 'package:finance_core/app/providers.dart';
import 'package:finance_core/app/theme.dart';
import 'package:finance_core/core/database/finance_repository.dart';
import 'package:finance_core/core/database/local_database.dart';
import 'package:finance_core/core/database/record.dart';
import 'package:finance_core/core/sync/sync_engine.dart';
import 'package:finance_core/features/dashboard/dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'repository_test.dart' show FakeRemote;
import 'widget_test.dart' show TestCurrency, TestWorkspace;

void main() {
  test('a sync that brings nothing new does not announce a change', () async {
    final db = LocalDatabase.memory();
    addTearDown(db.close);
    final repo = FinanceRepository(db, 'user');
    final account = repo.create(Entity.accounts, {'name': 'MB Bank'});
    var events = 0;
    db.changes.stream.listen((_) => events++);
    Future<int> merge(List<Record> rows) async {
      events = 0;
      await db.mergeRemote(rows);
      await pumpEventQueue();
      return events;
    }

    expect(await merge([account]), 1);
    expect(await merge([account]), 0);
    expect(await merge([]), 0);
    final renamed = Record(Entity.accounts, {...account.data, 'name': 'VCB'});
    final other = repo.create(Entity.accounts, {'name': 'Cash'});
    expect(await merge([renamed, other]), 1);
    expect((await db.get(Entity.accounts, account.id))!.text('name'), 'VCB');
  });

  testWidgets('home stays on screen and keeps its scroll while data reloads', (
    tester,
  ) async {
    final db = LocalDatabase.memory();
    final repo = FinanceRepository(db, 'user');
    final workspace = UserWorkspace(
      db,
      repo,
      SyncEngine(db, FakeRemote()..offline = true),
    );
    final account = repo.create(Entity.accounts, {'name': 'Cash'});
    await repo.save(account);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWith(() => TestWorkspace(workspace)),
          currencyProvider.overrideWith(() => TestCurrency()),
        ],
        child: MaterialApp(
          theme: financeTheme(Brightness.dark),
          locale: const Locale('vi'),
          supportedLocales: const [Locale('vi')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Scaffold(body: DashboardScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    ScrollPosition position() =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final offset = position().pixels;
    expect(offset, greaterThan(0));

    await repo.save(
      repo.create(Entity.transactions, {
        'type': 'expense',
        'amount': 45000,
        'account_id': account.id,
        'description': 'Cà phê',
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
      }),
    );
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(position().pixels, offset);
    }
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Cà phê'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpWidget(const SizedBox());
    await workspace.close();
  });
}
