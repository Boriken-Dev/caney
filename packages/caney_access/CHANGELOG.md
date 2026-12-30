# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- `AccessSignIn`: caney's `SignInBackend` over a host built on coqui-access, with the app's own requests. What comes with `done` is kept before the flow hears of it, and meanwhile nothing else is asked; a sign-in the host ended starts again; a passkey is asked for the site of the server's address; a reply that cannot be read is `unreadable`.
- A call that is given up completes its request's `givenUp` (`AccessSend`), for the app to abort it; where a call that can sign in was out, the host is then told `start_again` before anything else is asked. An answer nobody waits for keeps nothing.
