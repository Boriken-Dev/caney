import 'package:guatiao_flutter/guatiao_flutter.dart';

import 'paths.dart';

/// The path the app proposes for the field at [path], from the draft as it is
/// now, without its secrets; null for none.
typedef ProposePath = String? Function(String path, Map<String, Object?> draft);

/// A path field drawn now: whether it has to be filled, and whether the focus
/// is in it.
typedef DrawnPath = ({bool required, bool focused});

/// A path field of the draft: where it is, a name that stays with it when list
/// entries before it come and go, and whether it may be written undrawn.
typedef _Field = ({String path, String name, bool required, bool writable});

// What stands in a held field's place until a person types there.
const _heldMark = '\u{f0000}held';

/// Which path fields of a draft follow the app's proposals. Whether one may is
/// decided when it is first seen. Kept with the model, so a form built again
/// knows.
class Proposals {
  Proposals._(this.model) {
    // A held path is a secret, also once a person has typed there.
    _findHeld(model.value(placeholder: _heldMark), const []);
    look(null, const {});
  }

  factory Proposals.of(FormModel model) => _kept[model] ??= Proposals._(model);

  static final _kept = Expando<Proposals>();

  final FormModel model;

  // By name: what a following field was last given, and whether the person
  // has written it before; null for one that does not follow.
  final _follows = <String, ({String value, bool own})?>{};
  // Fields of a part, which the schema walked here does not name.
  final _parts = <String>{};
  final _choices = <String>{};
  final _held = <List<Object>>[];

  /// The field at [path] is drawn with the app's choices: it takes no path.
  void offersChoices(String path) => _choices.add(path);

  /// The person chose what [path] holds: it follows no more.
  void chosen(String path) => _follows[_name(path)] = null;

  /// The person took the proposal [value] for [path]: followed again, and
  /// theirs all the same.
  void taken(String path, String value) =>
      _follows[_name(path)] = (value: value, own: true);

  /// What was saved follows nothing more.
  void saved() {
    look(null, const {});
    _follows.updateAll((_, _) => null);
  }

  /// Writes what [propose] answers into the fields that follow it, drawn or
  /// not, and returns the proposals for those in [drawn], by path. With no
  /// [propose] it only takes note of what is there.
  Map<String, String> look(ProposePath? propose, Map<String, DrawnPath> drawn) {
    final (:paths, :secrets) = _walk();
    final fields = {for (final field in paths) field.path: field};
    for (final MapEntry(:key, :value) in drawn.entries) {
      if (fields.containsKey(key)) continue;
      _parts.add(key);
      fields[key] = (
        path: key,
        name: key,
        required: value.required,
        writable: true,
      );
    }
    for (final path in _parts) {
      if (!model.holds(path)) continue;
      fields.putIfAbsent(
        path,
        () => (path: path, name: path, required: false, writable: true),
      );
    }

    final offered = <String, String>{};
    Map<String, Object?>? draft;
    for (final (:path, :name, :required, :writable) in fields.values) {
      if (_choices.contains(path)) continue;
      final now = model.text(path) ?? '';
      _follows.putIfAbsent(
        name,
        () => required && !model.holds(path) ? (value: now, own: false) : null,
      );
      // Written by somebody else: theirs from now on.
      if (_follows[name] case final follow? when follow.value != now) {
        _follows[name] = null;
      }
      if (propose == null) continue;
      final proposal = propose(path, draft ??= _draft(secrets));
      if (proposal == null || proposal.isEmpty) continue;
      final here = drawn[path];
      if (here != null) offered[path] = proposal;
      final follow = _follows[name];
      // Never under the person's hands.
      if (follow == null || proposal == now || here?.focused == true) continue;
      if (here == null && !writable && !model.holds(path)) continue;
      _follows[name] = (value: proposal, own: follow.own);
      model.setValue(path, proposal);
      // The app's writing, unless the person wrote there before.
      if (!follow.own) model.settle(path);
      draft = null;
    }
    return offered;
  }

  String _name(String path) =>
      {for (final field in _walk().paths) field.path: field.name}[path] ?? path;

