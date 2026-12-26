// The clipboard of every kind on Linux, over a stand-in for GTK: these run on every platform.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';

import 'package:caney/src/files/clipboard_types.dart';
import 'package:caney/src/files/linux_clipboard.dart';
import 'package:caney/src/files/linux_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

final class _Gtk implements LinuxSelection {
  void Function()? changed;
  List<String>? targets = const [];
  final data = <String, Uint8List>{};
  final reads = <String>[];
  void Function()? _held;
  bool holdTargets = false;

  @override
  bool ownsClipboard = false;
  @override
  bool mayUseClipboard = true;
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
