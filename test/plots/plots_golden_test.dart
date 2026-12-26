// Golden scenes of the plots: a year of days with a cell read out, a spectrogram, differences around 0, a waveform with a range, and a
// curve with a gap and the pointer on it; light, dark, and a phone's width. Text is drawn in the test font (Ahem), so the pictures show
// layout and colour, not letterforms. Regenerate with `flutter test test/plots/plots_golden_test.dart --update-goldens`.
//
// On Windows, where the pictures were drawn: Linux and macOS round the edges of the test font's letters otherwise.
@TestOn('windows')
library;

import 'package:caney/plots.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'plots_support.dart';

void main() {
  for (final (name, brightness, width) in [
    ('light', Brightness.light, 800.0),
    ('dark', Brightness.dark, 800.0),
    ('narrow', Brightness.light, 360.0),
  ]) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = Size(width, 1010);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: sceneTheme(brightness),
          home: const Scaffold(body: PlotScene()),
        ),
      );
      await settleImages(tester);
      final days = tester.getRect(find.byType(IntensityGrid).first);
      await tester.tapAt(days.topCenter + const Offset(40, 60));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(
        tester.getRect(find.byType(SeriesPlot).last).center +
            Offset(width / 5, 0),
      );
      await tester.pump();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/plots_$name.png'),
      );
    });
  }
}
