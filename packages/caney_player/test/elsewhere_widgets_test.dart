@TestOn('vm')
library;

import 'dart:async';

import 'package:caney/caney.dart';
import 'package:caney/testing.dart';
import 'package:caney_player/caney_player.dart';
import 'package:caney_player/elsewhere_widgets.dart';
import 'package:caney_player/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const living = PlayDevice(
  id: 'living',
  name: 'Living room',
  model: 'Box 4',
  shape: PlayDeviceShape.television,
);
const kitchen = PlayDevice(
  id: 'kitchen',
  name: 'Kitchen',
  shape: PlayDeviceShape.speaker,
);
const den = PlayDevice(
  id: 'den',
  name: 'Den',
  shape: PlayDeviceShape.television,
  inUse: true,
);

const can = {PlayerAction.play, PlayerAction.pause};

PlayerWay way(String item) => PlayerWay(
  name: item,
  address: Uri.parse('https://example.org/$item'),
  packaging: Packaging.file,
);

class Rig {
  Rig({this.feedsBoth = true}) {
    addTearDown(dispose);
  }

  final bool feedsBoth;
  final here = StandInPlayer();
  final search = ValueNotifier(const DeviceSearch());
  final devices = <ScriptedElsewhere>[];
  final loads = <String>[];
  final stops = <String>[];
  final shown = <bool>[];
  final results = <MoveResult>[];
  final opened = <String>[];
  String? stopSays;
  Completer<void>? connecting;

  late final elsewhere = PlayElsewhere<String>(
    search: search,
    here: here,
    open: (item, {start, required paused}) =>
        here.open([way(item)], start: start, paused: paused),
    connect: (device) async {
      final tv = ScriptedElsewhere();
      devices.add(tv);
      await connecting?.future;
      return DeviceLink(
        player: tv.player,
        load: (item, place) {
          loads.add('${device.id} $item ${place?.position}');
          return const ElsewhereLoad.taken();
        },
        stop: (item) {
          stops.add('${device.id} $item');
          return stopSays;
        },
      );
    },
    listShown: shown.add,
    feedsBoth: feedsBoth,
    onMoved: (result, device) => results.add(result),
  );

  ScriptedElsewhere get tv => devices.last;

  void playingHere({Duration at = const Duration(seconds: 5)}) {
    here
      ..show(const PlayerState(phase: PlayerPhase.playing, can: can))
      ..at(at);
  }

  void say(
    PlayerPhase phase, {
    String item = 'film',
    String? inHandsOf,
    ScriptedElsewhere? on,
  }) => (on ?? tv).show(
    ElsewhereState(
      phase: phase,
      item: item,
      position: const Duration(seconds: 5),
      length: const Duration(minutes: 90),
      can: can,
      inHandsOf: inHandsOf,
    ),
  );

  void dispose() {
    elsewhere.dispose();
    search.dispose();
  }
}

Widget app(
  Widget child, {
  String language = 'en',
  Steering steering = Steering.pointer,
}) => MaterialApp(
  builder: (context, child) => AppWordsScope(
    words: AppWords(language),
    child: ShellReachScope(
      reach: ShellReach(steering: steering),
      child: child!,
    ),
  ),
  home: Scaffold(body: child),
);

/// The button, the place of the picture and the bar, as a player's page and its frame have them.
Widget page(Rig rig, {String item = 'film', List<String>? opened}) => Column(
  children: [
    ElsewhereButton(
      elsewhere: rig.elsewhere,
      item: item,
      title: 'The long film',
    ),
    Expanded(
      child: ElsewherePlace(
        elsewhere: rig.elsewhere,
        item: item,
        picture: const Text('poster'),
        builder: (context, away) => away ?? const Text('the picture here'),
      ),
    ),
    ElsewhereBar(elsewhere: rig.elsewhere, onOpen: (item) => opened?.add(item)),
  ],
);

