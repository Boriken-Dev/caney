import 'dart:io';

import 'package:caney/caney.dart';
import 'package:caney/src/appearance/caney_packs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Every text of [words], each with arguments that reach each of its forms.
List<String> _shell(ShellWords words) => [
  words.sections,
  words.badge(1),
  words.badge(4),
  words.resize,
  words.resizeHint,
  words.pixels(1),
  words.pixels(300),
  words.paletteLabel,
  words.paletteHint,
  words.paletteNothing,
  words.paletteSearching,
  words.paletteFailed,
  words.dismissNotice,
  words.noticesWaiting(2),
  for (final kind in NoticeKind.values) words.noticeKind(kind),
  words.paletteResults(1),
  words.paletteResults(5),
  words.paletteFirst(2, 9),
  words.withKeys('Find', 'Ctrl+F'),
  words.more,
  words.resizeSide,
  words.resizePanel('Log'),
  words.panelWindow,
  words.panelBack,
  words.windowRefused(WindowRefusal.blocked),
  words.windowRefused(null),
  words.tryAgain,
  words.closeDialog,
  words.choicePosition(2, 5),
  words.choiceScrollBack,
  words.choiceScrollForward,
  words.shortcutPress,
  words.shortcutChange('Find', 'Ctrl+F'),
  words.shortcutReset('Ctrl+F'),
  words.shortcutUnusable,
  words.shortcutTaken('Ctrl+F', 'Find'),
  words.shortcutKept('PageDown', 'Find'),
  words.shortcutTakeAway('Ctrl+F'),
  words.shortcutNone,
  for (final state in AnywhereKeyState.values)
    ?words.shortcutAnywhere(AnywhereKey(state, chosen: 'Super+F')),
  words.linkOpen,
  words.linkNewTab,
  words.linkNewWindow,
  words.linkCopy,
  words.linkNotCopied,
  words.markdownShowAddress,
  words.markdownPicture,
  words.markdownCopyCode,
  words.markdownFootnote(2),
  words.pictureTooLarge(5000, 4000),
  words.pictureTooLargeFrames(500, 500, 200),
  words.pictureTooManyBytes,
  words.pictureRefused,
  words.pictureFailed,
  words.pictureUnreadable,
  words.copyCommand,
  words.copied,
  words.copyRefused,
  words.secretShow('Key'),
  words.secretHide('Key'),
  words.secretCopy('Key'),
  words.secretHidden('Key'),
  words.secretWaiting,
  words.secretRefused,
  words.secretFailed,
  words.secretNotCopied,
  words.secretCopied(const Duration(seconds: 30)),
  words.secretCopied(const Duration(minutes: 5)),
  words.secretCopiedIfFocused(const Duration(seconds: 1)),
  words.secretCopiedStays,
  words.secretClear,
  words.secretCleared,
  words.filters,
  words.filtersCount(2),
  words.clearFilters,
  words.filterValue('Color', 'Red'),
  words.removeFilterValue('Color: Red'),
  words.facetValueCount('Red', 2),
  words.filteredRows(0, 1),
  words.filteredRows(2, 8),
  words.tableSelectedCount(1),
  words.tableSelectedCount(3),
  words.tableHiddenSelection(1),
  words.tableHiddenSelection(3),
  words.clearTableSelection,
  words.tableNoRows,
  words.tableNoMatches,
  words.facetNothing,
  words.closeSearch,
  words.tableSort,
  words.showMore(3),
  words.showFewer,
  words.hintAbout('Atlas'),
  words.briefArrow('Atlas', open: false),
  words.briefArrow('Atlas', open: true),
  words.selectAll,
  words.selectRow(null),
  words.selectRow('a.txt'),
  words.sortedBy('Name', ascending: true),
  words.sortedBy('Name', ascending: false),
  words.tabPlace(1, 3),
  words.tabMoved('Log', 2, 3),
  words.tabsMore(1),
  words.tabsMore(3),
  words.tabAdd,
  words.tabRename,
  words.tabClose,
  words.tabMove(right: true),
  words.tabMove(right: false),
  words.tabName,
  words.menuLoading,
  words.menuFailed,
  words.menuEmpty,
  words.treeRow('src', level: 1, place: 1, count: 2, open: null),
  words.treeRow('src', level: 1, place: 1, count: 2, open: true),
  words.treeRow('src', level: 2, place: 2, count: 2, open: false),
  words.treeArrow('src', open: true),
  words.treeArrow('src', open: false),
  words.treeOpen,
  words.treeFailed('gone'),
  words.treeAgain,
  words.treeNoMatch,
  words.treePartly,
  words.findHint,
  words.findNext,
  words.findPrevious,
  words.findClose,
  words.findCase,
  words.findMatches(0, 0),
  words.findMatches(0, 3),
  words.findMatches(2, 7),
  words.findMatches(2, 10000, more: true),
  words.viewAs,
  words.viewPreview,
  words.viewSource,
  words.viewTree,
  words.viewTable,
  words.viewChanges,
  words.viewPicture,
  words.viewDetails,
  words.viewText,
  words.viewCut,
  words.viewReadRest,
  words.viewEmpty,
  words.viewSelectAll,
  words.viewCopyAll,
  words.viewCopySelection,
  words.viewWrap,
  words.viewFollow,
  words.viewContents,
  words.viewZoomIn,
  words.viewZoomOut,
  words.viewZoomFit,
  words.viewZoomActual,
  words.viewShowSource,
  words.viewCopyValue,
  words.viewCopyPath,
  words.viewPartly('1 KB', '3 MB'),
  words.viewLine(3, 'a'),
  words.viewUnreadable('JSON', 'x'),
  words.viewTooLarge('JSON'),
  words.viewTreeCut,
  words.viewTreeMore(1),
  words.viewTreeMore(5),
  words.viewRowsCut(1),
  words.viewRowsCut(5),
  words.viewColumnsCut(1),
  words.viewColumnsCut(5),
  words.openMenu,
  words.showControls,
  words.terminal,
  words.terminalCopy,
  words.terminalPaste,
  words.terminalSelectAll,
  words.terminalFind,
  words.terminalFindOlder,
  words.terminalFindNewer,
  words.terminalFindClose,
  words.terminalMatches(0, 0),
  words.terminalMatches(1, 4),
  words.terminalMatches(1, 1000, more: true),
  words.terminalLeave,
  words.terminalLinesBefore(1),
  words.terminalLinesBefore(8),
  for (final to in AxisDirection.values) words.terminalArrow(to),
  words.terminalReset,
  words.terminalBigger,
  words.terminalSmaller,
  words.terminalNormalSize,
  words.terminalOpenLink('example.org'),
  words.terminalCopyLink,
  words.terminalLinkKeys(apple: true),
  words.terminalLinkKeys(apple: false),
  words.terminalLinkRefused,
  words.terminalCopyAsked(1),
  words.terminalCopyAsked(80),
  words.terminalCopyAsked(80, lines: 3),
  words.terminalAlways,
  words.terminalDont,
  words.terminalCopiesOver,
  words.terminalPasteAsked(3),
  words.terminalPasteUnasked,
  words.terminalTakesNothing,
  words.terminalNothingToPaste,
  words.terminalPasteRefused,
  words.terminalPasteLate,
  words.terminalCopyRefused,
  words.panelMenu,
  words.panelPlace,
  words.panelPlacement(null),
  for (final placement in PanelPlacement.values)
    words.panelPlacement(placement),
  words.panelFocus,
  words.panelRestore,
  words.panelClose,
];

