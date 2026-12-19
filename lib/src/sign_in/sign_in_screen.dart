import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'background.dart';
import 'model.dart';
import 'passkey.dart';

/// Below this width the methods are a picker, not tabs.
const double signInNarrowWidth = 480;

/// More methods than this are a picker, not tabs.
const int signInMostTabs = 4;

/// A sign-in screen that takes data and callbacks and knows no product's routes.
///
/// [methods] are offered in order (one tab each, or a picker when the screen is narrow or there are more than
/// [signInMostTabs]); [callbacks] answers the selected one with what the person entered, and the screen shows the
/// [SignInResult]. A [SignInNextStep] result moves the screen to [SignInStep.next] with the methods it names. Light or
/// dark follows the surrounding [Theme].
class SignInScreen extends StatefulWidget {
  SignInScreen({
    required this.methods,
    required this.callbacks,
    required this.brand,
    this.step = const SignInStep.first(),
    this.background,
    this.strings = const SignInStrings(),
    this.onSignedIn,
    this.passkeys,
    super.key,
  }) : assert(methods.isNotEmpty, 'a sign-in offers at least one method'),
       assert(
         methods.every((m) => callbacks.offers(m.kind)),
         'every method offered has a callback',
       );

  final List<SignInMethod> methods;
  final SignInCallbacks callbacks;
  final SignInBrand brand;
  final SignInStep step;
  final SignInBackground? background;
  final SignInStrings strings;

  /// Called once after a callback answered [SignedIn] and the autofill context was finished.
  final VoidCallback? onSignedIn;

  /// The passkey authenticator; [PasskeyAuthenticator.platform] when null.
  final PasskeyAuthenticator? passkeys;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _account = TextEditingController();
  final _secret = TextEditingController();
  final _secretFocus = FocusNode();
  late List<SignInMethod> _methods = widget.methods;
  late SignInStep _step = widget.step;
  int _index = 0;
  bool _busy = false;
  bool _done = false;
  String? _message;
  bool _error = false;
  int _waitLeft = 0;
  String? _waitText;
  Timer? _timer;

  SignInMethod get _method => _methods[_index];
  String? get _knownAccount => _step.account;
  PasskeyAuthenticator get _passkeys =>
      widget.passkeys ?? PasskeyAuthenticator.platform;

