# `dart run caney:notices`: the licences of an app's native parts

Runs in an app that has caney, in the app's folder, and is plain Dart. An unknown argument prints the usage.

Flutter's licence page lists Dart packages only. This command writes the licences of the rest into one text file of the app's
assets: the crates its Rust core links, and the texts the app keeps for its other native parts.

```
dart run caney:notices --manifest rust/Cargo.toml --target aarch64-linux-android --target x86_64-pc-windows-msvc \
    --texts licences --texts web/assets/fonts/fallback
```

```yaml
flutter:
  assets:
    - assets/native_notices.txt
```

```dart
import 'package:caney/licenses.dart';   // also in caney.dart

void main() {
  addLicenses('assets/native_notices.txt');   // void addLicenses(String asset, {AssetBundle? bundle})
  runApp(const MyApp());
}
```

`addLicenses` gives the file to `LicenseRegistry`. It is read when the licence page asks, not before. Call it once: each call
adds the entries again. A file that is not in the assets is an error on that page.

| Option | |
| --- | --- |
| `--manifest FILE` | The core's `Cargo.toml`. Its `Cargo.lock` is read with `cargo metadata --locked` and not changed |
| `--package NAME` | In a workspace with no crate of its own at the root: what is linked into the app. Repeat for several |
| `--target TRIPLE` | A platform the app is built for. Repeat for several. Without one, the crates of every platform are listed |
| `--features LIST`, `--no-default-features` | As the app builds its core |
| `--prefer LIST` | Which licence of a crate that offers neither MIT nor Apache-2.0, such as `--prefer BSD-3-Clause,Zlib` |
| `--texts FOLDER` | Texts the app keeps. Repeat for several |
| `--to FILE` | Default `assets/native_notices.txt` |
| `--check` | Writes nothing. Exit code 0 where the file is current, 1 where it is not |

With `--texts` and no `--manifest`, no Rust is needed. Exit codes: 0 done, 1 a fault to mend (a missing text, a choice, a file
that is not current), 2 a wrong argument or a `cargo` that failed. Nothing is written after a fault.

**Which crates.** Every crate that ends up in the app: the normal dependencies of the core, followed through. Build and dev
dependencies and proc macros are left out, with what only they use. A crate from a path with `publish = false` is the app's own
and is left out too; what it depends on is not.

**Which texts.** Those in the crate's own folder, and the file its `license-file` names.

- Where a crate offers several licences (`MIT OR Apache-2.0`), one: MIT, else Apache-2.0, else the first of `--prefer` it
  offers. Where it offers several and none of these, the command says so and ends. With `AND`, every part.
- A file named for no licence (`LICENSE`, `COPYING`) serves for one that has no file of its own.
- `NOTICE` and `COPYRIGHT` files, and others such as `LICENSE-THIRD-PARTY`, are kept whatever the choice.
- A crate with no text is named and the command ends. **Many crates ship none**, and a crate from a git repository often has its
  licence at the repository's root, outside the crate's folder. Give each as `<a texts folder>/<crate>.txt`.

**Texts the app gives.** Every file directly in a `--texts` folder is one part, named as the file is without `.txt` or `.md`: a
native library, a font. A file named for a linked crate is that crate's text, in place of its own.

**The file.** As Flutter writes its own `NOTICES`: entries with a line of 80 dashes between them, each the names, an empty line
and the text. Each text is there once, with every name it is for. LF ends, the same bytes for the same input. `--check` reads CRLF
as LF.