/// A spinner turns for ever, so nothing here settles.
Future<void> turn(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Takes the film to the living room and has it play there.
Future<void> move(WidgetTester tester, Rig rig) async {
  unawaited(rig.elsewhere.playOn(living, 'film', title: 'The long film'));
  await tester.pump();
  rig.say(PlayerPhase.paused);
  await tester.pump();
  rig.say(PlayerPhase.playing);
  await tester.pump();
  rig.here.show(const PlayerState());
  await turn(tester);
}

final button = find.byType(ElsewhereButton<String>);

void main() {
  testWidgets('the button goes only where no device can be found at all', (
    tester,
  ) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig)));
    final there = find.byTooltip('Play on a device');
    expect(there, findsOneWidget);
    for (final devices in [
      [living],
      [living, kitchen],
      <PlayDevice>[],
    ]) {
      rig.search.value = DeviceSearch(devices: devices);
      await tester.pump();
      expect(there, findsOneWidget);
    }
    rig.search.value = const DeviceSearch.cannot(NoDevices.off());
    await tester.pump();
    expect(there, findsNothing);
  });

  testWidgets('it stays, marked, while a device is used', (tester) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig)));
    rig.playingHere();
    await move(tester, rig);
    rig.search.value = const DeviceSearch.cannot(NoDevices.noNetwork());
    await tester.pump();
    final there = find.descendant(
      of: button,
      matching: find.byTooltip('Playing on Living room'),
    );
    expect(there, findsOneWidget);
    expect(
      tester.getSemantics(there),
      isSemantics(isSelected: true, hasSelectedState: true),
    );
  });

  testWidgets('choosing a device moves the item: loads, stops here, plays', (
    tester,
  ) async {
    final rig = Rig();
    rig.search.value = const DeviceSearch(devices: [living]);
    await tester.pumpWidget(app(page(rig)));
    rig.playingHere();
    await tester.tap(button);
    await turn(tester);
    expect(rig.shown, [true]);
    await tester.tap(find.text('Living room'));
    await turn(tester);
    expect(rig.shown, [true, false]);
    expect(rig.loads, ['living film 0:00:05.000000']);
    // Until it has moved, what is here stays as it is, and the button and the bar say where it is going.
    expect(find.text('the picture here'), findsOneWidget);
    expect(
      find.descendant(
        of: button,
        matching: find.byTooltip('Starting on Living room…'),
      ),
      findsOneWidget,
    );
    expect(find.text('Starting on Living room…'), findsOneWidget);
    rig.say(PlayerPhase.paused);
    await tester.pump();
    // Loaded and told to play: the player here plays on until the device does.
    expect(rig.elsewhere.stage, MoveStage.starting);
    expect(rig.tv.asked.single, isA<ElsewherePlay>());
    expect(rig.here.asked, isNot(contains('close')));
    expect(find.text('the picture here'), findsOneWidget);
    rig.say(PlayerPhase.playing);
    await tester.pump();
    expect(rig.here.asked, contains('close'));
    rig.here.show(const PlayerState());
    await turn(tester);
    expect(rig.results.single.outcome, MoveOutcome.moved);
    expect(rig.elsewhere.moving, isFalse);
    expect(find.text('poster'), findsOneWidget);
    expect(find.text('the picture here'), findsNothing);
    expect(find.text('Playing on Living room'), findsWidgets);
    expect(find.text('The long film'), findsOneWidget);
  });

  testWidgets('a press on the button while it moves offers to cancel', (
    tester,
  ) async {
    final rig = Rig();
    rig.connecting = Completer();
    await tester.pumpWidget(app(page(rig)));
    rig.playingHere();
    unawaited(rig.elsewhere.playOn(living, 'film'));
    await tester.pump();
    await tester.tap(button);
    await turn(tester);
    expect(rig.elsewhere.moving, isTrue);
    final list = find.byType(ShellDialog);
    expect(
      find.descendant(
        of: list,
        matching: find.text('Starting on Living room…'),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: list,
        matching: find.widgetWithText(FilledButton, 'Cancel'),
      ),
    );
    rig.connecting!.complete();
    await turn(tester);
    expect(rig.elsewhere.current, isNull);
    expect(rig.loads, isEmpty);
    expect(rig.results.single.outcome, MoveOutcome.cancelled);
    expect(find.text('the picture here'), findsOneWidget);
  });

  testWidgets('a long start says it may take a while, and the bar cancels it', (
    tester,
  ) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig)));
    // Nothing is open here: the picture's place says where the item is going, and is not left blank.
    unawaited(rig.elsewhere.playOn(living, 'film', title: 'The long film'));
    await tester.pump(const Duration(seconds: 1));
    const slow = 'Living room may take a while to wake.';
    expect(find.textContaining(slow), findsNothing);
    expect(find.text('the picture here'), findsNothing);
    expect(find.text('poster'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    expect(find.textContaining(slow), findsWidgets);
    expect(rig.elsewhere.moving, isTrue);
    await tester.tap(find.byTooltip('Cancel the move'));
    await turn(tester);
    expect(rig.elsewhere.moving, isFalse);
    expect(rig.elsewhere.current, isNull);
  });

  testWidgets('Cancel is offered until the device plays, and here plays on', (
    tester,
  ) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig)));
    rig.playingHere();
    unawaited(rig.elsewhere.playOn(living, 'film'));
    await tester.pump();
    rig.say(PlayerPhase.paused);
    await tester.pump();
    expect(rig.elsewhere.stage, MoveStage.starting);
    expect(rig.elsewhere.canCancel, isTrue);
    await tester.tap(find.byTooltip('Cancel the move'));
    await turn(tester);
    expect(rig.results.single.outcome, MoveOutcome.cancelled);
    expect(rig.results.single.sourceGoesOn, isTrue);
    expect(rig.here.asked, isNot(contains('close')));
    expect(rig.elsewhere.current, isNull);
  });

  testWidgets('Cancel is not offered once the move cannot take it', (
    tester,
  ) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig)));
    rig.playingHere();
    await move(tester, rig);
    unawaited(rig.elsewhere.playHere());
    await tester.pump();
    // The device is stopped and here was told to play: there is no going back without a gap.
    expect(rig.stops, ['living film']);
    expect(rig.elsewhere.stage, MoveStage.starting);
    expect(rig.elsewhere.canCancel, isFalse);
    expect(rig.elsewhere.cancel(), isFalse);
    final cancel = find.ancestor(
      of: find.byTooltip('Cancel the move'),
      matching: find.byType(ToolButton),
    );
    expect(tester.widget<ToolButton>(cancel).onPressed, isNull);
    rig.here.show(const PlayerState(phase: PlayerPhase.playing, can: can));
    await turn(tester);
    expect(rig.elsewhere.moving, isFalse);
  });

  testWidgets('where here stops first, its place says where the item goes', (
    tester,
  ) async {
    final rig = Rig(feedsBoth: false);
    await tester.pumpWidget(app(page(rig)));
    rig.playingHere();
    unawaited(rig.elsewhere.playOn(living, 'film'));
    await tester.pump();
    expect(rig.here.asked, contains('close'));
    rig.here.show(const PlayerState());
    await tester.pump();
    expect(find.text('the picture here'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ElsewherePlace<String>),
        matching: find.text('Starting on Living room…'),
      ),
      findsOneWidget,
    );
    // Given up: what was stopped for the move is opened again.
    expect(rig.elsewhere.cancel(), isTrue);
    await tester.pump();
    rig.here.show(const PlayerState(phase: PlayerPhase.playing, can: can));
    await turn(tester);
    expect(rig.elsewhere.moving, isFalse);
    expect(rig.here.asked, contains(startsWith('open film')));
    expect(find.text('the picture here'), findsOneWidget);
  });

  testWidgets('a row that comes moves no row, and one that goes stays', (
    tester,
  ) async {
    final rig = Rig();
    rig.search.value = const DeviceSearch(looking: true);
    await tester.pumpWidget(app(page(rig)));
    await tester.tap(button);
    await turn(tester);
    expect(find.text('Looking for devices…'), findsOneWidget);
    rig.search.value = const DeviceSearch(looking: true, devices: [living]);
    await turn(tester);
    final at = tester.getTopLeft(find.text('Living room'));
    expect(find.text('Box 4 · Television'), findsOneWidget);
    rig.search.value = const DeviceSearch(devices: [den, kitchen, living]);
    await turn(tester);
    expect(tester.getTopLeft(find.text('Living room')), at);
    expect(find.text('In use'), findsOneWidget);
    final kitchenAt = tester.getTopLeft(find.text('Kitchen'));
    rig.search.value = const DeviceSearch(devices: [kitchen]);
    await turn(tester);
    expect(tester.getTopLeft(find.text('Kitchen')), kitchenAt);
    expect(find.text('Gone'), findsNWidgets(2));
    await tester.tap(find.text('Living room'));
    await turn(tester);
    expect(rig.devices, isEmpty);
    rig.search.value = const DeviceSearch.cannot(NoDevices.notAllowed());
    await turn(tester);
    expect(find.text('Looking for devices is not allowed'), findsOneWidget);
  });

  testWidgets('nothing found is said, and the host words for why', (
    tester,
  ) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig)));
    await tester.tap(button);
    await turn(tester);
    expect(find.text('No devices found'), findsOneWidget);
    rig.search.value = const DeviceSearch.cannot(
      NoDevices.because('The server has no network of this kind.'),
    );
    await turn(tester);
    expect(
      find.text('The server has no network of this kind.'),
      findsOneWidget,
    );
  });

  testWidgets('a device somebody uses asks before it is replaced', (
    tester,
  ) async {
    final rig = Rig();
    rig.search.value = const DeviceSearch(devices: [den]);
    await tester.pumpWidget(app(page(rig)));
    await tester.tap(button);
    await turn(tester);
    await tester.tap(find.text('Den'));
    await turn(tester);
    const asked = 'Somebody is watching on Den. Play this instead?';
    expect(find.text(asked), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await turn(tester);
    expect(find.text(asked), findsNothing);
    expect(rig.devices, isEmpty);
    await tester.tap(find.text('Den'));
    await turn(tester);
    // The button takes no press in its first half second.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Play this instead'));
    await turn(tester);
    expect(find.text('Play on'), findsNothing);
    expect(rig.devices, hasLength(1));
    rig.elsewhere.cancel();
    await turn(tester);
  });

  testWidgets('the one in use is first, with Play here and Stop there', (
    tester,
  ) async {
    final rig = Rig();
    rig.search.value = const DeviceSearch(devices: [kitchen, living]);
    await tester.pumpWidget(app(page(rig)));
    rig.playingHere();
    await move(tester, rig);
    await tester.tap(button);
    await turn(tester);
    expect(
      tester.getTopLeft(find.text('Living room')).dy,
      lessThan(tester.getTopLeft(find.text('Kitchen')).dy),
    );
    expect(find.text('Living room'), findsOneWidget);
    final list = find.byType(ShellDialog);
    final playHere = find.descendant(
      of: list,
      matching: find.text('Play here'),
    );
    expect(playHere, findsOneWidget);
    await tester.tap(
      find.descendant(of: list, matching: find.text('Stop there')),
    );
    await turn(tester);
    expect(rig.stops, ['living film']);
    expect(rig.elsewhere.current, isNull);
    expect(find.text('the picture here'), findsOneWidget);
  });

  testWidgets('Play here moves it back and lets the device go', (tester) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig)));
    rig.playingHere();
    await move(tester, rig);
    rig.here.asked.clear();
    await tester.tap(find.widgetWithText(FilledButton, 'Play here'));
    await tester.pump();
    expect(rig.here.asked.first, startsWith('open film start 0:00:05'));
    // The picture here is not shown before there is one.
    expect(find.text('poster'), findsOneWidget);
    rig.here.show(const PlayerState(phase: PlayerPhase.paused, can: can));
    await turn(tester);
    expect(rig.stops, ['living film']);
    rig.here.show(const PlayerState(phase: PlayerPhase.playing, can: can));
    await turn(tester);
    expect(rig.elsewhere.current, isNull);
    expect(find.text('the picture here'), findsOneWidget);
    expect(rig.results.last.outcome, MoveOutcome.moved);
  });

  testWidgets('what the device does is said in the picture place', (
    tester,
  ) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig)));
    rig.playingHere();
    await move(tester, rig);
    Finder place(String words) => find.descendant(
      of: find.byType(ElsewherePlace<String>),
      matching: find.text(words),
    );
    rig.say(PlayerPhase.waiting);
    await turn(tester);
    expect(place('Living room is loading…'), findsOneWidget);
    rig.say(PlayerPhase.paused);
    await turn(tester);
    expect(place('Paused on Living room'), findsOneWidget);
    rig.say(PlayerPhase.ended);
    await turn(tester);
    expect(place('It has ended on Living room'), findsOneWidget);
    rig.tv.show(const ElsewhereState.away('timed out'));
    await turn(tester);
    expect(
      place('Living room is not answering. Trying again…'),
      findsOneWidget,
    );
    rig.tv.show(const ElsewhereState.gone('It was switched off.'));
    await turn(tester);
    expect(place('It is over on Living room'), findsOneWidget);
    expect(place('It was switched off.'), findsOneWidget);
    expect(place('Stop there'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, 'Close'));
    await turn(tester);
    expect(rig.elsewhere.current, isNull);
    expect(rig.stops, isEmpty);
  });

  testWidgets("in somebody else's hands nothing of theirs is stopped", (
    tester,
  ) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig)));
    rig.playingHere();
    await move(tester, rig);
    rig.say(PlayerPhase.playing, inHandsOf: 'Sam');
    await turn(tester);
    expect(find.text('Sam has Living room now'), findsWidgets);
    expect(find.byTooltip('Stop on Living room'), findsNothing);
    expect(find.byTooltip('Pause'), findsNothing);
    rig.say(PlayerPhase.playing, item: 'theirs');
    await turn(tester);
    expect(find.text('Somebody else has Living room now'), findsWidgets);
    rig.here.asked.clear();
    await tester.tap(find.widgetWithText(FilledButton, 'Play here'));
    await turn(tester);
    // Where it has come to since the device last said, a little past five seconds.
    expect(rig.here.asked, [startsWith('open film start 0:00:05')]);
    expect(rig.stops, isEmpty);
    expect(rig.elsewhere.current, isNull);
  });

  testWidgets('the bar: play, pause, stop, and back to the player', (
    tester,
  ) async {
    final rig = Rig(), opened = <String>[];
    await tester.pumpWidget(app(page(rig, opened: opened)));
    expect(tester.getSize(find.byType(ElsewhereBar<String>)).height, 0);
    rig.playingHere();
    await move(tester, rig);
    await tester.tap(find.text('The long film'));
    expect(opened, ['film']);
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(rig.tv.asked.last, isA<ElsewherePause>());
    rig.say(PlayerPhase.paused);
    await turn(tester);
    expect(find.byTooltip('Play'), findsOneWidget);
    rig.stopSays = 'busy';
    await tester.tap(find.byTooltip('Stop on Living room'));
    await turn(tester);
    expect(rig.results.last.reasons, {MoveReason.stillThere});
    expect(rig.elsewhere.current, isNotNull);
    rig.stopSays = null;
    await tester.tap(find.byTooltip('Stop on Living room'));
    await turn(tester);
    expect(rig.elsewhere.current, isNull);
    expect(tester.getSize(find.byType(ElsewhereBar<String>)).height, 0);
  });

  testWidgets('a page of another item keeps its own picture', (tester) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig, item: 'other')));
    rig.playingHere();
    await move(tester, rig);
    expect(find.text('the picture here'), findsOneWidget);
    expect(find.text('The long film'), findsOneWidget);
    await tester.tap(button);
    await turn(tester);
    await tester.tap(find.text('Play this there'));
    await turn(tester);
    expect(rig.devices, hasLength(2));
    rig.say(PlayerPhase.paused, item: 'other');
    await tester.pump();
    rig.say(PlayerPhase.playing, item: 'other');
    await turn(tester);
    expect(rig.elsewhere.current?.item, 'other');
    // The same device now has the other item: nothing is stopped by name.
    expect(rig.stops, isEmpty);
  });

  testWidgets('the words are Spanish in a Spanish app', (tester) async {
    final rig = Rig();
    await tester.pumpWidget(app(page(rig), language: 'es'));
    await tester.tap(find.byTooltip('Reproducir en un dispositivo'));
    await turn(tester);
    expect(find.text('Reproducir en'), findsOneWidget);
    expect(find.text('No se encontraron dispositivos'), findsOneWidget);
  });

  testWidgets('a remote walks the list, and a row that comes takes no focus', (
    tester,
  ) async {
    final rig = Rig();
    rig.search.value = const DeviceSearch(looking: true, devices: [living]);
    await tester.pumpWidget(app(page(rig), steering: Steering.arrows));
    rig.playingHere();
    await move(tester, rig);
    unawaited(
      showPlayDevices(tester.element(button), rig.elsewhere, item: 'film'),
    );
    await turn(tester);
    rig.search.value = const DeviceSearch(devices: [living, kitchen, den]);
    await turn(tester);
    final walk = await walkWithArrows((key) async {
      await tester.sendKeyEvent(key);
      await turn(tester);
    });
    expect(walk.missed, isEmpty);
    expect(walk.traps, isEmpty);
    expect(walk.lost, isEmpty);
    for (final words in ['Play here', 'Stop there', 'Kitchen', 'Den']) {
      expect(walk.reached.join('\n'), contains(words));
    }
    final had = FocusManager.instance.primaryFocus;
    rig.search.value = const DeviceSearch(
      devices: [
        living,
        kitchen,
        den,
        PlayDevice(id: 'attic', name: 'Attic'),
      ],
    );
    await turn(tester);
    expect(FocusManager.instance.primaryFocus, same(had));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await turn(tester);
    expect(find.text('Play on'), findsNothing);
  });

  group('what a move came to, in words', () {
    final words = AppWords('en');
    String? said(
      MoveOutcome outcome, {
      Set<MoveReason> reasons = const {},
      String? detail,
      bool goesOn = true,
    }) => moveMessage(
      words,
      MoveResult(
        outcome,
        reasons: reasons,
        detail: detail,
        sourceGoesOn: goesOn,
      ),
      device: 'The TV',
    )?.text;

    test('nothing where there is nothing to say', () {
      expect(said(MoveOutcome.moved, goesOn: false), isNull);
      expect(said(MoveOutcome.cancelled), isNull);
    });

    test('every reason', () {
      expect(
        said(MoveOutcome.moved, reasons: {MoveReason.stillThere}),
        'The TV may still be playing.',
      );
      expect(
        said(MoveOutcome.moved, reasons: {MoveReason.atNewest}),
        'It plays at the newest: the place it was at could not be had.',
      );
      expect(
        said(
          MoveOutcome.failed,
          reasons: {MoveReason.noAnswer, MoveReason.stillThere},
          goesOn: false,
        ),
        'No answer in time, so it did not move. The TV may still be playing. '
        'Playback may have stopped.',
      );
      expect(
        said(
          MoveOutcome.failed,
          reasons: {MoveReason.refused},
          detail: 'it cannot play this',
        ),
        'It did not move: it cannot play this',
      );
      expect(
        said(
          MoveOutcome.failed,
          reasons: {MoveReason.anotherItem},
          goesOn: false,
        ),
        'The TV has something else on. It was left alone.',
      );
      expect(
        said(MoveOutcome.failed, reasons: {MoveReason.error}),
        'Something went wrong, so it did not move.',
      );
      expect(said(MoveOutcome.busy), 'It is already moving.');
    });

    test('a silent start comes with the way to hear it', () {
      var heard = 0;
      final message = moveMessage(
        words,
        const MoveResult(MoveOutcome.moved, reasons: {MoveReason.silenced}),
        device: 'The TV',
        hear: () => heard++,
      )!;
      expect(message.text, 'It plays without sound.');
      expect(message.action!.label, 'Turn the sound on');
      final notices = ShellNotices();
      addTearDown(notices.dispose);
      message.showIn(notices);
      expect(notices.durationOf(notices.current!), isNull);
      notices.current!.action!.onPressed();
      expect(heard, 1);
    });
  });
}
