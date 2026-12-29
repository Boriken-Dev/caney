# caney_access

caney's sign-in flow over a host built on coqui-access: a `SignInBackend` that turns the host's replies into caney's answers. It sends
nothing itself and keeps no session: the app does both. The screen, the flow and their rules are caney's: `lib/src/sign_in/AGENTS.md`
there, "Sign-in flow".

An app names `caney` and `caney_access` by the same git url and `ref`, the second with `path: packages/caney_access`; with two refs pub
finds two caneys. It needs no dependency of its own on `coqui_access`; one that has it (for pairing) names the ref in this package's
`pubspec.yaml`.

## `package:caney_access/caney_access.dart`

Also all of `package:coqui_access/sign_in.dart`: `SignInSend`, `SignInRequest`, `SignInCall`, `SignInClient` and the replies. A host's
routes, what each body holds and which reply is which are that package's `AGENTS.md`.

```dart
class AccessSignIn extends SignInBackend {
  AccessSignIn({
    required Uri address,       // the server's, as the app knows it; http or https
    required SignInSend send,   // the app's requests: answers the decoded reply, throws when there is none
    required FutureOr<void> Function(Object? data) onDone,   // what the host sent with `done`, or null
    Set<SignInMethodKind>? kinds,   // what the app can do; all when null
    String? passwordLabel,          // on every offer: SignInOffer.passwordLabel and passwordTab
    String? passwordTab,
  });
  final SignInClient client;    // for a step of the app's own
}
```

Use it as the `backend` of a `SignInFlow`. One object is one person's way through signing in: keep it in a `State`, not made in `build`
(a new backend begins the flow again). `README.md` has an example with `package:http`.

| the host's reply | what the flow gets |
| --- | --- |
| `done`, at any call | `onDone(data)`, awaited; then `SignInDone()`, and from `offer()` null |
| `more` | the offer: methods as sent (the flow leaves out those it does not know), `next`, `ends_in_s` as `endsIn`, `setup` (`allowed`, `administrator`, any other word none), `certificate` |
| `refused` | `SignInDenied(reason, ended:)`; with `again_in_s`, whatever the reason, `SignInHeld(seconds, reason:, ended:)`. `offer()` throws it |
| none, or one not in shape | `SignInDenied('unreachable')`; `offer()` and `startAgain()` throw what came (`SignInReplyError` for the shape) |

- **`onDone` that throws** signs nobody in, and its error goes no further (it may hold the data): catch and report inside it. A step throws a
  `StateError`, which the flow says as `strings.failed`; `offer()` throws `SignInDenied('failed')`. The client has dropped its token by
  then, so the next try of that step is told the sign-in has ended.
- **No reply keeps the token**: the same step can be tried again. That holds for whatever `send` throws, an `Error` too, and for a reply
  with no known `kind` or a field of another type. Give `send` a time limit.
- **Passkeys**: `passkeyChallenge()`, then the authenticator the flow has (`SignInFlow.passkeys`, or the platform's) with the host's options,
  then `passkey(response, handle:)`. A refusal at the first is the answer and asks nobody.
  - The request's `origin` is `address.origin`, never anything of a reply. An `address` that is not the one a passkey was made for is
    refused by the host, or on the desktop by the authenticator.
  - Options that are not JSON, or that `PasskeyRequest.fromJson` refuses (extensions, a member it does not carry), are `unreachable`.
  - What the authenticator throws passes through, and the screen says it: `PasskeyCancelled` is `strings.passkeyCancelled`,
    `PasskeySiteRefused` (the host names a relying party that is not `address`'s site, or `address` can have no passkeys)
    `strings.passkeySite`, anything else `strings.failed`.
- **A password with no account** (a later step after a passkey or a certificate, or a page loaded in the middle of one) is sent with no
  `name`: the host knows whose sign-in waits.
- **An answer nobody waits for** keeps nothing: after `abandon()` (the flow calls it when the step's time is up, for another backend and
  when it is gone) or `startAgain()`, a reply still out does not reach `onDone`, a challenge is not shown to the device and a signed
  passkey is not sent. A host that keeps the session in a cookie has by then set it, and answers the next `offer()` with `done`.
- **`client`**'s calls are coqui_access's own: they answer a `SignInReply`, and `onDone` is not called for them.
- `http` or `https` is all `address` may be (`Uri.origin` throws a `StateError` for another). Nothing here logs, and no `toString` or
  error of it holds a password, code, key, token, challenge or the host's data.

## Tests

`flutter test` in this folder: over a stand-in host, call by call and as a whole `SignInFlow`, and over coqui-access's shared replies.
