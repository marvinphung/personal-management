import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:finance_core/app/theme.dart';
import 'pmv_calendar_screen_test.dart' show CalendarHarness, timed;

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

void main() {
  setUpAll(() => initializeDateFormatting('vi'));
  for (final brightness in Brightness.values) {
    testWidgets(
      'dense calendar day and bright event chips remain readable in ${brightness.name}',
      (tester) async {
        await CalendarHarness(tester).open(
          DateTime(2024, 1, 2),
          brightness: brightness,
          events: [
            for (var i = 0; i < 6; i++)
              {
                ...timed('Dense $i', '2024-01-02', 9 + i, 10 + i),
                'color': 'yellow',
              },
          ],
        );
        final theme = financeTheme(brightness);
        Color backgroundOf(Finder text, Color base) {
          final container = find
              .ancestor(
                of: text,
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Container &&
                      w.decoration is BoxDecoration &&
                      (w.decoration as BoxDecoration).color != null,
                ),
              )
              .evaluate()
              .map((e) => e.widget as Container)
              .first;
          return Color.alphaBlend(
            (container.decoration as BoxDecoration).color!,
            base,
          );
        }

        final day = find.text('2');
        final dayBg = backgroundOf(day, theme.scaffoldBackgroundColor);
        expect(
          contrast(tester.widget<Text>(day).style!.color!, dayBg),
          greaterThanOrEqualTo(4.5),
        );
        final chip = find.text('Dense 0 (09:00 - 10:00)').first;
        expect(
          contrast(
            tester.widget<Text>(chip).style!.color!,
            backgroundOf(chip, dayBg),
          ),
          greaterThanOrEqualTo(4.5),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