  @override
  void didUpdateWidget(SignInScreen old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.methods, widget.methods) || old.step != widget.step) {
      _methods = widget.methods;
      _step = widget.step;
      _index = 0;
      _secret.clear();
      _message = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _account.dispose();
    _secret.dispose();
    _secretFocus.dispose();
    super.dispose();
  }

  bool get _needsAccount =>
      _knownAccount == null &&
      switch (_method.kind) {
        SignInMethodKind.password ||
        SignInMethodKind.totp ||
        SignInMethodKind.recoveryCode => true,
        SignInMethodKind.certificate || SignInMethodKind.passkey => false,
      };

  void _select(int index) {
    if (index == _index || _busy) return;
    setState(() {
      _index = index;
      _secret.clear();
      if (_waitLeft == 0) _message = null;
    });
  }

  void _say(String? text, {bool error = true}) {
    _message = text;
    _error = error;
  }

  void _startWait(int seconds, String? text) {
    _timer?.cancel();
    _waitLeft = seconds;
    _waitText = text ?? widget.strings.waitMessage;
    if (seconds <= 0) {
      _waitLeft = 0;
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {
        _waitLeft -= 1;
        if (_waitLeft <= 0) {
          _waitLeft = 0;
          timer.cancel();
          _message = null;
        }
      });
    });
  }

  String get _accountName => (_knownAccount ?? _account.text).trim();

  Future<void> _submit() async {
    if (_busy || _done || _waitLeft > 0) return;
    final strings = widget.strings;
    final kind = _method.kind;
    final account = _accountName;
    final secret = _secret.text;
    final callbacks = widget.callbacks;
    if (_needsAccount && account.isEmpty) {
      setState(() => _say(strings.accountRequired));
      return;
    }
    final takesSecret =
        kind == SignInMethodKind.password ||
        kind == SignInMethodKind.totp ||
        kind == SignInMethodKind.recoveryCode;
    if (takesSecret && secret.isEmpty) {
      setState(() => _say(strings.secretRequired));
      return;
    }
    await _run(() async {
      switch (kind) {
        case SignInMethodKind.password:
          return callbacks.password!(account, secret);
        case SignInMethodKind.totp:
          return callbacks.totp!(account, secret);
        case SignInMethodKind.recoveryCode:
          return callbacks.recoveryCode!(account, secret);
        case SignInMethodKind.certificate:
          return callbacks.certificate!(_knownAccount);
        case SignInMethodKind.passkey:
          return callbacks.passkey!(_knownAccount, _passkeys);
      }
    }, account: account);
  }

  Future<void> _run(
    Future<SignInResult> Function() call, {
    required String account,
  }) async {
    final strings = widget.strings;
    setState(() {
      _busy = true;
      _message = null;
    });
    SignInResult? result;
    try {
      result = await call();
    } on PasskeyCancelled {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _say(strings.passkeyCancelled, error: false);
      });
      return;
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _secret.clear();
        _say(strings.failed);
      });
      return;
    }
    if (!mounted) return;
    switch (result) {
      case SignedIn():
        setState(() {
          _busy = false;
          _done = true;
          _secret.clear();
          _say(strings.signedIn, error: false);
        });
        TextInput.finishAutofillContext(shouldSave: true);
        widget.onSignedIn?.call();
      case SignInRefused(:final message):
        setState(() {
          _busy = false;
          _secret.clear();
          _say(message);
        });
        if (_method.kind != SignInMethodKind.certificate &&
            _method.kind != SignInMethodKind.passkey) {
          _secretFocus.requestFocus();
        }
      case SignInWait(:final seconds, :final message):
        setState(() {
          _busy = false;
          _secret.clear();
          _startWait(seconds, message);
          _message = _waitText;
          _error = true;
        });
      case SignInNextStep(:final methods, :final account):
        final offered = [
          for (final m in methods)
            if (widget.callbacks.offers(m.kind)) m,
        ];
        setState(() {
          _busy = false;
          _secret.clear();
          if (offered.isEmpty) {
            _say(strings.failed);
          } else {
            _methods = offered;
            _index = 0;
            _step = SignInStep.next(account: account ?? _accountName);
            _say(null);
          }
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final accent = widget.brand.accent;
    final scheme = accent == null
        ? base.colorScheme
        : base.colorScheme.copyWith(
            primary: accent,
            onPrimary:
                contrastRatio(accent, const Color(0xFFFFFFFF)) >=
                    contrastRatio(accent, const Color(0xFF000000))
                ? const Color(0xFFFFFFFF)
                : const Color(0xFF000000),
          );
    final theme = base.copyWith(colorScheme: scheme);
    final background = widget.background;
    final opacity = background == null
        ? 1.0
        : panelOpacityFor(
            surface: scheme.surface,
            text: scheme.onSurface,
            opacity: background.panelOpacity,
          );
    final panel = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: opacity),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: _content(context, theme),
      ),
    );
    final body = SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: panel,
          ),
        ),
      ),
    );
    return Theme(
      data: theme,
      child: Material(
        color: scheme.surface,
        child: SignInBackdrop(
          background: background ?? const SignInBackground(scrim: 0),
          brightness: scheme.brightness,
          base: scheme.surfaceContainerLow,
          child: body,
        ),
      ),
    );
  }

  Widget _content(BuildContext context, ThemeData theme) {
    final strings = widget.strings;
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    return AutofillGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.brand.mark case final mark?)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Image(
                image: mark,
                height: 56,
                excludeFromSemantics: true,
                errorBuilder: (context, error, stack) =>
                    const SizedBox(height: 56),
              ),
            ),
          Semantics(
            header: true,
            child: Text(
              widget.brand.name,
              textAlign: TextAlign.center,
              style: text.headlineSmall,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _knownAccount == null
                ? strings.title
                : strings.signingInAs(_knownAccount!),
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          if (_methods.length > 1) _selector(context, scheme),
          if (_methods.length > 1) const SizedBox(height: 16),
          _form(context, scheme),
          Semantics(
            liveRegion: true,
            container: true,
            child: _message == null
                ? const SizedBox(height: 0)
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _waitLeft > 0
                          ? '$_message ${strings.waitCountdown(_waitLeft)}'
                          : _message!,
                      textAlign: TextAlign.center,
                      style: text.bodyMedium?.copyWith(
                        color: _error ? scheme.error : scheme.onSurface,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _selector(BuildContext context, ColorScheme scheme) {
    return LayoutBuilder(
      builder: (context, box) {
        final picker =
            MediaQuery.sizeOf(context).width < signInNarrowWidth ||
            _methods.length > signInMostTabs;
        if (picker) {
          return InputDecorator(
            decoration: InputDecoration(
              labelText: widget.strings.chooseMethod,
              border: const OutlineInputBorder(),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 4,
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                key: const ValueKey('sign-in-picker'),
                isExpanded: true,
                value: _index,
                onChanged: _busy ? null : (i) => _select(i ?? _index),
                items: [
                  for (var i = 0; i < _methods.length; i++)
                    DropdownMenuItem(value: i, child: Text(_methods[i].label)),
                ],
              ),
            ),
          );
        }
        return Semantics(
          container: true,
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              for (var i = 0; i < _methods.length; i++)
                _Tab(
                  key: ValueKey('sign-in-tab-${_methods[i].kind.id}'),
                  label: _methods[i].label,
                  selected: i == _index,
                  enabled: !_busy,
                  onTap: () => _select(i),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _form(BuildContext context, ColorScheme scheme) {
    final strings = widget.strings;
    final kind = _method.kind;
    final children = <Widget>[];
    if (_needsAccount) {
      children.add(
        TextField(
          key: const ValueKey('sign-in-account'),
          controller: _account,
          enabled: !_busy,
          autofillHints: const [AutofillHints.username],
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: strings.account,
            border: const OutlineInputBorder(),
          ),
        ),
      );
      children.add(const SizedBox(height: 12));
    }
    switch (kind) {
      case SignInMethodKind.password:
        children.add(
          _secretField(
            strings.password,
            obscure: true,
            hints: const [AutofillHints.password],
          ),
        );
      case SignInMethodKind.totp:
        children.add(
          _secretField(
            strings.code,
            hints: const [AutofillHints.oneTimeCode],
            keyboard: TextInputType.number,
          ),
        );
      case SignInMethodKind.recoveryCode:
        children.add(_secretField(strings.recoveryCode));
      case SignInMethodKind.certificate:
        children.add(
          Text(strings.certificateNote, textAlign: TextAlign.center),
        );
      case SignInMethodKind.passkey:
        if (!_passkeys.available) {
          children.add(
            Text(strings.passkeyUnavailable, textAlign: TextAlign.center),
          );
        }
    }
    children.add(const SizedBox(height: 16));
    final unavailable =
        kind == SignInMethodKind.passkey && !_passkeys.available;
    final label = switch (kind) {
      SignInMethodKind.certificate => strings.certificateRetry,
      SignInMethodKind.passkey => strings.passkeyButton,
      _ => strings.submit,
    };
    children.add(
      FilledButton(
        key: const ValueKey('sign-in-submit'),
        onPressed: _busy || _done || _waitLeft > 0 || unavailable
            ? null
            : _submit,
        child: _busy
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(strings.working),
                ],
              )
            : Text(label),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _secretField(
    String label, {
    bool obscure = false,
    List<String>? hints,
    TextInputType? keyboard,
  }) {
    return TextField(
      key: ValueKey('sign-in-secret-${_method.kind.id}'),
      controller: _secret,
      focusNode: _secretFocus,
      enabled: !_busy,
      obscureText: obscure,
      autofillHints: hints,
      keyboardType: keyboard,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => unawaited(_submit()),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      role: SemanticsRole.tab,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? scheme.primary : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}
