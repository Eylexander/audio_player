import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'formatting.dart';

/// An audio file from the device's library (or one of the app's cuts).
class Track {
  const Track({
    required this.uri,
    required this.title,
    this.artist,
    this.album,
    this.albumId = 0,
    this.durationMs = 0,
    this.trackNumber = 0,
    this.sizeBytes = 0,
    this.dateAdded,
    this.displayName = '',
    this.folder = '',
  });

  factory Track.fromMap(Map<Object?, Object?> m) => Track(
        uri: m['uri'] as String,
        title: m['title'] as String,
        artist: m['artist'] as String?,
        album: m['album'] as String?,
        albumId: m['albumId'] as int? ?? 0,
        durationMs: m['durationMs'] as int? ?? 0,
        trackNumber: m['trackNumber'] as int? ?? 0,
        sizeBytes: m['sizeBytes'] as int? ?? 0,
        dateAdded: m['dateAddedMs'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['dateAddedMs'] as int),
        displayName: m['displayName'] as String? ?? '',
        folder: m['folder'] as String? ?? '',
      );

  final String uri;
  final String title;
  final String? artist;
  final String? album;
  final int albumId;
  final int durationMs;

  /// MediaStore track number: disc * 1000 + track.
  final int trackNumber;
  final int sizeBytes;
  final DateTime? dateAdded;
  final String displayName;

  /// Relative folder, e.g. "Music/Daft Punk".
  final String folder;

  /// "Artist · 3:25". Downloads often have no artist: only the length then, not "Unknown artist".
  String get details => [if (artist != null) artist!, if (durationMs > 0) formatShort(durationMs)].join(' · ');

  Map<String, Object?> toPlayerMap() => {'uri': uri, 'title': title, 'artist': artist, 'album': album, 'albumId': albumId};
}

/// Basic facts about a file opened in the editor.
class MediaInfo {
  const MediaInfo({
    required this.uri,
    required this.name,
    required this.sizeBytes,
    required this.durationMs,
    required this.hasVideo,
    required this.hasAudio,
    required this.outputExtension,
    required this.copiesOriginal,
  });

  final String uri;
  final String name;
  final int? sizeBytes;
  final int durationMs;
  final bool hasVideo;
  final bool hasAudio;

  /// Extension of the saved cut: "m4a", "mp3", "ogg" or "flac".
  final String outputExtension;

  /// True when the original audio frames are copied (no re-encoding), false when it is stored as lossless FLAC.
  final bool copiesOriginal;
}

class SavedFile {
  const SavedFile(this.uri, this.name);

  final String uri;
  final String name;
}

class Incoming {
  const Incoming({required this.play, required this.uri});

  /// True for "Open with" (play it), false for "Share" (open it in the cutter).
  final bool play;
  final String uri;
}

/// Where songs are played from: a playlist, a folder... Shown while they play, and used to tell
/// which playlist is the one playing.
class PlaySource {
  const PlaySource(this.id, this.name);

  PlaySource.playlist(String id, String name) : this('$_playlist$id', name);

  PlaySource.folder(String path, String name) : this('$_folder$path', name);

  static const _playlist = 'playlist:';
  static const _folder = 'folder:';

  final String id;
  final String name;

  String? get playlistId => id.startsWith(_playlist) ? id.substring(_playlist.length) : null;
  String? get folderPath => id.startsWith(_folder) ? id.substring(_folder.length) : null;

