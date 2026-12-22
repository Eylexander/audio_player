import 'package:flutter/material.dart';

import '../artwork.dart';
import '../native_bridge.dart';
import 'now_playing_page.dart';
import 'player_controller.dart';
import 'swipe_to_skip.dart';
import 'track_colors.dart';

/// Floating card at the bottom of the screens while something is loaded in the player, in the
/// colors of the song. Tap or swipe up to open the full player, swipe sideways to skip.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, this.safeArea = true});

  /// False when something below (the navigation bar) already keeps clear of the system bar.
  final bool safeArea;

  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final s = player.state;
        final Widget child = s.hasItem
            ? Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                child: TrackThemed(uri: s.uri, child: _MiniPlayerCard(state: s)),
              )
            : const SizedBox(width: double.infinity);
        if (!safeArea) return child;
        // The list scrolls behind: fade it out, or its text runs into the system's buttons. The
        // system bar's height is reserved even without a song, so pages can scroll clear of it.
        final surface = Theme.of(context).colorScheme.surface;
        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [surface.withValues(alpha: 0), surface],
                      stops: const [0, 0.65],
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(top: false, child: child),
          ],
        );
      },
    );
  }
}

class _MiniPlayerCard extends StatelessWidget {
  const _MiniPlayerCard({required this.state});

  final PlayerState state;

  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance;
    final s = state;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final duration = s.durationMs ?? 0;
    final progress = duration > 0 ? (s.positionMs / duration).clamp(0.0, 1.0) : 0.0;
    final foreground = colors.onPrimaryContainer;

    return GestureDetector(
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < -300) openNowPlaying(context);
      },
      child: Material(
        color: colors.primaryContainer,
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openNowPlaying(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
            child: Row(
              children: [
                // The song (cover and names) slides when swiped; the buttons stay put.
                Expanded(
                  child: SwipeToSkip(
                    uri: s.uri,
                    index: s.index,
                    hasNext: s.hasNext,
                    child: Row(
                      children: [
                        Hero(tag: 'now-playing-art', child: Artwork(uri: s.uri, size: 48, radius: 14)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                s.title ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(color: foreground),
                              ),
                              if (s.artist ?? s.source?.name case final String byline)
                                Text(
                                  byline,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: foreground.withValues(alpha: 0.75)),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox.square(
                  dimension: 48,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.square(
                        dimension: 40,
                        child: CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 2.5,
                          strokeCap: StrokeCap.round,
                          color: foreground,
                          backgroundColor: foreground.withValues(alpha: 0.16),
                        ),
                      ),
                      IconButton(
                        tooltip: s.isPlaying ? 'Pause' : 'Play',
                        onPressed: player.togglePlay,
                        color: foreground,
                        icon: Icon(s.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Next',
                  color: foreground,
                  onPressed: s.hasNext ? player.next : null,
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
