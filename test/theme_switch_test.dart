import 'package:audio_cutter/main.dart';
import 'package:audio_cutter/src/library/library_controller.dart';
import 'package:audio_cutter/src/native_bridge.dart';
import 'package:audio_cutter/src/player/player_controller.dart';
import 'package:audio_cutter/src/playlists/playlist_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The system can turn dark mode on at any time (at sunset, for example), with the app open.
void main() {
  testWidgets('switching to dark mode with playlists and a song on screen', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockStreamHandler(
      const EventChannel('audio_cutter/events'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('audio_cutter/media'),
      (call) async => switch (call.method) {
        'readPlaylists' || 'getPrefs' => <String, Object?>{},
        'hasLibraryPermission' => true,
        'queryTracks' || 'library' => <Object?>[],
        _ => null,
      },
    );
    final songs = [
      for (final name in ['a', 'b', 'c', 'd', 'e'])
        Track(uri: 'content://$name', title: name, displayName: '$name.mp3', sizeBytes: 1),
    ];
    final store = PlaylistStore.instance;
    await store.load();
    LibraryController.instance
      ..hasPermission = true
      ..tracks = songs;
    store
      ..addTracks(store.create('One'), songs)
      ..addTracks(store.create('Two'), songs.sublist(0, 1));
    PlayerController.instance.state = const PlayerState(count: 1, uri: 'content://a', title: 'a');

    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(const AudioCutterApp());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('One'), findsWidgets);

    for (final brightness in [Brightness.dark, Brightness.light, Brightness.dark]) {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      }
      expect(Theme.of(tester.element(find.text('One').first)).brightness, brightness);
    }
  });
}
