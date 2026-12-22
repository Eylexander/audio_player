import 'package:audio_cutter/src/artwork.dart';
import 'package:audio_cutter/src/native_bridge.dart';
import 'package:audio_cutter/src/player/now_playing_page.dart';
import 'package:audio_cutter/src/player/player_controller.dart';
import 'package:audio_cutter/src/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The cover fills what the controls leave, so a card that changes height moves the whole screen.
void main() {
  // The default test font is much wider than the app's, so texts would wrap where they don't.
  setUpAll(() async {
    final font = FontLoader(AppTheme.font);
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      font.addFont(rootBundle.load('assets/fonts/Manrope-$weight.ttf'));
    }
    await font.load();
  });

  for (final textScale in [1.0, 1.5]) {
    testWidgets('changing the repeat mode moves nothing (text at $textScale)', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockStreamHandler(
        const EventChannel('audio_cutter/events'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      messenger.setMockMethodCallHandler(const MethodChannel('audio_cutter/media'), (_) async => null);
      tester.view
        ..physicalSize = const Size(1080, 2400)
        ..devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      final player = PlayerController.instance;
      Future<void> show(PlayerRepeat repeat, String? nextTitle) async {
        player.state = PlayerState(
          uri: 'content://a',
          title: 'a',
          count: 2,
          durationMs: 60000,
          repeat: repeat,
          nextTitle: nextTitle,
        );
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        player.notifyListeners();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      final scheme = ColorScheme.fromSeed(seedColor: Colors.indigo);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(scheme, covers: CoverPalette.forSeed(Colors.indigo, Brightness.light)),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const NowPlayingPage(),
      ));

      await show(PlayerRepeat.off, 'b');
      final cover = tester.getRect(find.byType(Artwork).first);
      final next = tester.getRect(find.byTooltip('Next'));
      for (final (repeat, nextTitle) in [
        (PlayerRepeat.all, 'b'),
        (PlayerRepeat.one, 'b'),
        (PlayerRepeat.one, null),
        (PlayerRepeat.off, null),
        (PlayerRepeat.all, null),
      ]) {
        await show(repeat, nextTitle);
        expect(tester.getRect(find.byType(Artwork).first), cover, reason: '$repeat, next: $nextTitle');
        expect(tester.getRect(find.byTooltip('Next')), next, reason: '$repeat, next: $nextTitle');
      }
    });
  }
}
