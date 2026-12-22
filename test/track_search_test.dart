import 'package:audio_cutter/src/library/track_search.dart';
import 'package:audio_cutter/src/native_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

Track track(String title, {String? artist, String file = '', int added = 0, int duration = 0}) => Track(
      uri: title,
      title: title,
      artist: artist,
      displayName: file,
      durationMs: duration,
      dateAdded: DateTime.fromMillisecondsSinceEpoch(added),
    );

List<String> titles(List<Track> tracks) => [for (final t in tracks) t.title];

void main() {
  test('foldText drops case and accents', () {
    expect(foldText('Beyoncé'), 'beyonce');
    expect(foldText('Cafe\u0301 Œuvre'), 'cafe oeuvre');
    expect(foldText('東京 Straße'), '東京 strasse');
  });

  test('searchTracks ignores accents, both ways', () {
    final tracks = [track('Déjà vu'), track('Deja vu live')];
    expect(titles(searchTracks(tracks, 'deja')), ['Déjà vu', 'Deja vu live']);
    expect(titles(searchTracks(tracks, 'DÉJÀ')), ['Déjà vu', 'Deja vu live']);
  });

  test('searchTracks finds words in any order, across title and artist', () {
    final tracks = [track('One More Time', artist: 'Daft Punk'), track('Time', artist: 'Pink Floyd')];
    expect(titles(searchTracks(tracks, 'time daft')), ['One More Time']);
    expect(searchTracks(tracks, 'time nirvana'), isEmpty);
  });

  test('searchTracks puts the best title matches first', () {
    final tracks = [
      track('Other', artist: 'Time Band'),
      track('Sometimes'),
      track('Big Time'),
      track('Time'),
    ];
    expect(titles(searchTracks(tracks, 'time')), ['Time', 'Big Time', 'Sometimes', 'Other']);
  });

  test('searchTracks matches file names and returns everything for an empty query', () {
    final tracks = [track('Track 1', file: 'summer_mix.mp3')];
    expect(titles(searchTracks(tracks, 'summer')), ['Track 1']);
    expect(searchTracks(tracks, '  '), tracks);
  });

  test('TrackSort', () {
    final tracks = [
      track('b', artist: 'Zed', added: 1, duration: 5),
      track('É', added: 3, duration: 9),
      track('a', artist: 'abba', added: 2, duration: 1),
    ];
    expect(titles(TrackSort.title.apply(tracks)), ['a', 'b', 'É']);
    expect(titles(TrackSort.artist.apply(tracks)), ['a', 'b', 'É']);
    expect(titles(TrackSort.newest.apply(tracks)), ['É', 'a', 'b']);
    expect(titles(TrackSort.oldest.apply(tracks)), ['b', 'a', 'É']);
    expect(titles(TrackSort.longest.apply(tracks)), ['É', 'b', 'a']);
  });
}