List<String> _plot(PlotWords words) => [
  words.barsNone,
  words.barsSummary(1, 'a', 'b'),
  words.barsSummary(3, 'a', 'b'),
  words.barsMissing(1),
  words.barsMissing(2),
  words.barsSeries('a', 'b'),
  words.barsTotal('a'),
  words.barsHint,
  words.cell('r', 'c', 'v'),
  words.point('a', 'v'),
  words.between('1', '2'),
  words.missing,
  words.gridHint,
  words.nextColumn,
  words.previousColumn,
  words.nextRow,
  words.previousRow,
  words.position,
  words.rangeStart,
  words.rangeEnd,
  words.seriesHint,
];

List<String?> _signIn(SignInStrings s) => [
  s.heading,
  s.account,
  s.password,
  s.code,
  s.recoveryCode,
  s.submit,
  s.working,
  s.signedIn,
  s.signingInAs(''),
  s.signingInAs('ana'),
  s.chooseMethod,
  s.waitMessage,
  s.waitCountdown(1),
  s.waitCountdown(30),
  s.waitOver,
  s.failed,
  s.certificateNote,
  s.certificateButton,
  s.certificateRetry,
  s.passkeyButton,
  s.passkeyUnavailable,
  s.passkeyCancelled,
  s.passkeySite,
  s.showPassword,
  s.hidePassword,
  s.startAgain,
  s.proxyNote,
  s.proxyButton,
  s.negotiateNote,
  s.negotiateButton,
  s.certificateMethod,
  s.proxyMethod,
  s.negotiateMethod,
  s.passkeyMethod,
  s.loading,
  s.unreachable,
  s.retry,
  s.nothingSetUp,
  s.notUsable,
  s.timeUp,
  s.setupAllowed,
  s.setupAction,
  s.setupAdministrator,
  s.unknownReason,
  s.continuing,
  s.certificateMissing,
  for (final reason in const [
    'failed',
    'ended',
    'not_offered',
    'too_many_attempts',
    'unavailable',
    'no_certificate',
    'certificate_expired',
    'certificate_not_enrolled',
    'disabled',
    'no_ticket',
    'ticket_not_sent',
    'ticket_refused',
    'server_unproven',
    'unreadable',
    'something else',
  ])
    for (final method in [null, ...SignInMethodKind.values])
      s.refusal(reason, method),
];

