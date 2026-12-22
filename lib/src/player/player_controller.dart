import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../native_bridge.dart';

/// Mirrors the state of the background player for the UI.
class PlayerController extends ChangeNotifier {
  PlayerController._() {
    _events = NativeBridge.events.listen((event) {
      if (event is PlayerEvent) {
        state = event.state;
        currentUri.value = state.uri;
        isPlaying.value = state.isPlaying;
        source.value = state.source;
        notifyListeners();
      }
    });
    NativeBridge.refreshPlayer();
  }

  static final instance = PlayerController._();

  late final StreamSubscription<NativeEvent> _events;
  PlayerState state = const PlayerState();

  /// Narrower than listening to the controller, which also notifies on every position update:
  /// rows only need to know which song is current and whether it plays.
  final currentUri = ValueNotifier<String?>(null);
  final isPlaying = ValueNotifier<bool>(false);
  final source = ValueNotifier<PlaySource?>(null);

  /// Plays [tracks] in order.
  Future<void> playAll(List<Track> tracks, {PlaySource? source}) =>
      NativeBridge.play(tracks, shuffle: false, source: source);

  /// Plays [tracks] from the one the user tapped, and keeps shuffling if shuffle is on. Tapping the
  /// song that's already playing from there pauses or resumes it instead of starting it over.
  Future<void> playFrom(List<Track> tracks, int index, {PlaySource? source}) {
    if (state.uri == tracks[index].uri && state.source == source) return togglePlay();
    return NativeBridge.play(tracks, index: index, source: source);
  }

  Future<void> shuffleAll(List<Track> tracks, {PlaySource? source}) {
    if (tracks.isEmpty) return Future.value();
    return NativeBridge.play(tracks, index: math.Random().nextInt(tracks.length), shuffle: true, source: source);
  }

  Future<void> togglePlay() => NativeBridge.togglePlay();

  Future<void> next() => NativeBridge.next();

  Future<void> previous() => NativeBridge.previous();

  Future<void> seek(int positionMs) => NativeBridge.seek(positionMs);

  Future<void> toggleShuffle() => NativeBridge.setShuffle(!state.shuffle);

  /// Off -> all -> one -> off, like most players.
  Future<void> cycleRepeat() => NativeBridge.setRepeat(switch (state.repeat) {
        PlayerRepeat.off => PlayerRepeat.all,
        PlayerRepeat.all => PlayerRepeat.one,
        PlayerRepeat.one => PlayerRepeat.off,
      });

  @override
  void dispose() {
    _events.cancel();
    currentUri.dispose();
    isPlaying.dispose();
    source.dispose();
    super.dispose();
  }
}
