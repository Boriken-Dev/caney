import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caney/pictures.dart';
import 'package:caney/src/pictures/fetches.dart';
import 'package:caney/src/pictures/watch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_server.dart';

void main() {
  late Uint8List png;
  late FakeServer server;

  setUpAll(() async => png = await makePng(800, 400));
  setUp(() {
    server = FakeServer();
    forgetPictureFetches();
  });
  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  AppPicture picture(
    String name, {
    double side = 40,
    String host = 'a.example',
    PictureLimits limits = const PictureLimits(),
    Map<String, String>? headers,
    Key? key,
    Widget Function(BuildContext, PictureFailure)? failed,
  }) => AppPicture.address(
    'https://$host/$name',
    key: key ?? ValueKey('$host/$name/$side'),
    fetch: server.fetch,
    headers: headers,
    width: side,
    height: side,
    limits: limits,
    failed: failed,
  );

  Widget all(List<Widget> pictures) => corner(Wrap(children: pictures));

  ui.Image drawn(WidgetTester tester) =>
      tester.widget<RawImage>(find.byType(RawImage).first).image!;

  testWidgets('a fetch ends when its picture goes away', (tester) async {
    await tester.pumpWidget(all([picture('a')]));
    await tester.pump();
    expect(server.asked, ['/a']);
    await tester.pumpWidget(all([]));
    await tester.pump();
    expect(server.dropped, ['/a']);
    expect(PaintingBinding.instance.imageCache.pendingImageCount, 0);
  });

  testWidgets('one address at two sizes is one request, ended with the last', (
    tester,
  ) async {
    await tester.pumpWidget(
      all([picture('a', side: 40), picture('a', side: 400)]),
    );
    await tester.pump();
    expect(server.asked, ['/a']);
    await tester.pumpWidget(all([picture('a', side: 400)]));
    await tester.pump();
    expect(server.dropped, isEmpty);
    server.answer('/a', png);
    await settle(tester);
    expect(drawn(tester).width, greaterThan(400));
    expect(server.asked, ['/a']);
  });

  testWidgets('a fetch ends at the limit of time', (tester) async {
    PictureFailure? why;
    await tester.pumpWidget(
      all([
        picture(
          'a',
          limits: const PictureLimits(maxFetchTime: Duration(seconds: 10)),
          failed: (_, failure) {
            why = failure;
            return const SizedBox();
          },
        ),
      ]),
    );
    await tester.pump(const Duration(seconds: 9));
    expect(why, isNull);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(why?.kind, PictureFailureKind.loadFailed);
    expect(server.dropped, ['/a']);
  });

  testWidgets('six at once for one server, twelve in all', (tester) async {
    List<Widget> of(String host) => [
      for (var i = 0; i < 9; i++) picture('$host$i', host: '$host.example'),
    ];
    await tester.pumpWidget(all(of('a')));
    await tester.pump();
    expect(server.asked, hasLength(6));
    server.answer('/a0', png);
    await settle(tester);
    expect(server.asked, hasLength(7));
    await tester.pumpWidget(all([...of('a'), ...of('b'), ...of('c')]));
    await tester.pump();
    // /a0 is done: six of a are still on the way or waiting for one.
    expect(server.asked.length - 1, 12);
  });

  testWidgets('a silent server does not hold up the others', (tester) async {
    List<Widget> of(String host, int count) => [
      for (var i = 0; i < count; i++) picture('$host$i', host: '$host.example'),
    ];
    await tester.pumpWidget(all([...of('a', 7), ...of('b', 6), ...of('c', 1)]));
    await tester.pump(const Duration(seconds: 3));
    expect(server.asked, hasLength(12));
    await tester.pump(const Duration(seconds: 2));
    // Another server's picture is asked for; a seventh of one server is not.
    expect(server.asked, hasLength(13));
    expect(server.asked.last, '/c0');
  });

  testWidgets('what is on screen goes before what is near it', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);
    final blockers = [for (var i = 0; i < 6; i++) picture('held$i')];
    Widget tree({required bool more}) => corner(
      Stack(
        children: [
          Wrap(children: blockers),
          // Before the other in the tree, and below the screen.
          if (more) Positioned(top: 700, left: 0, child: picture('near')),
          if (more) Positioned(top: 300, left: 0, child: picture('shown')),
        ],
      ),
    );
    await tester.pumpWidget(tree(more: false));
    await tester.pump();
    await tester.pumpWidget(tree(more: true));
    await tester.pump();
    expect(server.asked, hasLength(6));
    server.answer('/held0', png);
    await settle(tester);
    expect(server.asked.last, '/shown');
  });

  testWidgets('one that waits and is no longer wanted is dropped', (
    tester,
  ) async {
    final held = [for (var i = 0; i < 6; i++) picture('held$i')];
    await tester.pumpWidget(all([...held, picture('waits')]));
    await tester.pump();
    await tester.pumpWidget(all(held));
    server.answer('/held0', png);
    await settle(tester);
    expect(server.asked, isNot(contains('/waits')));
  });

  testWidgets('a page that goes starts nothing that waited', (tester) async {
    await tester.pumpWidget(all([for (var i = 0; i < 9; i++) picture('p$i')]));
    await tester.pump();
    await tester.pumpWidget(all([]));
    await tester.pump();
    expect(server.asked, hasLength(6));
  });

  testWidgets('a place is free as soon as nobody wants its picture', (
    tester,
  ) async {
    await tester.pumpWidget(
      all([for (var i = 0; i < 6; i++) picture('old$i')]),
    );
    await tester.pump();
    // The app's fetch goes on, whatever it is told.
    await tester.pumpWidget(all([picture('new')]));
    await tester.pump();
    expect(server.asked.last, '/new');
  });

  testWidgets('a new key tries a failed address again', (tester) async {
    await tester.pumpWidget(all([picture('a', key: const ValueKey(1))]));
    await tester.pump();
    server.refuse('/a');
    await settle(tester);
    await tester.pumpWidget(all([picture('a', key: const ValueKey(1))]));
    await settle(tester);
    expect(server.asked, ['/a']);
    await tester.pumpWidget(all([picture('a', key: const ValueKey(2))]));
    await tester.pump();
    expect(server.asked, ['/a', '/a']);
    server.answer('/a', png);
    await settle(tester);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('the bytes a widget kept are gone with it', (tester) async {
    await tester.pumpWidget(all([picture('a')]));
    await tester.pump();
    server.answer('/a', png);
    await settle(tester);
    await tester.pumpWidget(all([]));
    // Nothing of it is left to draw, so it is asked for again.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pumpWidget(all([picture('a')]));
    await tester.pump();
    expect(server.asked, ['/a', '/a']);
  });

  testWidgets('new headers go with the next request', (tester) async {
    Widget at(String token, double side) => all([
      picture(
        'a',
        key: const ValueKey(1),
        side: side,
        headers: {'X-Token': token},
      ),
    ]);
    await tester.pumpWidget(at('old', 40));
    await tester.pump();
    server.answer('/a', png);
    await settle(tester);
    await tester.pumpWidget(at('new', 40));
    await settle(tester);
    expect(server.asked, ['/a']);
    await tester.pumpWidget(at('new', 300));
    await tester.pump();
    expect(server.headers.last, {'X-Token': 'new'});
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('all that wait are looked at by one callback a frame', (
    tester,
  ) async {
    await tester.pumpWidget(
      corner(
        SingleChildScrollView(
          child: Column(
            children: [
              const SizedBox(height: 4000),
              for (var i = 0; i < 200; i++) picture('p$i'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final frames = PictureWatch.frames;
    final walks = PictureWatch.walks;
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(PictureWatch.frames - frames, 1);
    // Far out of the view they scroll in, they are not followed to the screen.
    expect(PictureWatch.walks - walks, 0);
    expect(server.asked, isEmpty);
  });

  testWidgets('not fetched while a fling passes it by', (tester) async {
    final flinging = ValueNotifier(true);
    addTearDown(flinging.dispose);
    await tester.pumpWidget(
      corner(
        ListView(
          physics: _Deferring(flinging),
          children: [Center(child: picture('a'))],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(server.asked, isEmpty);
    expect(tester.binding.hasScheduledFrame, isTrue);
    flinging.value = false;
    await tester.pump();
    await tester.pump();
    expect(server.asked, ['/a']);
  });
}

class _Deferring extends ScrollPhysics {
  const _Deferring(this.flinging, {super.parent});

  final ValueNotifier<bool> flinging;

  @override
  _Deferring applyTo(ScrollPhysics? ancestor) =>
      _Deferring(flinging, parent: buildParent(ancestor));

  @override
  bool recommendDeferredLoading(
    double velocity,
    ScrollMetrics metrics,
    BuildContext context,
  ) => flinging.value;
}
