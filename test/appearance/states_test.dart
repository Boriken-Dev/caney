// What a person sees of a state: off, ticked, chosen. By pixels where Flutter draws it, else by the colours.
import 'dart:ui' as ui;

import 'package:caney/appearance.dart';
import 'package:caney/shell.dart';
import 'package:caney/src/sign_in/background.dart' show contrastRatio;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _off = {WidgetState.disabled};
const _offTicked = {WidgetState.disabled, WidgetState.selected};
const _chosen = {WidgetState.selected};

/// Every side of the basic looks, and each in high contrast.
final _sides = [
  for (final look in BasicLooks.all)
    for (final side in Brightness.values)
      for (final high in const [false, true])
        (
          '${look.id} ${side.name}${high ? ' high contrast' : ''}',
          look.theme(side, highContrast: high),
        ),
];

/// The pixels of [child] on the page of [theme].
Future<List<Color>> _pixels(
  WidgetTester tester,
  ThemeData theme,
  Widget child,
) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      themeAnimationDuration: Duration.zero,
      home: Center(
        child: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: theme.extension<LookTokens>()!.bg,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Material(type: MaterialType.transparency, child: child),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final data = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!;
  });
  return [
    for (var at = 0; at < data!.lengthInBytes; at += 4)
      Color.fromARGB(
        data.getUint8(at + 3),
        data.getUint8(at),
        data.getUint8(at + 1),
        data.getUint8(at + 2),
      ),
  ];
}

Color _faint(ThemeData theme) =>
    theme.extension<LookTokens>()!.muted.withValues(alpha: .5);

void main() {
  testWidgets('a ticked checkbox that is off is seen, and so is its tick', (
    tester,
  ) async {
    for (final (name, theme) in _sides) {
      final bg = theme.extension<LookTokens>()!.bg;
      final pixels = await _pixels(
        tester,
        theme,
        const Checkbox(value: true, onChanged: null),
      );
      expect(
        pixels.where((pixel) => contrastRatio(pixel, bg) >= 1.5).length,
        greaterThan(100),
        reason: name,
      );
      final checkbox = theme.checkboxTheme;
      final fill = Color.alphaBlend(
        checkbox.fillColor!.resolve(_offTicked)!,
        theme.extension<LookTokens>()!.surface,
      );
      expect(
        contrastRatio(checkbox.checkColor!.resolve(_offTicked)!, fill),
        greaterThanOrEqualTo(3),
        reason: name,
      );
    }
  });

  testWidgets('what is off does not look like what can be pressed', (
    tester,
  ) async {
    final pairs = <String, (Widget, Widget)>{
      'icon button': (
        IconButton(icon: const Icon(Icons.add), onPressed: () {}),
        const IconButton(icon: Icon(Icons.add), onPressed: null),
      ),
      'switch': (
        Switch(value: false, onChanged: (_) {}),
        const Switch(value: false, onChanged: null),
      ),
      'switch that is on': (
        Switch(value: true, onChanged: (_) {}),
        const Switch(value: true, onChanged: null),
      ),
      'checkbox': (
        Checkbox(value: false, onChanged: (_) {}),
        const Checkbox(value: false, onChanged: null),
      ),
      'ticked checkbox': (
        Checkbox(value: true, onChanged: (_) {}),
        const Checkbox(value: true, onChanged: null),
      ),
      'radio': (
        RadioGroup<int>(
          groupValue: 1,
          onChanged: (_) {},
          child: const Radio<int>(value: 0),
        ),
        RadioGroup<int>(
          groupValue: 1,
          onChanged: (_) {},
          child: const Radio<int>(value: 0, enabled: false),
        ),
      ),
    };
    for (final (name, theme) in _sides) {
      for (final MapEntry(key: what, value: (on, off)) in pairs.entries) {
        final enabled = await _pixels(tester, theme, on);
        await tester.pumpWidget(const SizedBox());
        final disabled = await _pixels(tester, theme, off);
        expect(disabled, isNot(enabled), reason: '$name: $what');
      }
    }
  });

  test('what is off is drawn as faint as a tool button that is off', () {
    for (final (name, theme) in _sides) {
      final look = theme.extension<LookTokens>()!;
      final faint = _faint(theme);
      final icon = theme.iconButtonTheme.style!.foregroundColor!;
      expect(icon.resolve({}), look.text, reason: name);
      expect(icon.resolve(_off), faint, reason: name);
      for (final style in [
        theme.filledButtonTheme.style,
        theme.elevatedButtonTheme.style,
        theme.outlinedButtonTheme.style,
        theme.textButtonTheme.style,
        theme.menuButtonTheme.style,
        theme.segmentedButtonTheme.style,
      ]) {
        expect(style!.foregroundColor!.resolve(_off), faint, reason: name);
        if (style.iconColor case final colour?) {
          expect(colour.resolve(_off), faint, reason: name);
        }
      }
      expect(theme.disabledColor, faint, reason: name);
      expect(theme.popupMenuTheme.labelTextStyle!.resolve(_off)!.color, faint);
      expect(theme.datePickerTheme.todayForegroundColor!.resolve(_off), faint);
      expect(theme.radioTheme.fillColor!.resolve(_off), faint, reason: name);
      expect(theme.radioTheme.fillColor!.resolve({}), look.text, reason: name);
      expect(theme.switchTheme.thumbColor!.resolve({}), look.text);
      final label =
          theme.inputDecorationTheme.labelStyle! as WidgetStateTextStyle;
      expect(label.resolve(_off).color, faint, reason: name);
      expect(label.resolve({}).color, look.muted, reason: name);
    }
  });

  test('the time picker shows which of its boxes is being set', () {
    for (final (name, theme) in _sides) {
      final picker = theme.timePickerTheme;
      final shell = theme.extension<ShellLook>()!;
      for (final colour in [picker.hourMinuteColor!, picker.dayPeriodColor!]) {
        expect(
          WidgetStateProperty.resolveAs<Color>(colour, _chosen),
          shell.selected,
          reason: name,
        );
        expect(
          WidgetStateProperty.resolveAs<Color>(colour, {}),
          isNot(shell.selected),
          reason: name,
        );
      }
      expect(
        WidgetStateProperty.resolveAs<Color>(
          picker.hourMinuteTextColor!,
          _chosen,
        ),
        shell.onSelected,
        reason: name,
      );
    }
  });
}
