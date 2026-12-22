import 'package:audio_cutter/src/library/library_controller.dart';
import 'package:audio_cutter/src/library/track_search.dart';
import 'package:audio_cutter/src/native_bridge.dart';
import 'package:audio_cutter/src/player/player_controller.dart';
import 'package:audio_cutter/src/playlists/playlist_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Track song(String name, {int added = 0}) => Track(
      uri: 'content://$name',
      title: name,
      displayName: '$name.mp3',
      sizeBytes: name.hashCode,
      dateAdded: DateTime.fromMillisecondsSinceEpoch(added),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = PlaylistStore.instance;
  late PlayerController player;
  final queued = <Object?>[];
  late Playlist playlist;

  List<String> names() => [for (final e in playlist.entries) e.title];

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('audio_cutter/events'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('audio_cutter/media'),
      (call) async {
        if (call.method == 'playerEnqueue') queued.addAll([for (final t in call.arguments['items'] as List) t['title']]);
        return call.method == 'readPlaylists' ? <String, Object?>{} : null;
      },
    );
    queued.clear();
    player = PlayerController.instance..state = const PlayerState();
    await store.load();
    final songs = [song('a', added: 2), song('b', added: 3), song('c', added: 1), song('d', added: 4)];
    LibraryController.instance
      ..hasPermission = true
      ..tracks = songs;
    playlist = store.create('Test');
    store.addTracks(playlist, songs);
  });

  test('removed songs come back where they were', () {
    final undo = store.removeEntries(playlist, [3, 1]);
    expect(names(), ['a', 'c']);
    undo();
    expect(names(), ['a', 'b', 'c', 'd']);
  });

  test('undo keeps songs added since, and never duplicates one added back by hand', () {
    final undo = store.removeEntries(playlist, [0, 1]);
    store.addTracks(playlist, [song('b'), song('e')]);
    undo();
    expect(names(), ['a', 'c', 'd', 'b', 'e']);
  });

  test('sorting can be undone', () {
    final undo = store.sort(playlist, TrackSort.newest);
    expect(names(), ['d', 'b', 'a', 'c']);
    undo();
    expect(names(), ['a', 'b', 'c', 'd']);
  });

  test('sorting keeps songs that are missing from the device, at the end', () {
    LibraryController.instance.tracks = [song('b', added: 3), song('d', added: 4), song('a', added: 2)];
    store.sort(playlist, TrackSort.newest);
    expect(names(), ['d', 'b', 'a', 'c']);
  });

  test('songs added to the playlist being played join the queue, only the new ones', () {
    store.addTracks(playlist, [song('x')]);
    expect(queued, isEmpty);
    player.state = PlayerState(source: playlist.source);
    store.addTracks(playlist, [song('a'), song('y')]);
    expect(queued, ['y']);
  });

  test('moveToTop', () {
    store.moveToTop(playlist);
    expect(store.playlists!.first, playlist);
  });
}
