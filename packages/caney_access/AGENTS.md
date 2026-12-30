# caney_access

caney's sign-in flow over a host built on coqui-access: a `SignInBackend` that turns the host's replies into caney's answers. It sends
nothing itself and keeps no session: the app does both. The screen, the flow and their rules are caney's: `lib/src/sign_in/AGENTS.md`
there, "Sign-in flow".

An app names `caney` and `caney_access` by the same git url and `ref`, the second with `path: packages/caney_access`; with two refs pub
finds two caneys. It needs no dependency of its own on `coqui_access`; one that has it (for pairing) names the ref in this package's
`pubspec.yaml`.

## `package:caney_access/caney_access.dart`

Also all of `package:coqui_access/sign_in.dart`: `SignInRequest`, `SignInCall`, `SignInClient`, `SignInSend` and the replies. A host's
routes, what each body holds and which reply is which are that package's `AGENTS.md`.

```dart
typedef AccessSend = Future<Object?> Function(SignInRequest request, Future<void> givenUp);

class AccessSignIn extends SignInBackend implements SignInBackendPerFlow {
  AccessSignIn({
    required Uri address,       // the server's, as the app knows it; http or https
    required AccessSend send,   // the app's requests: answers the decoded reply, throws when there is none
    required FutureOr<void> Function(Object? data) onDone,   // what the host sent with `done`, or null
    Set<SignInMethodKind>? kinds,   // what the app can do; all when null
    String? passwordLabel,          // on every offer: SignInOffer.passwordLabel and passwordTab
    String? passwordTab,
  });
  SignInClient get client;      // for a step of the app's own
  AccessSignIn forFlow();       // the flow asks for it: the same sign-in, with calls of its own
}
```

Use it as the `backend` of a `SignInFlow`. One object is one host's sign-in: keep it in a `State`, not made in `build`. A new
backend begins the flow again, and one made in `build` with an `onDone` that rebuilds that widget loops without end. Flows over one
object share the waiting sign-in's token; each gives up only its own calls. `README.md` has an example with `package:http`.

| the host's reply | what the flow gets |
| --- | --- |
| `done`, at any call | `onDone(data)`, awaited; then `SignInDone()`, and from `offer()` null |
| `more` | the offer: methods as sent (the flow leaves out those it does not know), `next`, `ends_in_s` as `endsIn`, `setup` (`allowed`, `administrator`, any other word none), `certificate` |
| `refused` | `SignInDenied(reason, ended:)`; with `again_in_s`, whatever the reason, `SignInHeld(seconds, reason:, ended:)`. `offer()` throws it |
| none | `SignInDenied('unreachable')`; `offer()` and `startAgain()` throw what `send` threw |
| not in shape | `SignInDenied('unreadable')`, which `offer()` throws; `startAgain()` reads no reply |

- **A `done` is the end of the sign-in.** While `onDone` runs nothing is offered or tried: every call waits, then answers that
  there is nothing to do (`offer()` null, a step `SignInDenied('ended')`), and no two `onDone`s run at once, so two people never
  cross. An `onDone` that never ends leaves the screen busy: **give it a time limit**.
- **`onDone` that throws** signs nobody in, and its error goes no further (it may hold the data): catch and report inside it. A step throws a
  `StateError`, which the flow says as `strings.failed`; `offer()` throws `SignInDenied('failed')`. The client has dropped its token by
  then, so the next try of that step is told the sign-in has ended.
- **No reply keeps the token**, and so does one that cannot be read: the same step can be tried again. That holds for whatever `send`
  throws, an `Error` too. Give `send` a time limit.
- **Passkeys**: `passkeyChallenge()`, then the authenticator the flow has (`SignInFlow.passkeys`, or the platform's) with the host's options,
  then `passkey(response, handle:)`. A refusal at the first is the answer and asks nobody.
  - The request's `origin` is `PasskeyRequest.originOf(address)`, never anything of a reply. An `address` that is not the one a passkey
    was made for is refused by the host, or on the desktop by the authenticator.
  - Options that are not JSON, or that `PasskeyRequest.fromJson` refuses (an extension it does not leave out, a member it does not
    carry), are `unreadable`.
  - What the authenticator throws passes through, and the screen says it: `PasskeyCancelled` is `strings.passkeyCancelled`,
    `PasskeySiteRefused` (the host names a relying party that is not `address`'s site, or `address` can have no passkeys)
    `strings.passkeySite`, anything else `strings.failed`. A browser holds the site to its own page, and there another one is
    `strings.failed`.
- **A password with no account** (a later step after a passkey or a certificate, or a page loaded in the middle of one) is sent with no
  `name`: the host knows whose sign-in waits.
- **`client`**'s calls are coqui_access's own: they answer a `SignInReply`, `onDone` is not called for them, they are never given up
  and they wait for nothing. `client.startAgain()` drops the token and tells the host, and leaves this backend's calls running: use
  `AccessSignIn.startAgain()`.
- `address` is an `http` or `https` address with a host, else an `ArgumentError` without it; a host in other letters is taken in its
  ASCII form.
- **Logs**: in a debug build one `debugPrint` line names a call and the kind of its fault (`AccessSignIn: code: no reply
  (TimeoutException)`), with the names of members a reply or options could not be read by, and never a value. No `toString` or error
  holds a password, code, key, token, challenge or the host's data.

## Calls given up

A flow gives its calls up when the step's time is up, for another backend, when it is gone and on "start again" (`abandon()`,
`startAgain()`). Then:

- **Nothing late is used**: a reply still out reaches neither `onDone` nor the client's token, a challenge is not shown to the device
  and a signed passkey is not sent.
- **`givenUp` completes**, and `send` should abort the request (`http.AbortableRequest(abortTrigger: givenUp)`, in `README.md`). In
  a browser this matters: a request left to run sets the host's cookie when it is answered, perhaps over the next person's.
- **The host is told `start_again`** where a call that can sign in was out (not the first question or a passkey's challenge, which
  sign nobody in): once that request has ended, and before anything else is asked, so no reply can follow it. It is not sent when
  another reply has meanwhile signed somebody in or left a sign-in waiting. One that fails is not sent again (`startAgain()` throws;
  otherwise a debug line). With a `send` that ignores `givenUp`, the next question waits until the old request has ended.

**A request the host has answered is not undone by aborting it.** The host has to:

- on `start_again`, end the waiting sign-in **and the session of that browser**, clearing both cookies: a `done` whose cookie already
  arrived is otherwise still signed in, and the next `offer()` says `done`;
- for a session it hands to the app instead (a token in `done`'s data), end what was never used: a `done` that was dropped leaves one
  behind;
- expire a waiting sign-in by itself: `start_again` may never arrive.

**Sign out before showing the flow again**, and only show it once the host confirmed the sign-out: the first `offer()` is answered
`done` while the cookie stands.

## Tests

`flutter test` in this folder: over a stand-in host, call by call and as a whole `SignInFlow`, and over coqui-access's shared replies.
