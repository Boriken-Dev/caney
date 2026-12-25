// PlotRamp: even steps, lightness that goes one way, ends that differ in grey and under colour blindness, light and dark, and an
// app's own.
import 'dart:math' as math;

import 'package:caney/look.dart';
import 'package:caney/plots.dart';
import 'package:caney/src/plots/plot_ramp.dart' show Lab;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _apart(Color a, Color b) {
  final x = Lab.of(a), y = Lab.of(b);
  return math.sqrt(
    math.pow(x.l - y.l, 2) + math.pow(x.a - y.a, 2) + math.pow(x.b - y.b, 2),
  );
}

// Machado, Oliveira and Fernandes 2009, on linear light, at full strength.
const _blindness = {
  'protan': [
    0.152286, 1.052583, -0.204868, //
    0.114503, 0.786281, 0.099216,
    -0.003882, -0.048116, 1.051998,
  ],
  'deutan': [
    0.367322, 0.860646, -0.227968, //
    0.280085, 0.672501, 0.047413,
    -0.011820, 0.042940, 0.968881,
  ],
  'tritan': [
    1.255528, -0.076749, -0.178779, //
    -0.078411, 0.930809, 0.147602,
    0.004733, 0.691367, 0.303900,
  ],
};

Color _seen(Color color, List<double> by) {
  double linear(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  double coded(double c) {
    c = c.clamp(0.0, 1.0);
    return c <= 0.0031308 ? c * 12.92 : 1.055 * math.pow(c, 1 / 2.4) - 0.055;
  }

  final from = [linear(color.r), linear(color.g), linear(color.b)];
  double row(int i) =>
      by[i] * from[0] + by[i + 1] * from[1] + by[i + 2] * from[2];
  return Color.from(
    alpha: 1,
    red: coded(row(0)),
    green: coded(row(3)),
    blue: coded(row(6)),
  );
}

void _even(List<Color> colours) {
  final steps = [
    for (var i = 1; i < colours.length; i++) _apart(colours[i - 1], colours[i]),
  ];
  final mean = steps.reduce((a, b) => a + b) / steps.length;
  for (final step in steps) {
    expect(step, closeTo(mean, mean * 0.05));
  }
}

void main() {
  const seeds = {
    'blue': Color(0xFF3557A6),
    'purple': Color(0xFF6750A4),
    'green': Color(0xFF2E7D32),
    'red': Color(0xFFB3261E),
    'amber': Color(0xFFFFB300),
    'teal': Color(0xFF00897B),
    'grey': Color(0xFF777777),
  };
  for (final MapEntry(key: name, value: seed) in seeds.entries) {
    for (final brightness in Brightness.values) {
      final look = LookTokens.fromScheme(
        ColorScheme.fromSeed(seedColor: seed, brightness: brightness),
      );
      final dark = brightness == Brightness.dark;
      group('$name ${brightness.name}', () {
        test('sequential goes evenly from off the ground to the accent', () {
          final ramp = PlotRamp.sequential(look);
          expect(_apart(ramp.at(1), look.accent), lessThan(0.005));
          // A least value is not a missing one, which shows the ground.
          expect(_apart(ramp.at(0), look.surface), greaterThan(0.03));
          final steps = [for (var i = 0; i <= 10; i++) ramp.at(i / 10)];
          _even(steps);
          final lights = [for (final each in steps) Lab.of(each).l];
          for (var i = 1; i < lights.length; i++) {
            expect(
              lights[i],
              dark ? greaterThan(lights[i - 1]) : lessThan(lights[i - 1]),
            );
          }
          expect((lights.last - lights.first).abs(), greaterThan(0.3));
        });

        test('diverging has two even sides from a neutral', () {
          final ramp = PlotRamp.diverging(look);
          final centre = Lab.of(ramp.at(0.5));
          expect(
            math.sqrt(centre.a * centre.a + centre.b * centre.b),
            lessThan(0.03),
          );
          _even([for (var i = 0; i <= 5; i++) ramp.at(i / 10)]);
          _even([for (var i = 5; i <= 10; i++) ramp.at(i / 10)]);
          // Each side goes away from the ground, the two not as far, so that their ends differ in grey.
          final low = Lab.of(ramp.at(0)).l, high = Lab.of(ramp.at(1)).l;
          expect(
            low,
            dark ? greaterThan(centre.l + 0.2) : lessThan(centre.l - 0.2),
          );
          expect(
            high,
            dark ? greaterThan(centre.l + 0.2) : lessThan(centre.l - 0.2),
          );
          expect((high - low).abs(), greaterThan(0.08));
        });

        test('the two sides are told apart with a colour blindness', () {
          final ramp = PlotRamp.diverging(look);
          for (final MapEntry(key: kind, value: by) in _blindness.entries) {
            for (final far in [0.5, 0.25]) {
              expect(
                _apart(
                  _seen(ramp.at(0.5 - far), by),
                  _seen(ramp.at(0.5 + far), by),
                ),
                greaterThan(far == 0.5 ? 0.1 : 0.05),
                reason: '$kind at $far',
              );
            }
          }
        });
      });
    }
  }

  test('an accent as light as its ground still makes steps', () {
    final look = LookTokens.fromScheme(
      ColorScheme.fromSeed(seedColor: seeds['blue']!),
    ).copyWith(surface: Colors.white, accent: const Color(0xFFFFF59D));
    final ramp = PlotRamp.sequential(look);
    expect(Lab.of(ramp.at(0)).l - Lab.of(ramp.at(1)).l, greaterThan(0.3));
  });

  test('an app\'s own colours are met at their places', () {
    const ramp = PlotRamp([Colors.black, Color(0xFFFF0000), Colors.white]);
    expect(ramp.at(0), Colors.black);
    expect(ramp.at(0.5), const Color(0xFFFF0000));
    expect(ramp.at(1), Colors.white);
    expect(ramp.at(-3), Colors.black);
    expect(ramp.at(double.infinity), Colors.white);
    expect(ramp.at(double.nan), Colors.black);
    expect(ramp, PlotRamp([...ramp.stops]));
    expect(ramp.hashCode, PlotRamp([...ramp.stops]).hashCode);
    expect(ramp, isNot(const PlotRamp([Colors.black, Colors.white])));
  });

  test('pixels are the ramp in bytes, multiplied by their alpha', () {
    const ramp = PlotRamp([Color(0x00FFFFFF), Color(0x80FF0000)]);
    final bytes = ramp.pixels(2).buffer.asUint8List();
    expect(bytes, [0, 0, 0, 0, 128, 0, 0, 128]);
  });
}
