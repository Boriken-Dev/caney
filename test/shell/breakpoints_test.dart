// ShellBreakpoints: what a width answers, the steps two equal numbers skip, and the assertion on numbers that decrease.
import 'package:caney/shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('with the defaults, 600, 900 and 1200', () {
    const points = ShellBreakpoints();

    test('the numbers are the defaults', () {
      expect(points.phone, 600);
      expect(points.compact, 900);
      expect(points.wide, 1200);
    });

    test('each step begins at its number', () {
      expect(points.formFor(0), ShellForm.phone);
      expect(points.formFor(599.9), ShellForm.phone);
      expect(points.formFor(600), ShellForm.drawer);
      expect(points.formFor(899.9), ShellForm.drawer);
      expect(points.formFor(900), ShellForm.iconRail);
      expect(points.formFor(1199.9), ShellForm.iconRail);
      expect(points.formFor(1200), ShellForm.labelledRail);
      expect(points.formFor(4000), ShellForm.labelledRail);
    });
  });

  group(
    'two neighbouring numbers may be equal, and that step is never answered',
    () {
      test('600, 600 and 840 never gives a drawer', () {
        const points = ShellBreakpoints(phone: 600, compact: 600, wide: 840);
        final seen = {
          for (var width = 0.0; width <= 2000; width += 0.5)
            points.formFor(width),
        };
        expect(seen, {
          ShellForm.phone,
          ShellForm.iconRail,
          ShellForm.labelledRail,
        });
        expect(points.formFor(599.5), ShellForm.phone);
        expect(points.formFor(600), ShellForm.iconRail);
        expect(points.formFor(840), ShellForm.labelledRail);
      });

      test('compact equal to wide never gives the icon rail', () {
        const points = ShellBreakpoints(phone: 600, compact: 900, wide: 900);
        final seen = {
          for (var width = 0.0; width <= 2000; width += 0.5)
            points.formFor(width),
        };
        expect(seen, {
          ShellForm.phone,
          ShellForm.drawer,
          ShellForm.labelledRail,
        });
      });

      test('a phone of 0 never gives a phone bar', () {
        const points = ShellBreakpoints(phone: 0, compact: 730, wide: 1200);
        expect(points.formFor(0), ShellForm.drawer);
        expect(points.formFor(729), ShellForm.drawer);
        expect(points.formFor(730), ShellForm.iconRail);
      });

      test('all three equal gives a phone bar or the labelled rail', () {
        const points = ShellBreakpoints(phone: 700, compact: 700, wide: 700);
        expect(points.formFor(699), ShellForm.phone);
        expect(points.formFor(700), ShellForm.labelledRail);
      });
    },
  );

  group('numbers that decrease', () {
    test('are an assertion', () {
      expect(
        () => ShellBreakpoints(phone: 900, compact: 600, wide: 1200),
        throwsAssertionError,
      );
      expect(
        () => ShellBreakpoints(phone: 600, compact: 1200, wide: 900),
        throwsAssertionError,
      );
      expect(
        () => ShellBreakpoints(phone: -1, compact: 900, wide: 1200),
        throwsAssertionError,
      );
    });
  });

  test('compares by value', () {
    expect(const ShellBreakpoints(), const ShellBreakpoints());
    expect(
      const ShellBreakpoints().hashCode,
      const ShellBreakpoints().hashCode,
    );
    expect(
      const ShellBreakpoints(),
      isNot(const ShellBreakpoints(compact: 800)),
    );
  });

  testWidgets('of answers for the width of the window it is drawn in', (
    tester,
  ) async {
    late ShellForm form;
    Future<void> at(double width) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              form = const ShellBreakpoints().of(context);
              return const SizedBox();
            },
          ),
        ),
      );
    }

    await at(500);
    expect(form, ShellForm.phone);
    await at(700);
    expect(form, ShellForm.drawer);
    await at(1000);
    expect(form, ShellForm.iconRail);
    await at(1400);
    expect(form, ShellForm.labelledRail);
  });
}