  // The name can change (a renamed playlist): it's still the same place.
  @override
  bool operator ==(Object other) => other is PlaySource && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class PlayerState {
  const PlayerState({
    this.uri,
    this.title,
    this.artist,
    this.album,
    this.albumId = 0,
    this.index = 0,
    this.count = 0,
    this.isPlaying = false,
    this.buffering = false,
    this.positionMs = 0,
    this.durationMs,
    this.shuffle = false,
    this.repeat = PlayerRepeat.off,
    this.hasNext = false,
    this.nextTitle,
    this.source,
    this.sleepAt,
    this.sleepAtTrackEnd = false,
  });

  factory PlayerState.fromMap(Map<Object?, Object?> m) => PlayerState(
        uri: m['uri'] as String?,
        title: m['title'] as String?,
        artist: m['artist'] as String?,
        album: m['album'] as String?,
        albumId: m['albumId'] as int? ?? 0,
        index: m['index'] as int? ?? 0,
        count: m['count'] as int? ?? 0,
        isPlaying: m['isPlaying'] as bool? ?? false,
        buffering: m['buffering'] as bool? ?? false,
        positionMs: m['positionMs'] as int? ?? 0,
        durationMs: m['durationMs'] as int?,
        shuffle: m['shuffle'] as bool? ?? false,
        repeat: PlayerRepeat.values[(m['repeat'] as int? ?? 0).clamp(0, 2)],
        hasNext: m['hasNext'] as bool? ?? false,
        nextTitle: m['nextTitle'] as String?,
        source: switch ((m['sourceId'], m['sourceName'])) {
          (final String id, final String name) => PlaySource(id, name),
          _ => null,
        },
        sleepAt: m['sleepAtMs'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['sleepAtMs'] as int),
        sleepAtTrackEnd: m['sleepAtTrackEnd'] as bool? ?? false,
      );

  final String? uri;
  final String? title;
  final String? artist;
  final String? album;
  final int albumId;
  final int index;
  final int count;
  final bool isPlaying;
  final bool buffering;
  final int positionMs;
  final int? durationMs;
  final bool shuffle;
  final PlayerRepeat repeat;

  /// Something plays after this song (always true when the queue repeats).
  final bool hasNext;
  final String? nextTitle;

  /// Null for songs added to the queue one by one, and for files opened from other apps.
  final PlaySource? source;

  /// When the sleep timer stops the music.
  final DateTime? sleepAt;
  final bool sleepAtTrackEnd;

  bool get hasItem => uri != null;
  bool get sleepTimerOn => sleepAt != null || sleepAtTrackEnd;

  /// The song as a [Track], without what only the library knows (file name, size, folder).
  Track get track => Track(
        uri: uri!,
        title: title ?? '',
        artist: artist,
        album: album,
        albumId: albumId,
        durationMs: durationMs ?? 0,
      );
}

/// Same order as Media3's `Player.REPEAT_MODE_*` constants.
enum PlayerRepeat { off, one, all }

/// Events pushed by the Android side.
sealed class NativeEvent {
  const NativeEvent();

  static NativeEvent? parse(Object? raw) {
    if (raw is! Map) return null;
    return switch (raw['type']) {
      'incoming' => const IncomingEvent(),
      'player' => PlayerEvent(PlayerState.fromMap(raw)),
      'playerError' => PlayerErrorEvent(raw['title'] as String? ?? ''),
      'waveform' => WaveformEvent(raw['token'] as int, raw['levels'] as Float64List),
      'waveformDone' => WaveformDoneEvent(raw['token'] as int),
      'cutProgress' => CutProgressEvent(raw['progress'] as int),
      'preview' => PreviewPositionEvent(raw['positionMs'] as int),
      'previewEnded' => const PreviewEndedEvent(),
      _ => null,
    };
  }
}

class IncomingEvent extends NativeEvent {
  const IncomingEvent();
}

class PlayerEvent extends NativeEvent {
  const PlayerEvent(this.state);

  final PlayerState state;
}

/// A song that couldn't be played (deleted, unreadable). The player went on to the next one.
class PlayerErrorEvent extends NativeEvent {
  const PlayerErrorEvent(this.title);

  final String title;
}

class WaveformEvent extends NativeEvent {
  const WaveformEvent(this.token, this.levels);

  final int token;
  final Float64List levels;
}

class WaveformDoneEvent extends NativeEvent {
  const WaveformDoneEvent(this.token);

  final int token;
}

class CutProgressEvent extends NativeEvent {
  const CutProgressEvent(this.progress);

  /// 0-100.
  final int progress;
}

class PreviewPositionEvent extends NativeEvent {
  const PreviewPositionEvent(this.positionMs);

  final int positionMs;
}

class PreviewEndedEvent extends NativeEvent {
  const PreviewEndedEvent();
}

/// Thin wrapper over the platform channels implemented in `MediaBridge.kt` and `PlayerBridge.kt`.
class NativeBridge {
  NativeBridge._();

  static const _methods = MethodChannel('audio_cutter/media');
  static const _events = EventChannel('audio_cutter/events');

  static final Stream<NativeEvent> events = _events
      .receiveBroadcastStream()
      .map(NativeEvent.parse)
      .where((e) => e != null)
      .cast<NativeEvent>()
      .asBroadcastStream();

  // Files and library

  /// Opens the system file picker. Returns a content uri, or null if the user backed out.
  static Future<String?> pickFile({required bool video}) =>
      _methods.invokeMethod<String>('pickFile', {'kind': video ? 'video' : 'audio'});

  /// Opens the system file picker on playlist files (.m3u).
  static Future<String?> pickPlaylistFile() => _methods.invokeMethod<String>('pickFile', {'kind': 'playlist'});

  /// Reads a small text file picked by the user. Returns its name and content.
  static Future<({String? name, String text})> readTextFile(String uri) async {
    final map = (await _methods.invokeMapMethod<String, Object?>('readTextFile', {'uri': uri}))!;
    return (name: map['name'] as String?, text: map['text'] as String? ?? '');
  }

