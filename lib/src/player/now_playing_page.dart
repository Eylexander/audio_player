import 'package:flutter/material.dart';

import '../artwork.dart';
import '../cutter/editor_page.dart';
import '../library/folders_tab.dart';
import '../library/track_tile.dart';
import '../native_bridge.dart';
import '../playlists/playlist_page.dart';
import '../playlists/playlist_store.dart';
import '../playlists/playlists_ui.dart';
import 'player_controller.dart';
import 'queue_sheet.dart';
import 'sleep_timer.dart';
import 'swipe_to_skip.dart';
import 'track_colors.dart';
import 'track_waveform.dart';

/// Slides the full player up from the bottom, like a sheet.
void openNowPlaying(BuildContext context) {
  Navigator.of(context).push(PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 380),
    reverseTransitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (_, _, _) => const NowPlayingPage(),
    transitionsBuilder: (context, animation, _, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
        CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic),
      ),
      child: child,
    ),
  ));
}

/// Full screen player in the colors of the song: cover, waveform seek bar, controls, and what plays
/// next. Swipe up for the queue, down to close.
class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key});

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  final _player = PlayerController.instance;
  final _waveforms = TrackWaveforms.instance;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_player, PlaylistStore.instance]),
      builder: (context, _) {
        final s = _player.state;
        return TrackThemed(
          uri: s.uri,
          child: Builder(builder: (context) => _buildPage(context, s)),
        );
      },
    );
  }

  /// The playlist being played, unless it was deleted meanwhile.
  Playlist? _playlist(PlaySource? source) {
    final id = source?.playlistId;
    return id == null ? null : PlaylistStore.instance.playlists?.where((p) => p.id == id).firstOrNull;
  }

  /// Closes the player on the playlist or folder the music comes from.
  void _openSource(PlaySource source) {
    final navigator = Navigator.of(context)..pop();
    String? below;
    navigator.popUntil((route) {
      below = route.settings.name;
      return true; // Only looks at the page under the player.
    });
    if (below == source.id) return;
    final playlist = _playlist(source);
    if (playlist != null) {
      openPlaylist(navigator.context, playlist);
    } else if (source.folderPath != null) {
      openFolder(navigator.context, source.folderPath!);
    }
  }

  Widget _buildPage(BuildContext context, PlayerState s) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        toolbarHeight: 64,
        leading: IconButton(
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
        ),
        centerTitle: true,
        title: _sourceTitle(context, s.source),
        actions: [
          if (s.hasItem)
            IconButton(
              tooltip: 'More',
              onPressed: () =>
                  showTrackActions(context, PlaylistStore.instance.libraryTrack(s.track), playing: true),
              icon: const Icon(Icons.more_vert_rounded),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragEnd: (d) {
          final velocity = d.primaryVelocity ?? 0;
          if (velocity > 500) Navigator.pop(context);
          if (velocity < -500 && s.hasItem) showQueueSheet(context);
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [colors.primaryContainer, colors.surface],
              stops: const [0, 0.7],
            ),
          ),
          child: SafeArea(
            child: !s.hasItem
                ? Center(child: Text('Nothing is playing', style: theme.textTheme.titleMedium))
                : LayoutBuilder(
                    builder: (context, constraints) => constraints.maxWidth > constraints.maxHeight
                        // Landscape: the cover beside the controls.
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                            child: Row(
                              children: [
                                Expanded(flex: 2, child: _cover(s)),
                                const SizedBox(width: 32),
                                Expanded(
                                  flex: 3,
                                  child: Center(child: SingleChildScrollView(child: _panel(context, s))),
                                ),
                              ],
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                            child: Column(
                              children: [
                                Expanded(child: _cover(s)),
                                const SizedBox(height: 24),
                                _panel(context, s),
                              ],
                            ),
                          ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _sourceTitle(BuildContext context, PlaySource? source) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant);
    if (source == null) return Text('Now playing', style: small);
    final playlist = _playlist(source);
    final canOpen = playlist != null || source.folderPath != null;
    return InkWell(
      onTap: canOpen ? () => _openSource(source) : null,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          children: [
            Text('Playing from', style: small),
            Text(
              playlist?.name ?? source.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(color: colors.onSurface),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cover(PlayerState s) => Center(
        // Swipe the cover sideways to skip.
        child: SwipeToSkip(
          uri: s.uri,
          index: s.index,
          hasNext: s.hasNext,
          child: LayoutBuilder(
            builder: (context, constraints) => DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 36,
                    offset: const Offset(0, 18),
                  ),
                ],
              ),
              child: Hero(
                tag: 'now-playing-art',
                child: Artwork(uri: s.uri, size: constraints.biggest.shortestSide, radius: 32),
              ),
            ),
          ),
        ),
      );

  /// Everything but the cover.
  Widget _panel(BuildContext context, PlayerState s) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final track = s.track;
    final favorite = PlaylistStore.instance.isFavorite(track);
    // Untagged files have no artist, and Android gives them their folder ("Download") as an album.
    final byline = s.artist == null ? '' : [s.artist!, if (s.album != null) s.album!].join(' · ');
    final sleep = sleepTimerLabel(s);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.title ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(color: colors.onSurface),
                  ),
                  if (byline.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      byline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: favorite ? 'Remove from favorites' : 'Add to favorites',
              onPressed: () => toggleFavorite(context, track),
              iconSize: 28,
              icon: Icon(favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded),
              color: favorite ? colors.primary : colors.onSurfaceVariant,
            ),
          ],
        ),
        const SizedBox(height: 16),
        ValueListenableBuilder(
          valueListenable: _waveforms.levels,
          builder: (context, levels, _) => WaveformSeekBar(
            levels: levels,
            positionMs: s.positionMs,
            durationMs: s.durationMs ?? 0,
            onSeek: _player.seek,
          ),
        ),
        const SizedBox(height: 8),
        _Controls(state: s),
        const SizedBox(height: 12),
        Row(
          children: [
            _Tool(
              icon: sleep == null ? Icons.bedtime_outlined : Icons.bedtime_rounded,
              label: sleep ?? 'Sleep timer',
              active: sleep != null,
              onTap: () => showSleepTimerSheet(context),
            ),
            _Tool(
              icon: Icons.playlist_add_rounded,
              label: 'Add to playlist',
              onTap: () => showAddToPlaylistSheet(context, [PlaylistStore.instance.libraryTrack(track)]),
            ),
            _Tool(
              icon: Icons.content_cut_rounded,
              label: 'Cut',
              onTap: () => openEditor(context, track.uri),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _UpNext(state: s),
      ],
    );
  }
}

