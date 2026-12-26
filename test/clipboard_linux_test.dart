// The clipboard of every kind on Linux, over a stand-in for GTK: these run on every platform.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:caney/src/files/clipboard_system.dart';
import 'package:caney/src/files/clipboard_types.dart';
import 'package:caney/src/files/linux_clipboard.dart';
import 'package:caney/src/files/linux_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

final class _Gtk implements LinuxSelection {
  void Function()? changed;
  List<String>? targets = const [];
  final data = <String, Uint8List>{};
  final reads = <String>[];
  void Function()? _held;
  bool holdTargets = false;

  /// Runs as [target] is read, before its answer: another program copies.
  void Function(String target)? onRead;

  @override
  bool ownsClipboard = false;
  @override
  bool mayUseClipboard = true;
  @override
  bool tellsWithKeyboard = false;
  bool takes = true;
  LinuxOwner? owner;
  List<String>? owned;

  /// What a held request was answered with: `lost` for one let go of.
  final answers = <int, Object?>{};
  final _asked = <int, String>{};
  int _next = 1;

  /// A program pastes [target]: its request, answered at once or held.
  int paste(String target) {
    final request = _next++;
    if (owner!.holds(target, request)) {
      _asked[request] = target;
    } else {
      answers[request] = owner!.dataOf(target);
    }
    return request;
  }

  void answerTargets() {
    _held!();
    _held = null;
  }

  @override
  void watchClipboard(void Function() changed) => this.changed = changed;
  @override
  void readClipboardTargets(void Function(List<String>? targets) answer) {
    reads.add('TARGETS');
    holdTargets ? _held = () => answer(targets) : answer(targets);
  }

  @override
  void readClipboard(String target, void Function(Uint8List? data) answer) {
    reads.add(target);
    onRead?.call(target);
    answer(data[target]);
  }

  @override
  bool own(List<String> targets, LinuxOwner owner) {
    if (!takes) return false;
    this.owner?.lost();
    this.owner = owner;
    owned = targets;
    return true;
  }

  @override
  void resume(int request) {
    // GTK asks again, and holds no request twice.
    final target = _asked.remove(request)!;
    if (owner!.holds(target, request)) throw StateError('held twice');
    answers[request] = owner!.dataOf(target);
  }

  @override
  void forget(int request) {
    _asked.remove(request);
    answers[request] = 'lost';
  }

  @override
  Uint8List? Function(Uint8List picture) get pngOf => _png;
}

Uint8List? _png(Uint8List picture) => _bytes('png of ${utf8.decode(picture)}');

// A widget whose state hears of the clipboard: it cannot be sent to another isolate, nor what holds it.
class _Listens extends StatefulWidget {
  const _Listens(this.watch);

  final ClipboardWatch watch;

  @override
  State<_Listens> createState() => _ListensState();
}

class _ListensState extends State<_Listens> {
  final _port = ReceivePort();

  @override
  void initState() {
    super.initState();
    widget.watch.addListener(_heard);
  }

  void _heard() => setState(() {});