  /// The saved playlists as JSON, and the previous version kept as a backup (null when absent).
  static Future<({String? main, String? backup})> readPlaylists() async {
    final map = (await _methods.invokeMapMethod<String, Object?>('readPlaylists'))!;
    return (main: map['main'] as String?, backup: map['backup'] as String?);
  }

  static Future<void> writePlaylists(String json) => _methods.invokeMethod('writePlaylists', {'json': json});

  /// A file another app shared with us or asked us to open, if any (consumed on read).
  static Future<Incoming?> takeIncoming() async {
    final map = await _methods.invokeMapMethod<String, Object?>('takeIncoming');
    if (map == null) return null;
    return Incoming(play: map['action'] == 'play', uri: map['uri'] as String);
  }

  /// The app's settings, saved natively in SharedPreferences.
  static Future<Map<String, String>> prefs() async =>
      await _methods.invokeMapMethod<String, String>('getPrefs') ?? const {};

  /// Saving "theme" also tells Android 12+ which night mode to use for the splash screen.
  static Future<void> setPref(String key, String value) => _methods.invokeMethod('setPref', {'key': key, 'value': value});

  /// The Material You accent color on Android 12+, null on older versions.
  static Future<int?> accentColor() => _methods.invokeMethod<int>('accentColor');

  static Future<bool> hasLibraryPermission() async => await _methods.invokeMethod<bool>('hasLibraryPermission') ?? false;

  static Future<bool> requestLibraryPermission() async =>
      await _methods.invokeMethod<bool>('requestLibraryPermission') ?? false;

  /// Whether the app has "Media management" access (moves files without asking each time). Null
  /// on Android 10 and 11, which don't have it.
  static Future<bool?> canManageMedia() => _methods.invokeMethod<bool>('canManageMedia');

  /// Opens the system screen granting "Media management". Returns whether it's granted afterwards.
  static Future<bool> requestManageMedia() async => await _methods.invokeMethod<bool>('requestManageMedia') ?? false;

  static Future<void> openAppSettings() => _methods.invokeMethod('openAppSettings');

  /// The installed version name (from the release tag) and build number.
  static Future<({String name, int code})> appInfo() async {
    final map = await _methods.invokeMapMethod<String, Object?>('appInfo') ?? const {};
    return (name: map['versionName'] as String? ?? '?', code: (map['versionCode'] as num?)?.toInt() ?? 0);
  }

  /// Opens [url] in the browser. False when no app can open it.
  static Future<bool> openUrl(String url) async =>
      await _methods.invokeMethod<bool>('openUrl', {'url': url}) ?? false;

  static Future<List<Track>> listTracks() => _tracks('listTracks');

  /// The cuts saved by the app, newest first.
  static Future<List<Track>> listSaved() => _tracks('listSaved');

  static Future<List<Track>> _tracks(String method) async {
    final list = await _methods.invokeListMethod<Map<Object?, Object?>>(method) ?? const [];
    return [for (final m in list) Track.fromMap(m)];
  }

  /// Embedded cover art as JPEG bytes, or null when the file has none.
  static Future<Uint8List?> artwork(String uri, int sizePx) =>
      _methods.invokeMethod<Uint8List>('artwork', {'uri': uri, 'size': sizePx});

  /// Returns false when the user declined the system confirmation.
  static Future<bool> deleteFile(String uri) async => await _methods.invokeMethod<bool>('deleteFile', {'uri': uri}) ?? false;

  static Future<void> shareFile(String uri) => _methods.invokeMethod('shareFile', {'uri': uri});

  /// Copies songs into a folder such as "Music/Playlists/Road trip", skipping those already there.
  /// Returns how many were copied.
  static Future<int> copyToFolder(List<String> uris, String folder) async =>
      await _methods.invokeMethod<int>('copyToFolder', {'uris': uris, 'folder': folder}) ?? 0;

  /// Moves songs into a folder. Android asks the user first for the files the app didn't create.
  /// Returns how many moved, or -1 if the user declined.
  static Future<int> moveToFolder(List<String> uris, String folder) async =>
      await _methods.invokeMethod<int>('moveToFolder', {'uris': uris, 'folder': folder}) ?? 0;

  /// Moves a folder's files to another folder. Songs the user moved there need their permission
  /// again; the app's own copies always move.
  static Future<int> renameFolder(String from, String to) async =>
      await _methods.invokeMethod<int>('renameFolder', {'from': from, 'to': to}) ?? 0;

  /// Deletes a file the app created in [folder]. Returns false if it wasn't there or isn't the app's.
  static Future<bool> deleteFromFolder(String folder, String name) async =>
      await _methods.invokeMethod<bool>('deleteFromFolder', {'folder': folder, 'name': name}) ?? false;

  // Cutter

