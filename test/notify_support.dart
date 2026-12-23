import 'dart:async';

import 'package:caney/src/notify/browser_notifier.dart';
import 'package:flutter/foundation.dart';

/// A browser's `Notification`, as the notifier sees it, that keeps what it was asked.
final class FakeBrowser implements NotifyBrowser {
  String? reason;
  @override
  String permission = 'default';
  String answer = 'granted';
  bool createThrows = false;
  bool tells = true;
  final calls = <String>[];
  final shown = <FakeShown>[];
  VoidCallback? permissionChanged;

  @override
  String? get unavailable => reason;

  @override
  Future<String> requestPermission() async {
    calls.add('request');
    permission = answer;
    return answer;
  }

  @override
  NotifyShown create({
    required String title,
    String? body,
    required String tag,
    required bool silent,
    required VoidCallback onClick,
    required VoidCallback onClose,
  }) {
    calls.add('create:$tag');
    if (createThrows) throw StateError('Illegal constructor');
    final one = FakeShown(this, title, body, tag, silent, onClick, onClose);
    shown.add(one);
    return one;
  }

  @override
  void bringToFront() => calls.add('front');

  @override
  VoidCallback? watchPermission(VoidCallback changed) {
    calls.add('watch');
    if (!tells) return null;
    permissionChanged = changed;
    return () {
      calls.add('unwatch');
      permissionChanged = null;
    };
  }

  /// The person changes the permission in the browser's settings.
  void change(String to) {
    permission = to;
    permissionChanged?.call();
  }
}

final class FakeShown implements NotifyShown {
  FakeShown(
    this.browser,
    this.title,
    this.body,
    this.tag,
    this.silent,
    this.onClick,
    this.onClose,
  );

  final FakeBrowser browser;
  final String title;
  final String? body;
  final String tag;
  final bool silent;
  final VoidCallback onClick;
  final VoidCallback onClose;
  bool closed = false;

  @override
  void close() {
    browser.calls.add('close:$tag');
    if (closed) return;
    closed = true;
    onClose();
  }
}

/// A [ValueListenable] that counts its listeners.
final class CountedAttended extends ChangeNotifier
    implements ValueListenable<bool> {
  CountedAttended(this._value);

  bool _value;
  int count = 0;

  @override
  bool get value => _value;

  set value(bool next) {
    if (next == _value) return;
    _value = next;
    notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    count++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    count--;
    super.removeListener(listener);
  }
}

/// Collects the ids [stream] gives.
List<String> collect(Stream<String> stream, [List<String>? into]) {
  final seen = into ?? <String>[];
  stream.listen(seen.add);
  return seen;
}

Future<void> settle() => Future<void>.delayed(Duration.zero);
