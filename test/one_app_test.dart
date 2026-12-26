// OneApp over a place in memory: who is first, what a second start hands over, and what it is told when it cannot.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:caney/caney.dart';
import 'package:caney/src/one_app/one_app.dart'
    show packStart, placeForTesting, unpackStart;
import 'package:caney/src/one_app/place.dart';
import 'package:caney/src/windows/app_life.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The system's side: one holder at a time, and what each attempt finds.
final class _Place implements AppPlace {
  StreamController<LinkChannel>? holder;
  final found = <Attempt Function()>[];
  LinkChannel? last;
  Duration? slow;

  /// What the place does as it is given up.
  Future<void> Function()? leaving;

  @override
  Future<Attempt> attempt() async {
    if (slow case final slow?) await Future<void>.delayed(slow);
    if (found.isNotEmpty) return found.removeAt(0)();
    if (holder case final holder?) {
      final (mine, theirs) = memoryChannels();
      last = mine;
      holder.add(theirs);
      return PlaceHeld(mine);
    }
    final mine = holder = StreamController<LinkChannel>();
    return PlaceTaken(mine.stream, () async {
      await leaving?.call();
      free();
    });
  }

  void free() => holder = null;
}

/// A channel that keeps what arrives while it [holds].
final class _Late implements LinkChannel {
  _Late(this._under) {
    _under.incoming.listen(
      (bytes) => holds ? _held.add(bytes) : _incoming.add(bytes),
      onDone: _incoming.close,
    );
  }

  final LinkChannel _under;
  final _incoming = StreamController<Uint8List>();
  final _held = <Uint8List>[];
  bool holds = false;

  /// Before it is closed.
  Future<void> Function()? closing;
  int get held => _held.length;

  void release() {
    holds = false;
    if (_incoming.isClosed) return;
    _held.forEach(_incoming.add);
    _held.clear();
  }

  @override
  Stream<Uint8List> get incoming => _incoming.stream;

  @override
  Future<void> send(Uint8List bytes) => _under.send(bytes);

  @override
  Future<void> close() async {
    await closing?.call();
    await _under.close();
  }
}