  @override
  void dispose() {
    widget.watch.removeListener(_heard);
    _port.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

Future<void> _soon([int milliseconds = 20]) =>
    Future.delayed(Duration(milliseconds: milliseconds));

const _all = (
  kinds: {ClipKind.text, ClipKind.html, ClipKind.picture, ClipKind.files},
  maxBytes: 1000,
  alsoPrivate: false,
);

void main() {
  late _Gtk gtk;
  late LinuxWholeClipboard clipboard;
  setUp(() => clipboard = LinuxWholeClipboard(gtk = _Gtk()));

  group('a change', () {
    test('is told by its targets, and nothing is read', () {
      final news = <ClipboardNews?>[];
      expect(gtk.changed, isNull, reason: 'nobody asked yet');
      clipboard.onChange = news.add;
      gtk
        ..targets = ['UTF8_STRING', 'text/html', 'image/bmp', 'text/uri-list']
        ..changed!();
      expect(news.single!.kinds, ClipKind.values.toSet());
      expect(news.single!.isPrivate, isFalse);
      expect(gtk.reads, ['TARGETS']);
      gtk
        ..targets = ['text/plain', 'x-kde-passwordManagerHint']
        ..changed!();
      expect(
        [news.last!.kinds, news.last!.isPrivate],
        [
          {ClipKind.text},
          true,
        ],
      );
      clipboard.onChange = null;
      gtk
        ..reads.clear()
        ..changed!();
      expect([news.length, gtk.reads], [2, isEmpty]);
    });

    test('is the app\'s own by who has it once the targets are there', () {
      final news = <ClipboardNews?>[];
      clipboard.onChange = news.add;
      gtk
        ..targets = ['text/plain']
        ..holdTargets = true
        ..ownsClipboard = true
        ..changed!();
      // The compositor says that the app's own are gone after it told of the others'.
      gtk
        ..ownsClipboard = false
        ..answerTargets();
      expect(news.single, isNotNull);
      gtk
        ..ownsClipboard = true
        ..changed!()
        ..answerTargets();
      expect(news.last, isNull);
    });
  });

  group('an offer', () {
    test('is there in every form, and gives each', () async {
      const offer = ClipboardOffer(
        text: ClipValue('año'),
        html: ClipValue('<b>ñ</b>'),
        files: ClipValue(['/a b/ñ.txt', '/c']),
      );
      expect(await clipboard.write(offer), isTrue);
      expect(gtk.owned, [
        'x-special/gnome-copied-files',
        'text/uri-list',
        'text/html',
        'UTF8_STRING',
        'text/plain',
      ]);
      String of(String target) =>
          utf8.decode(gtk.answers[gtk.paste(target)]! as Uint8List);
      expect(of('UTF8_STRING'), 'año');
      expect(of('text/html'), endsWith('charset=utf-8"><b>ñ</b>'));
      expect(of('text/uri-list'), 'file:///a%20b/%C3%B1.txt\r\nfile:///c\r\n');
      expect(
        of('x-special/gnome-copied-files'),
        'copy\nfile:///a%20b/%C3%B1.txt\nfile:///c',
      );
      expect(gtk.answers[gtk.paste('image/png')], isNull);
      expect(clipboard.held, same(offer));
    });

    test('a secret taken back is given to nobody, whoever is in use', () async {
      const offer = ClipboardOffer(text: ClipValue('s'), isPrivate: true);
      await clipboard.write(offer);
      gtk.mayUseClipboard = false;
      expect(await clipboard.takeBack(offer), isFalse, reason: 'not replaced');
      expect(gtk.answers[gtk.paste('UTF8_STRING')], isNull);
      expect(clipboard.held, isNull);
      expect(gtk.owned, contains(linuxPrivateTarget));
      gtk.mayUseClipboard = true;
      expect(await clipboard.takeBack(offer), isTrue);
      expect(gtk.owned, [linuxClearedTarget]);
      expect(gtk.answers[gtk.paste(linuxClearedTarget)], isNull);
    });

    test('nothing copied after a secret is taken back with it', () async {
      const offer = ClipboardOffer(text: ClipValue('s'), isPrivate: true);
      const later = ClipboardOffer(text: ClipValue('b'));
      await clipboard.write(offer);
      await clipboard.write(later);
      expect(await clipboard.takeBack(offer), isTrue);
      expect(clipboard.held, same(later));
      await clipboard.write(offer);
      gtk.owner!.lost();
      gtk.owned = null;
      expect(await clipboard.takeBack(offer), isTrue);
      expect(gtk.owned, isNull, reason: 'another program has it');
    });

    group('that was fetched while another window had the keyboard', () {
      setUp(() {
        gtk
          ..tellsWithKeyboard = true
          ..targets = ['UTF8_STRING', 'text/html']
          ..data['UTF8_STRING'] = _bytes('a')
          ..data['text/html'] = _bytes('<b>');
      });
      Future<ClipboardWriteAnswer> write(Future<String?> Function() fetch) =>
          WholeClipboard(clipboard).write(
            ClipboardOffer(text: ClipValue.later(fetch), isPrivate: true),
            fetchNow: true,
            fetchFirst: true,
          );

      test('is written though the clipboard is told again', () async {
        final wrote = await write(() async {
          await _soon();
          gtk.changed!();
          return 's';
        });
        expect(wrote, isA<ClipboardWritten>());
      });

      test('is written though it is told again as it is looked at', () async {
        var reads = 0;
        gtk.onRead = (_) {
          if (reads++ == 1) gtk.changed!();
        };
        final wrote = await write(() async {
          await _soon();
          reads = 0;
          gtk.changed!();
          return 's';
        });
        expect(wrote, isA<ClipboardWritten>());
      });

      test('and not when that never ends', () async {
        gtk.onRead = (_) => gtk.changed!();
        expect(await write(() async => 's'), isA<ClipboardWriteRefused>());
      });

      test('gives way to a copy it is told of a moment later', () async {
        final wrote = await write(() async {
          gtk.data['UTF8_STRING'] = _bytes('b');
          Timer(const Duration(milliseconds: 15), () => gtk.changed!());
          return 's';
        });
        expect(wrote, isA<ClipboardWriteRefused>());
        expect(gtk.owned, isNull);
      });

      test('waits for the keyboard to come back, for a while', () async {
        final wrote = write(() async {
          gtk.mayUseClipboard = false;
          return 's';
        });
        await _soon(200);
        expect(gtk.owned, isNull);
        gtk
          ..mayUseClipboard = true
          ..changed!();
        expect(await wrote, isA<ClipboardWritten>());
        gtk.owner!.lost();
        final never = await write(() async {
          gtk.mayUseClipboard = false;
          return 's';
        });
        expect(never, isA<ClipboardWriteRefused>());
      });

      for (final (what, copy) in <(String, void Function(_Gtk))>[
        ('another text', (gtk) => gtk.data['UTF8_STRING'] = _bytes('b')),
        ('of its kinds only one', (gtk) => gtk.targets = ['UTF8_STRING']),
        ('nothing that is read', (gtk) => gtk.data.clear()),
        ('something unknown', (gtk) => gtk.targets = ['application/x']),
        (
          'something private with the same text',
          (gtk) => gtk.targets = [...gtk.targets!, linuxPrivateTarget],
        ),
      ]) {
        test('gives way to what was copied there: $what', () async {
          final wrote = await write(() async {
            await _soon();
            copy(gtk);
            gtk.changed!();
            return 's';
          });
          expect(wrote, isA<ClipboardWriteRefused>());
          expect(gtk.owned, isNull);
        });
      }

      test('on X11 a change is always another\'s', () async {
        gtk.tellsWithKeyboard = false;
        final wrote = await write(() async {
          gtk.changed!();
          return 's';
        });
        expect(wrote, isA<ClipboardWriteRefused>());
        expect(gtk.reads, isEmpty);
      });

      test('an empty clipboard that is still empty is written', () async {
        gtk.targets = null;
        final wrote = await write(() async {
          gtk.changed!();
          return 's';
        });
        expect(wrote, isA<ClipboardWritten>());
      });
    });

    test('HTML that names a charset is given as it is', () async {
      const html = '<meta charset="utf-8"><p>a</p>';
      await clipboard.write(const ClipboardOffer(html: ClipValue(html)));
      expect(gtk.answers[gtk.paste('text/html')], _bytes(html));
    });

    test('is refused with no window in use, and nothing changes', () async {
      const first = ClipboardOffer(text: ClipValue('a'));
      await clipboard.write(first);
      gtk.mayUseClipboard = false;
      expect(
        await clipboard.write(const ClipboardOffer(text: ClipValue('b'))),
        isFalse,
      );
      gtk
        ..mayUseClipboard = true
        ..takes = false;
      expect(
        await clipboard.write(const ClipboardOffer(text: ClipValue('b'))),
        isFalse,
      );
      expect(clipboard.held, same(first));
      gtk.owner!.lost();
      expect(clipboard.held, isNull);
    });

    test('private contents, and those for later, have the mark', () async {
      await clipboard.write(const ClipboardOffer(text: ClipValue('a')));
      expect(gtk.owned, isNot(contains(linuxPrivateTarget)));
      await clipboard.write(
        const ClipboardOffer(text: ClipValue('a'), isPrivate: true),
      );
      expect(gtk.owned, contains(linuxPrivateTarget));
      expect(gtk.answers[gtk.paste(linuxPrivateTarget)], _bytes('secret'));
      await clipboard.write(
        ClipboardOffer(text: ClipValue.later(() async => 'a')),
      );
      expect(gtk.owned, contains(linuxPrivateTarget));
    });
  });

  group('contents for later', () {
    test('are fetched as they are pasted, and the paste waits', () async {
      final come = Completer<Uint8List?>();
      var fetched = 0;
      await clipboard.write(
        ClipboardOffer(
          text: const ClipValue('t'),
          picture: ClipValue.later(() {
            fetched++;
            return come.future;
          }),
        ),
      );
      await _soon();
      expect(fetched, 0);
      final text = gtk.paste('UTF8_STRING');
      expect(gtk.answers[text], _bytes('t'));
      final picture = gtk.paste('image/png');
      await _soon();
      expect([fetched, gtk.answers.containsKey(picture)], [1, false]);
      come.complete(_bytes('png'));
      await _soon();
      expect(gtk.answers[picture], _bytes('png'));
      expect(gtk.answers[gtk.paste('image/png')], _bytes('png'));
      expect(fetched, 1);
    });

    test('several targets at once wait for every kind', () async {
      final come = Completer<String?>();
      await clipboard.write(
        ClipboardOffer(
          text: const ClipValue('t'),
          html: ClipValue.later(() => come.future),
          picture: ClipValue.later(() async => _bytes('png')),
        ),
      );
      final several = gtk.paste('MULTIPLE');
      await _soon();
      expect(gtk.answers.containsKey(several), isFalse);
      come.complete('<b>');
      await _soon();
      expect(gtk.answers.containsKey(several), isTrue);
      // GTK then takes each target itself.
      expect(gtk.owner!.dataOf('image/png'), _bytes('png'));
      expect(gtk.owner!.dataOf('text/html'), isNotNull);
    });

    test('nothing fetched answers the paste with nothing', () async {
      await clipboard.write(
        ClipboardOffer(text: ClipValue.later(() async => null)),
      );
      final paste = gtk.paste('text/plain');
      await _soon();
      expect(gtk.answers.containsKey(paste), isTrue);
      expect(gtk.answers[paste], isNull);
    });

    test('that do not come in time are asked for again by the next', () async {
      final come = Completer<String?>();
      gtk.own(
        const [],
        LinuxOffer(
          gtk,
          ClipboardOffer(text: ClipValue.later(() => come.future)),
          onLost: (_) {},
          patience: const Duration(milliseconds: 50),
        ),
      );
      final first = gtk.paste('text/plain');
      await _soon(150);
      expect(gtk.answers.containsKey(first), isTrue);
      expect(gtk.answers[first], isNull);
      come.complete('late');
      final second = gtk.paste('text/plain');
      await _soon();
      expect(gtk.answers[second], _bytes('late'));
    });

    test(
      'a request held for contents that are gone is never answered',
      () async {
        final come = Completer<String?>();
        await clipboard.write(
          ClipboardOffer(text: ClipValue.later(() => come.future)),
        );
        final paste = gtk.paste('text/plain');
        await _soon();
        await clipboard.write(const ClipboardOffer(text: ClipValue('other')));
        expect(gtk.answers[paste], 'lost');
        come.complete('late');
        await _soon();
        expect(gtk.answers[paste], 'lost');
        expect(clipboard.held!.text!.value, 'other');
      },
    );
  });

  group('a read', () {
    test('of every kind', () async {
      gtk
        ..targets = [
          'text/plain;charset=utf-8',
          'text/html',
          'image/bmp',
          'text/uri-list',
        ]
        ..data.addAll({
          'text/plain;charset=utf-8': _bytes('año'),
          'text/html': _bytes('<b>'),
          'image/bmp': _bytes('bmp'),
          'text/uri-list': _bytes('file:///a/b.txt\r\n'),
        });
      final answer = await clipboard.read(_all) as ClipboardRead;
      expect(answer.contents.text, 'año');
      expect(answer.contents.html, '<b>');
      expect(answer.contents.picture, _bytes('png of bmp'));
      expect(answer.contents.files.single.path, '/a/b.txt');
      expect(answer.contents.isPrivate, isFalse);
    });

    test(
      'only of what was asked for, and what is too large left out',
      () async {
        gtk
          ..targets = ['UTF8_STRING', 'text/html', 'image/png']
          ..data.addAll({
            'UTF8_STRING': Uint8List(2000)..fillRange(0, 2000, 97),
            'image/png': _bytes('png'),
          });
        final answer = await clipboard.read((
          kinds: {ClipKind.text, ClipKind.picture},
          maxBytes: 1000,
          alsoPrivate: false,
        )) as ClipboardRead;
        expect(answer.tooLarge, {ClipKind.text});
        expect(answer.contents.kinds, {ClipKind.picture});
        expect(gtk.reads, isNot(contains('text/html')));
      },
    );

    group('while a password manager copies', () {
      setUp(() {
        gtk
          ..targets = ['UTF8_STRING', 'text/html']
          ..data['UTF8_STRING'] = _bytes('a')
          ..data['text/html'] = _bytes('<b>');
      });
      void secret() {
        gtk
          ..targets = ['UTF8_STRING', 'text/html', linuxPrivateTarget]
          ..data['text/html'] = _bytes('secret')
          ..changed!();
      }

      test('gives nothing of it: it is told as private', () async {
        gtk.onRead = (target) {
          if (target == 'text/html') secret();
        };
        expect(await clipboard.read(_all), isA<ClipboardIsPrivate>());
      });

      test('by the change alone, where the targets say the same', () async {
        var copies = 0;
        gtk.onRead = (target) {
          if (target != 'text/html' || copies++ > 0) return;
          gtk
            ..data['UTF8_STRING'] = _bytes('b')
            ..data['text/html'] = _bytes('<i>')
            ..changed!();
        };
        final answer = await clipboard.read(_all) as ClipboardRead;
        expect([answer.contents.text, answer.contents.html], ['b', '<i>']);
      });

      test('again and again is a refusal', () async {
        gtk.onRead = (_) => gtk.changed!();
        expect(await clipboard.read(_all), isA<ClipboardRefused>());
      });
    });

    testWidgets('a picture is made into a PNG while a widget listens', (
      tester,
    ) async {
      final whole = WholeClipboard(clipboard);
      await tester.pumpWidget(_Listens(whole.watch));
      gtk
        ..targets = ['UTF8_STRING', 'image/bmp']
        ..data['UTF8_STRING'] = _bytes('beside')
        ..data['image/bmp'] = _bytes('bmp');
      final answer = await tester.runAsync(() => whole.read(_all));
      expect((answer! as ClipboardRead).contents.picture, _bytes('png of bmp'));
      expect((answer as ClipboardRead).contents.text, 'beside');
    });

    test('nothing there is no contents', () async {
      gtk.targets = null;
      final answer = await clipboard.read(_all) as ClipboardRead;
      expect(answer.contents.kinds, isEmpty);
    });

    test(
      'with no window in use a read is refused, whatever GTK still has',
      () async {
        gtk.targets = ['UTF8_STRING'];
        gtk.mayUseClipboard = false;
        expect(await clipboard.read(_all), isA<ClipboardRefused>());
      },
    );

    test('private contents are not read', () async {
      gtk.targets = ['UTF8_STRING', linuxPrivateTarget];
      expect(await clipboard.read(_all), isA<ClipboardIsPrivate>());
      expect(gtk.reads, ['TARGETS']);
    });

    test('HTML in UTF-16 with its mark, and with a zero at the end', () {
      expect(linuxHtmlOf(_bytes('<b>\u0000')), '<b>');
      expect(
        linuxHtmlOf(Uint8List.fromList([0xFF, 0xFE, 0x3C, 0, 0xF1, 0])),
        '<ñ',
      );
      expect(
        linuxHtmlOf(Uint8List.fromList([0xFE, 0xFF, 0, 0x3C, 0, 0xF1])),
        '<ñ',
      );
      expect(linuxHtmlOf(Uint8List(0)), '');
    });
  });
}