/// A labeled action under the controls.
class _Tool extends StatelessWidget {
  const _Tool({required this.icon, required this.label, required this.onTap, this.active = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = active ? colors.primary : colors.onSurfaceVariant;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Icon(icon, color: color),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The next song, at the bottom of the player: tap it (or swipe up) for the whole queue.
class _UpNext extends StatelessWidget {
  const _UpNext({required this.state});

  final PlayerState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final s = state;
    final small = theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant);
    // Always two lines: the cover takes the space that's left, so a card that changes height would
    // move the whole screen.
    final (caption, title) = switch (s) {
      PlayerState(repeat: PlayerRepeat.one) ||
      PlayerState(repeat: PlayerRepeat.all, nextTitle: null) =>
        ('Repeating this song', s.title ?? ''),
      PlayerState(:final nextTitle?) => ('Up next', nextTitle),
      _ => ('Up next', 'Nothing, this is the last song'),
    };
    return Semantics(
      button: true,
      hint: 'Opens the queue',
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showQueueSheet(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                Icon(Icons.queue_music_rounded, color: colors.onSurfaceVariant),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(caption, maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text('${s.index + 1} of ${s.count}', style: small),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.state});

  final PlayerState state;

  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance;
    final s = state;
    final colors = Theme.of(context).colorScheme;

    Widget toggle({
      required String tooltip,
      required bool active,
      required IconData icon,
      required VoidCallback onPressed,
    }) =>
        active
            ? IconButton.filledTonal(tooltip: tooltip, onPressed: onPressed, icon: Icon(icon))
            : IconButton(tooltip: tooltip, onPressed: onPressed, icon: Icon(icon), color: colors.onSurfaceVariant);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        toggle(
          tooltip: s.shuffle ? 'Shuffle: on' : 'Shuffle: off',
          active: s.shuffle,
          icon: Icons.shuffle_rounded,
          onPressed: player.toggleShuffle,
        ),
        IconButton(
          tooltip: 'Previous',
          onPressed: player.previous,
          iconSize: 42,
          color: colors.onSurface,
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        // A circle while paused, a rounded square while playing.
        TweenAnimationBuilder<double>(
          tween: Tween(end: s.isPlaying ? 24 : 40),
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutBack,
          builder: (context, radius, child) => SizedBox.square(
            dimension: 80,
            child: FilledButton(
              onPressed: player.togglePlay,
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
              ),
              child: child,
            ),
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
            child: Icon(
              s.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              key: ValueKey(s.isPlaying),
              size: 42,
              semanticLabel: s.isPlaying ? 'Pause' : 'Play',
            ),
          ),
        ),
        IconButton(
          tooltip: 'Next',
          onPressed: s.hasNext ? player.next : null,
          iconSize: 42,
          color: colors.onSurface,
          icon: const Icon(Icons.skip_next_rounded),
        ),
        toggle(
          tooltip: switch (s.repeat) {
            PlayerRepeat.off => 'Repeat: off',
            PlayerRepeat.all => 'Repeat: all',
            PlayerRepeat.one => 'Repeat: this song',
          },
          active: s.repeat != PlayerRepeat.off,
          icon: s.repeat == PlayerRepeat.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
          onPressed: player.cycleRepeat,
        ),
      ],
    );
  }
}