  /// The draft without its secrets.
  Map<String, Object?> _draft(List<List<Object>> secrets) {
    final draft = model.value(placeholder: '');
    for (final steps in [...secrets, ..._held]) {
      Object? at = draft;
      for (final step in steps.take(steps.length - 1)) {
        at = switch (at) {
          final Map<Object?, Object?> map => map[step],
          final List<Object?> list when step is int && step < list.length =>
            list[step],
          _ => null,
        };
      }
      final last = steps.last;
      if (at is Map) at.remove(last);
      if (at is List && last is int && last < at.length) at[last] = null;
    }
    return draft;
  }

  void _findHeld(Object? value, List<Object> steps) {
    if (value == _heldMark) _held.add(steps);
    if (value case final Map<Object?, Object?> map) {
      for (final MapEntry(:key, :value) in map.entries) {
        _findHeld(value, [...steps, key!]);
      }
    } else if (value case final List<Object?> list) {
      for (var at = 0; at < list.length; at++) {
        _findHeld(list[at], [...steps, at]);
      }
    }
  }

  /// Every field of the draft, drawn or not: the path fields, and where the
  /// secrets are.
  ({List<_Field> paths, List<List<Object>> secrets}) _walk() {
    final paths = <_Field>[];
    final secrets = <List<Object>>[];
    late final void Function(String, String, List<Object>, FieldSchema) members;

    void field(
      String path,
      String name,
      List<Object> steps,
      FieldSchema schema, {
      required String owner,
      required bool required,
      // Where guatiao looks its hints up: a variant's field has them with the
      // variant's owner, as `owner.member`.
      required String scopePath,
      required FieldSchema scope,
      required String relative,
    }) {
      if (schema.sensitive ||
          schema.items?.sensitive == true ||
          schema.values?.sensitive == true) {
        secrets.add(steps);
      } else if (schema.variantTag != null) {
        final arm = schema.variantArm(model.variantName(path, schema));
        if (arm == null) return;
        for (final key in arm.memberKeys) {
          final member = arm.schema.member(key);
          if (member == null) continue;
          field(
            memberPath(path, key),
            memberPath('$name|${arm.name}', key),
            [...steps, key],
            member,
            owner: path,
            required: arm.schema.requiredKeys.contains(key),
            scopePath: scopePath,
            scope: scope,
            relative: memberPath(relative, key),
          );
        }
      } else if (schema.memberArm case final arm?
          when model.usesMemberArm(path)) {
        members(path, name, steps, arm);
      } else if (schema.hasMembers) {
        members(path, name, steps, schema);
      } else if (schema.items case final items?
          when schema.isList && items.hasMembers) {
        final ids = model.entryIds(path);
        for (var at = 0; at < ids.length; at++) {
          members(entryPath(path, at), '$name[#${ids[at]}]', [
            ...steps,
            at,
          ], items);
        }
      } else if (schema.values case final values?
          when schema.isOpenMap && values.hasMembers) {
        final keys = model.mapKeys(path);
        for (final key in keys) {
          members(keyedPath(path, key), keyedPath(name, key), [
            ...steps,
            key,
          ], values);
        }
        // An entry added again is a new one.
        final live = [for (final key in keys) keyedPath(name, key)];
        _follows.removeWhere(
          (other, _) =>
              other.startsWith('$name[') && !live.any(other.startsWith),
        );
      } else if (model.holdsSecret(scopePath, relative, schema, scope)) {
        secrets.add(steps);
      } else if (takesPath(
        model.hints(scopePath, relative, scope).widget,
        schema,
      )) {
        paths.add((
          path: path,
          name: name,
          required: required && !schema.types.contains('null'),
          // Not one that would bring about what it lies in.
          writable:
              (owner.isEmpty || model.holds(owner)) &&
              model.isVisible(scopePath, relative, scope),
        ));
      }
    }

    members = (at, name, steps, scope) {
      for (final group in model.layout(at, scope)) {
        for (final key in group.fields) {
          final path = memberPath(at, key);
          final schema = scope.member(key) ?? model.field(path);
          if (schema == null) continue;
          field(
            path,
            memberPath(name, key),
            [...steps, key],
            schema,
            owner: at,
            required: scope.requiredKeys.contains(key),
            scopePath: at,
            scope: scope,
            relative: key,
          );
        }
      }
    };
    members('', '', const [], model.schema);
    return (paths: paths, secrets: secrets);
  }
}