/// The members a class of words declares, by its source.
Set<String> _members(String file, String name) {
  final source = File(file).readAsStringSync();
  final start = source.indexOf('class $name');
  final body = source.substring(start, source.indexOf('\n}', start));
  return {
    for (final match in RegExp(
      r'^  (?:final )?String(?: Function\([^)]*\))?\??(?: get)? (?!Function\b)(\w+)',
      multiLine: true,
    ).allMatches(body))
      if (!match[1]!.startsWith('_')) match[1]!,
  };
}

/// [key] without the plural form it ends in.
String _stem(String key) =>
    key.replaceFirst(RegExp(r'\.(none|zero|one|two|few|many|other)$'), '');

void main() {
  group("caney's words", () {
    final english = AppWords('en'), spanish = AppWords('es');

    test('say that an answer could not be read', () {
      const said = 'The server\'s answer could not be read.';
      expect(const SignInStrings().refusal('unreadable', null), said);
      expect(english.signInStrings.refusal('unreadable', null), said);
      expect(
        spanish.signInStrings.refusal('unreadable', SignInMethodKind.passkey),
        'No se pudo leer la respuesta del servidor.',
      );
    });

    test('are in English what the classes say', () {
      expect(_shell(english.shell), _shell(const ShellWords()));
      expect(_plot(english.plots), _plot(const PlotWords()));
      expect(_signIn(english.signInStrings), _signIn(const SignInStrings()));
    });

    test('cover every member of the classes', () {
      // A member added to a class needs its word, and its line in the class that reads the words.
      final read = File('lib/src/appearance/worded.dart').readAsStringSync();
      for (final (file, name) in const [
        ('lib/src/shell/shell_words.dart', 'ShellWords'),
        ('lib/src/plots/plot_words.dart', 'PlotWords'),
        ('lib/src/sign_in/model.dart', 'SignInStrings'),
      ]) {
        final members = _members(file, name);
        expect(members.length, greaterThan(10), reason: name);
        for (final member in members) {
          expect(
            read,
            matches(RegExp('(get $member\\b|\\b$member\\(|\\b$member:)')),
            reason: '$name.$member',
          );
        }
      }
    });

    test('are all there in Spanish', () {
      final en = caneyWords.strings['en']!.keys.map(_stem).toSet();
      final es = caneyWords.strings['es']!.keys.map(_stem).toSet();
      expect(es, en);
      for (final text in [
        ..._shell(spanish.shell),
        ..._plot(spanish.plots),
        ..._signIn(spanish.signInStrings).whereType<String>(),
      ]) {
        expect(text, isNot(contains('{')), reason: text);
        expect(text, isNot(startsWith('shell.')));
        expect(text, isNot(startsWith('plot.')));
        expect(text, isNot(startsWith('signin.')));
      }
    });

    test('read in Spanish', () {
      expect(spanish.shell.more, 'Más');
      expect(spanish.shell.badge(1), '1 nuevo');
      expect(spanish.shell.badge(3), '3 nuevos');
      expect(spanish.shell.terminalLinesBefore(1), '1 línea antes de esto');
      expect(spanish.signInStrings.submit, 'Entrar');
      expect(spanish.plots.missing, 'sin valor');
      expect(spanish('language.name'), 'Español');
    });

    test('say in Spanish which shortcut, and of what is hidden', () {
      expect(
        spanish.shell.shortcutTaken('Ctrl+K', 'Buscar'),
        'Ctrl+K es “Buscar”. Cambia ese atajo primero.',
      );
      expect(
        spanish.shell.shortcutKept('PageDown', 'Buscar'),
        'PageDown siempre es “Buscar”. Elige otras teclas.',
      );
      expect(spanish('shell.panelRestore'), 'Restaurar la disposición');
      // Of a feminine name as of a masculine one.
      expect(
        spanish.shell.secretHidden('Contraseña'),
        'Contraseña, valor oculto',
      );
    });

    test("give way to an app's or a look's", () {
      final words = AppWords(
        'es',
        app: const WordPack(
          strings: {
            'es': {'shell.more': 'Otras', 'signin.submit': 'Pasar'},
          },
        ),
        look: const WordPack(
          strings: {
            'es': {'shell.more': '...'},
          },
        ),
      );
      expect(words.shell.more, '...');
      expect(words.signInStrings.submit, 'Pasar');
    });

    test('are under the key itself for what nobody has', () {
      expect(AppWords('es')('app.title'), 'app.title');
    });
  });

  testWidgets('are had from the context, and English where nothing was said', (
    tester,
  ) async {
    late String found;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          found = context.words('shell.more');
          expect(AppWords.of(context).language, 'en');
          return const SizedBox();
        },
      ),
    );
    expect(found, 'More');
  });
}