void main() {
  late _Place place;
  OneAppFirst? first;
  setUp(() => placeForTesting = place = _Place());
  tearDown(() async {
    await first?.release();
    first = null;
    placeForTesting = null;
    appLife.stage.value = LifeStage.on;
  });

  // Both starts are in this process: the second is claimed where the first is counted as elsewhere.
  Future<OneAppFirst> claimFirst() async {
    final answer = await OneApp.claim(app: 'test');
    return first = answer as OneAppFirst;
  }

  Future<OneAppAnswer> second(
    List<String> args, {
    Duration patience = const Duration(seconds: 1),
    Duration slow = const Duration(seconds: 3),
  }) => OneApp.claimBeside(place, args, patience, slow: slow);

  test('the first hears a second start in full, and takes it', () async {
    final first = await claimFirst();
    final heard = <SecondStart>[];
    first.starts.listen((start) {
      heard.add(start);
      start.take();
    });
    final args = ['--open', 'a b', '', 'número ✓', "it's \"quoted\""];
    expect(await second(args), isA<OneAppHandedOver>());
    expect(heard.single.args, args);
    expect(heard.single.folder, isNotEmpty);
    expect(await second(const []), isA<OneAppHandedOver>());
    expect(heard.last.args, isEmpty);
  });

  test('a start before the app listens waits for it', () async {
    final first = await claimFirst();
    final answer = second(['x']);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    first.starts.listen((start) => start.take());
    expect(await answer, isA<OneAppHandedOver>());
  });

  test('a first that takes long is waited for past the patience', () async {
    final first = await claimFirst();
    final answer = second(['x']);
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    first.starts.listen((start) => start.take());
    expect(await answer, isA<OneAppHandedOver>());
  });

  test(
    'one that takes nothing is busy, and does not hear of it later',
    () async {
      final first = await claimFirst();
      const short = Duration(milliseconds: 700);
      final answer = await second(['x'], patience: short, slow: short);
      expect((answer as OneAppNotAnswering).why, OneAppTrouble.busy);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      first.starts.listen((start) => fail('heard: ${start.args}'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    },
  );

  test('a start that was withdrawn is not taken, and says so', () async {
    final first = await claimFirst();
    final heard = <SecondStart>[];
    first.starts.listen(heard.add);
    const short = Duration(milliseconds: 700);
    final answer = await second(['x'], patience: short, slow: short);
    expect((answer as OneAppNotAnswering).why, OneAppTrouble.busy);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(await heard.single.take(), isFalse);
    final next = second(['y']);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(await heard.last.take(), isTrue);
    expect(await heard.last.take(), isFalse);
    expect(await next, isA<OneAppHandedOver>());
  });

  test('one that said it takes a start is never said to hang', () async {
    // The first says it takes the start, and is halted before the go arrives.
    final (mine, theirs) = memoryChannels();
    final late = _Late(theirs);
    place.found.add(() => PlaceHeld(mine));
    const short = Duration(milliseconds: 500);
    final answer = second(['x'], patience: short, slow: short);
    final link = await InstanceLink.connect(
      late,
      me: const InstanceInfo(id: 'first', name: ''),
      side: LinkSide.second,
    );
    final offer = await link.offers.first;
    late.holds = true;
    unawaited(offer.take(() async {}));
    expect(await answer, isA<OneAppHandedOver>());
    await link.close();
  });

  test('a start that is being taken is done once, however soon the first '
      'goes', () async {
    for (var i = 0; i < 5; i++) {
      final first = await claimFirst();
      Future<bool>? holds;
      final gone = Completer<void>();
      first.starts.listen((start) {
        holds = start.take();
        gone.complete(first.release());
      });
      expect(await second(['quit']), isA<OneAppHandedOver>());
      await gone.future;
      expect(await holds, isTrue);
    }
  });

  test('one whose link is lost before it heard so is not done again', () async {
    final first = await claimFirst();
    final (mine, theirs) = memoryChannels();
    final late = _Late(mine);
    place.found.add(() {
      place.holder!.add(theirs);
      return PlaceHeld(late);
    });
    final heard = <SecondStart>[];
    first.starts.listen((start) async {
      heard.add(start);
      if (!await start.take()) return;
      late.holds = true;
      await late.close();
    });
    expect(await second(['x']), isA<OneAppHandedOver>());
    expect(heard, hasLength(1));
    expect(late.held, greaterThan(0));
  });

  test('so it is as the app ends', () async {
    final first = await claimFirst();
    first.starts.listen((start) {
      start.take();
      appLife.stage.value = LifeStage.ending;
      appLife.leave();
    });
    expect(await second(['quit']), isA<OneAppHandedOver>());
    await appLife.leave();
    expect(place.holder, isNull);
  });

  test(
    'what was not answered asks for the place as the first gives it up',
    () async {
      final first = await claimFirst();
      SecondStart? heard;
      first.starts.listen((start) => heard = start);
      final next = second(['x'], patience: const Duration(milliseconds: 300));
      await Future<void>.delayed(const Duration(milliseconds: 900));
      await first.release();
      expect(await heard!.take(), isFalse);
      expect(await next, isA<OneAppFirst>());
    },
  );

  test('one that hears nothing at all is said to hang', () async {
    // The channel is there, and nobody reads it.
    place.found.addAll([
      for (var i = 0; i < 3; i++) () => PlaceHeld(memoryChannels().$1),
    ]);
    final answer = await second(['x']);
    expect((answer as OneAppNotAnswering).why, OneAppTrouble.hung);
  });

  test('one that only starts may be silent for longer', () async {
    const short = Duration(milliseconds: 200), long = Duration(seconds: 2);
    // The first answers nothing for a second.
    Future<OneAppAnswer> ask(DateTime began) async {
      final (mine, theirs) = memoryChannels();
      final late = _Late(theirs)..holds = true;
      place.found.add(() => PlaceHeld(mine, since: began));
      final answer = second(['x'], patience: short, slow: long);
      await Future<void>.delayed(const Duration(seconds: 1));
      late.release();
      final link = await InstanceLink.connect(
        late,
        me: const InstanceInfo(id: 'first', name: ''),
        side: LinkSide.second,
      ).then<InstanceLink?>((link) => link, onError: (Object _) => null);
      link?.offers.listen((offer) => offer.take(() async {}));
      final said = await answer;
      await link?.close();
      return said;
    }

    expect(await ask(DateTime.now()), isA<OneAppHandedOver>());
    final old = await ask(DateTime.now().subtract(long));
    expect((old as OneAppNotAnswering).why, OneAppTrouble.hung);
  });

  test('a start that stood still itself asks again', () async {
    final first = await claimFirst();
    first.starts.listen((start) => start.take());
    place
      ..slow = const Duration(milliseconds: 300)
      ..found.addAll([PlaceBusy.new, PlaceBusy.new]);
    final answer = await second([
      'x',
    ], patience: const Duration(milliseconds: 200));
    expect(answer, isA<OneAppHandedOver>());
  });

  test('so does one that stood still while it waited to be heard', () async {
    final (mine, theirs) = memoryChannels();
    place.found.add(() => PlaceHeld(mine));
    Timer(const Duration(milliseconds: 60), () {
      final still = Stopwatch()..start();
      while (still.elapsedMilliseconds < 900) {}
    });
    InstanceLink? link;
    // Past the patience, by the clock.
    Timer(const Duration(milliseconds: 800), () async {
      link = await InstanceLink.connect(
        theirs,
        me: const InstanceInfo(id: 'first', name: ''),
        side: LinkSide.second,
      );
      link!.offers.listen((offer) => offer.take(() async {}));
    });
    final answer = await second([
      'x',
    ], patience: const Duration(milliseconds: 600));
    expect(answer, isA<OneAppHandedOver>());
    await link?.close();
  });

  test('one that is said to hang gets nothing after that', () async {
    final (mine, theirs) = memoryChannels();
    final late = _Late(mine)..holds = true;
    late.closing = () async {
      // It answers just now.
      late.release();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    };
    place.found.add(() => PlaceHeld(late));
    var heard = 0;
    final over =
        InstanceLink.connect(
          theirs,
          me: const InstanceInfo(id: 'first', name: ''),
          side: LinkSide.second,
        ).then((link) {
          link.offers.listen((offer) {
            heard++;
            unawaited(offer.take(() async {}));
          });
          return link.ended;
        });
    final answer = await second([
      'x',
    ], patience: const Duration(milliseconds: 200));
    expect((answer as OneAppNotAnswering).why, OneAppTrouble.hung);
    await over;
    expect(heard, 0);
  });

  test('one that ends while it starts leaves the place', () async {
    final (mine, theirs) = memoryChannels();
    place.found.add(() => PlaceHeld(mine, since: DateTime.now()));
    final answer = second(['x'], patience: const Duration(milliseconds: 200));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await theirs.close();
    expect(await answer, isA<OneAppFirst>());
  });

  test('one that comes as the place is given up is let go', () async {
    final there = await claimFirst();
    final (mine, theirs) = memoryChannels();
    place.leaving = () async {
      place.holder!.add(theirs);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    };
    final ended = mine.incoming.drain<void>();
    await there.release();
    // It asks again at once, and is the first.
    await ended.timeout(const Duration(seconds: 1));
  });

  test('the app refuses with its own words', () async {
    final first = await claimFirst();
    first.starts.listen((start) => start.refuse('Locked.'));
    final answer = await second(['x']) as OneAppNotAnswering;
    expect((answer.why, answer.words), (OneAppTrouble.refused, 'Locked.'));
  });

  test('other rights, and none that is there for a moment', () async {
    place.found.addAll([for (var i = 0; i < 6; i++) PlaceDenied.new]);
    final denied = await second(['x']) as OneAppNotAnswering;
    expect(denied.why, OneAppTrouble.otherRights);
    final first = await claimFirst();
    first.starts.listen((start) => start.take());
    place.found.addAll([PlaceDenied.new, PlaceBusy.new, PlaceDenied.new]);
    expect(await second(['x']), isA<OneAppHandedOver>());
  });

  test(
    'a first that goes before it took the start leaves it the place',
    () async {
      await claimFirst();
      final next = second(['x']);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      // The process ends with no word.
      place.free();
      await place.last!.close();
      expect(await next, isA<OneAppFirst>());
    },
  );

  test('a first that quits slowly is waited for, past the patience', () async {
    final first = await claimFirst();
    final heard = <SecondStart>[];
    first.starts.listen((start) {
      heard.add(start);
      start.take();
    });
    // Its questions are over, and its last work runs.
    appLife.stage.value = LifeStage.ending;
    var over = false;
    final next = second(
      ['x'],
      patience: const Duration(milliseconds: 600),
    ).whenComplete(() => over = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(over, isFalse);
    expect(heard, isEmpty);
    place.free();
    expect(await next, isA<OneAppFirst>());
  });

  test('the place is free as the app is done, before its process is', () async {
    await claimFirst();
    appLife.stage.value = LifeStage.ending;
    final next = second(['x']);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await appLife.leave();
    expect(await next, isA<OneAppFirst>());
  });

  test(
    'one that began to quit as it was asked does not take it either',
    () async {
      final first = await claimFirst();
      first.starts.listen((start) {
        appLife.stage.value = LifeStage.ending;
        start.take();
        place.free();
      });
      expect(await second(['x']), isA<OneAppFirst>());
    },
  );

  test('nothing to hold is unguarded, with the reason', () async {
    place.found.add(() => const PlaceMissing('no folder'));
    final answer = await second(const []) as OneAppUnguarded;
    expect(answer.why, 'no folder');
  });

  test('too much is said so, and the first hears nothing', () async {
    final first = await claimFirst();
    first.starts.listen((_) => fail('heard'));
    for (final args in [
      List.filled(257, 'x'),
      ['x' * 70000],
      ['a\x00b'],
    ]) {
      final answer = await second(args) as OneAppNotAnswering;
      expect(answer.why, OneAppTrouble.tooLong);
    }
  });

  test(
    'a claim while the place is held is an error, and after its release is not',
    () async {
      final first = await claimFirst();
      await expectLater(OneApp.claim(app: 'test'), throwsStateError);
      await first.release();
      expect(await claimFirst(), isA<OneAppFirst>());
    },
  );

  test('bytes that no start made are not read', () {
    expect(unpackStart(utf8.encode('one part')), isNull);
    expect(unpackStart(utf8.encode('a\x00b')..[0] = 0xFF), isNull);
    expect(
      unpackStart(utf8.encode(List.filled(259, 'a').join('\x00'))),
      isNull,
    );
    final whole = unpackStart(packStart('/f', 't', ['', 'b'])!)!;
    expect((whole.folder, whole.token), ('/f', 't'));
    expect(whole.args, ['', 'b']);
    expect(unpackStart(packStart('/f', null, const [])!)!.args, isEmpty);
  });

  test('what a start was asked is in no text of its own', () {
    final start = SecondStart(
      args: ['secret'],
      folder: '/secret',
      token: 'secret',
      take: () async => true,
      refuse: (_) {},
    );
    expect('$start', isNot(contains('secret')));
  });

  test(
    'the token of a start that is taken goes to the window that is raised',
    () async {
      SecondStart start({required bool holds}) => SecondStart(
        args: const [],
        folder: '',
        token: 'abc',
        take: () async => holds,
        refuse: (_) {},
      );
      expect(await start(holds: false).take(), isFalse);
      expect(appLife.takeToken(), isNull);
      expect(await start(holds: true).take(), isTrue);
      expect(appLife.takeToken(), 'abc');
      expect(appLife.takeToken(), isNull);
    },
  );

  test('the stand-in for an app\'s tests', () async {
    placeForTesting = null;
    expect(await OneApp.claim(app: 'test'), isA<OneAppUnguarded>());
    final system = TestOneApp();
    final mine = await OneApp.claim(app: 'test') as OneAppFirst;
    mine.starts.listen(
      (start) => start.args.isEmpty ? start.refuse('no') : start.take(),
    );
    expect(await system.start(['x']), isA<OneAppHandedOver>());
    expect((await system.start([]) as OneAppNotAnswering).words, 'no');
    system.dispose();
    final other = TestOneApp(answer: const OneAppHandedOver());
    expect(await OneApp.claim(app: 'test'), isA<OneAppHandedOver>());
    other.dispose();
  });
}