  static Future<MediaInfo> probe(String uri) async {
    final map = (await _methods.invokeMapMethod<String, Object?>('probe', {'uri': uri}))!;
    return MediaInfo(
      uri: uri,
      name: map['name'] as String,
      sizeBytes: map['sizeBytes'] as int?,
      durationMs: map['durationMs'] as int,
      hasVideo: map['hasVideo'] as bool,
      hasAudio: map['hasAudio'] as bool,
      outputExtension: map['outputExtension'] as String,
      copiesOriginal: map['copiesOriginal'] as bool,
    );
  }

  /// Decodes [uri] into loudness levels, pushed as [WaveformEvent]s. Each [slot] ("editor" or
  /// "player") runs one job at a time: starting a new one cancels the previous one in that slot.
  static Future<void> startWaveform(
    String uri, {
    required int durationMs,
    required int token,
    int buckets = 1000,
    String slot = 'editor',
  }) =>
      _methods.invokeMethod('startWaveform', {
        'uri': uri,
        'durationMs': durationMs,
        'token': token,
        'buckets': buckets,
        'slot': slot,
      });

  static Future<void> cancelWaveform({String slot = 'editor'}) => _methods.invokeMethod('cancelWaveform', {'slot': slot});

  /// Saves [startMs]..[endMs] of [uri] to Music/AudioCutter as "[name].ext". Throws a
  /// [PlatformException] on failure (code `cancelled`, `cut_failed` or `busy`).
  static Future<SavedFile> cut({
    required String uri,
    required int startMs,
    required int endMs,
    required String name,
  }) async {
    final map = (await _methods.invokeMapMethod<String, Object?>('cut', {
      'uri': uri,
      'startMs': startMs,
      'endMs': endMs,
      'name': name,
    }))!;
    return SavedFile(map['uri'] as String, map['name'] as String);
  }

  static Future<void> cancelCut() => _methods.invokeMethod('cancelCut');

  static Future<void> previewPrepare(String uri) => _methods.invokeMethod('previewPrepare', {'uri': uri});

  static Future<void> previewStart(String uri, int startMs, int endMs) =>
      _methods.invokeMethod('previewStart', {'uri': uri, 'startMs': startMs, 'endMs': endMs});

  static Future<void> previewSetEnd(int endMs) => _methods.invokeMethod('previewSetEnd', {'endMs': endMs});

  static Future<void> previewStop() => _methods.invokeMethod('previewStop');

  static Future<void> previewRelease() => _methods.invokeMethod('previewRelease');

  // Music player

  /// [shuffle] null keeps the current mode. When shuffling, the song at [index] still comes first.
  static Future<void> play(List<Track> tracks, {int index = 0, bool? shuffle, PlaySource? source}) =>
      _methods.invokeMethod('playerPlay', {
        'items': [for (final t in tracks) t.toPlayerMap()],
        'index': index,
        'shuffle': shuffle,
        'sourceId': source?.id,
        'sourceName': source?.name,
      });

  static Future<void> togglePlay() => _methods.invokeMethod('playerToggle');

  static Future<void> next() => _methods.invokeMethod('playerNext');

  static Future<void> previous() => _methods.invokeMethod('playerPrevious');

  static Future<void> seek(int positionMs) => _methods.invokeMethod('playerSeek', {'positionMs': positionMs});

  static Future<void> skipTo(int index) => _methods.invokeMethod('playerSkipTo', {'index': index});

  static Future<void> setShuffle(bool enabled) => _methods.invokeMethod('playerSetShuffle', {'enabled': enabled});

  static Future<void> setRepeat(PlayerRepeat mode) => _methods.invokeMethod('playerSetRepeat', {'mode': mode.index});

  /// Adds songs to the queue: right after the current one ([next]), or at the end.
  static Future<void> enqueue(List<Track> tracks, {bool next = false, PlaySource? source}) =>
      _methods.invokeMethod('playerEnqueue', {
        'items': [for (final t in tracks) t.toPlayerMap()],
        'next': next,
        'sourceId': source?.id,
        'sourceName': source?.name,
      });

  /// The queue in the order it plays, shuffled or not.
  static Future<List<Track>> queue() => _tracks('playerQueue');

  static Future<void> removeFromQueue(int index) => _methods.invokeMethod('playerRemove', {'index': index});

  static Future<void> moveInQueue(int from, int to) => _methods.invokeMethod('playerMove', {'from': from, 'to': to});

  /// Stops the music in [minutes], or at the end of the song. Neither turns the timer off.
  static Future<void> setSleepTimer({int? minutes, bool trackEnd = false}) =>
      _methods.invokeMethod('playerSleep', {'minutes': minutes, 'trackEnd': trackEnd});

  /// Asks the player to send its current state again.
  static Future<void> refreshPlayer() => _methods.invokeMethod('playerRefresh');
}
