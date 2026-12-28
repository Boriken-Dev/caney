// A brand's accent on some looks only, or one for each look.
import 'package:caney/appearance.dart';
import 'package:caney/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _brand = AppBrand(
  name: 'Acme',
  accent: '#9A5B1E',
  accentOnDark: '#D9A066',
);

Color _accent(AppLook look, [Brightness side = Brightness.light]) =>
    look.side(side).tokens.accent;

AppLook _look(Appearance appearance, String id) =>
    appearance.looks.firstWhere((look) => look.id == id);

Appearance _appearance(
  LookAccent? Function(AppLook look)? accentFor, {
  AppBrand? brand = _brand,
}) {
  final appearance = Appearance(
    looks: BasicLooks.all,
    brand: brand,
    accentFor: accentFor,
  );
  addTearDown(appearance.dispose);
  return appearance;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a named accent is opaque on both sides before contrast correction', () {
    final look = BasicLooks.neutral.branded(
      _brand,
      accent: const LookAccent(Color(0x002353BE), dark: Color(0x448AB4FF)),
    );
    expect(_accent(look), const Color(0xFF2353BE));
    expect(_accent(look, Brightness.dark), const Color(0xFF8AB4FF));
  });

  test('branded takes an accent in place of the brand\'s, moved until it '
      'reads', () {
    final look = BasicLooks.neutral.branded(
      _brand,
      accent: const LookAccent(Color(0xFF2353BE), dark: Color(0xFF8AB4FF)),
    );
    expect(_accent(look), const Color(0xFF2353BE));
    expect(_accent(look, Brightness.dark), const Color(0xFF8AB4FF));
    // One colour is both sides'; a pale one is moved on the light side.
    final pale = BasicLooks.neutral.branded(
      _brand,
      accent: const LookAccent(Color(0xFFFFF59D)),
    );
    expect(_accent(pale), isNot(const Color(0xFFFFF59D)));
    expect(checkLook(pale), isEmpty);
  });

  test('an accent of its own keeps the look\'s, the brand notwithstanding', () {
    final look = BasicLooks.paper.branded(
      _brand,
      accent: const LookAccent.own(),
    );
    expect(look, same(BasicLooks.paper));
  });

  test('a look that the app names takes its accent though it is not '
      'brandable, and reads', () {
    final look = BasicLooks.contrast.branded(
      _brand,
      accent: const LookAccent(Color(0xFF2353BE), dark: Color(0xFF8AB4FF)),
    );
    expect(_accent(look), isNot(_accent(BasicLooks.contrast)));
    expect(checkLook(look, minimum: 7), isEmpty);
    expect(BasicLooks.contrast.branded(_brand), same(BasicLooks.contrast));
  });

  test('Appearance puts the brand on the looks the app says, and no other', () {
    final appearance = _appearance(
      (look) => look.id == 'neutral' ? null : const LookAccent.own(),
    );
    expect(
      _accent(_look(appearance, 'neutral')),
      _accent(BasicLooks.neutral.branded(_brand)),
    );
    expect(_look(appearance, 'paper'), same(BasicLooks.paper));
    expect(_look(appearance, 'slate'), same(BasicLooks.slate));
  });

  test('Appearance gives each look its own accent', () {
    const of = {
      'neutral': LookAccent(Color(0xFF2353BE)),
      'paper': LookAccent(Color(0xFF7A1F1F)),
    };
    final appearance = _appearance((look) => of[look.id]);
    expect(_accent(_look(appearance, 'neutral')), const Color(0xFF2353BE));
    expect(_accent(_look(appearance, 'paper')), const Color(0xFF7A1F1F));
    expect(
      _accent(_look(appearance, 'slate')),
      _accent(BasicLooks.slate.branded(_brand)),
    );
  });

  test('an accent for a look needs no brand, and one that is left alone stays '
      'as it was', () {
    final appearance = _appearance(
      (look) => look.id == 'paper' ? const LookAccent(Color(0xFF7A1F1F)) : null,
      brand: null,
    );
    expect(_accent(_look(appearance, 'paper')), const Color(0xFF7A1F1F));
    expect(_look(appearance, 'neutral'), same(BasicLooks.neutral));
  });

  test('looks that come later take their accent too, each asked once', () {
    final asked = <String>[];
    final appearance = _appearance((look) {
      asked.add(look.id);
      return look.id == 'paper' ? const LookAccent(Color(0xFF7A1F1F)) : null;
    });
    final paper = _look(appearance, 'paper');
    final later = AppLook.fromSeed('acme', 'Acme', const Color(0xFF00695C));
    appearance.looks = [...BasicLooks.all, later];
    expect(_look(appearance, 'paper'), same(paper));
    expect(asked, [...BasicLooks.all.map((look) => look.id), 'acme']);
  });
}
