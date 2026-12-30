import 'package:flutter/widgets.dart';

/// What a row of an `ItemTable` says while the table is narrow and the row is folded: its name, what is wrong or
/// wanted, and one line of the rest.
@immutable
final class ItemBrief {
  const ItemBrief({
    required this.name,
    this.sign,
    this.wrong,
    this.failed = false,
    this.rest = const [],
    this.end,
  });

  /// On one line. A screen reader says it for the row where the table has no `rowName`.
  final String name;

  /// Before the name: an icon or a dot, about 18 logical pixels.
  final Widget? sign;

  /// What is wrong with the row, or what it wants of a person, on two lines at most; null for one that needs nobody.
  final String? wrong;

  /// Whether [wrong] is a failure, in `LookTokens.danger`, and not a warning.
  final bool failed;

  /// What else there is to say, on one line, the first first; null and blank ones are left out.
  final List<String?> rest;

  /// A word or a time at the end of the name's line.
  final String? end;
}
