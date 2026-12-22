import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../artwork.dart';
import '../cutter/editor_page.dart';
import '../formatting.dart';
import '../native_bridge.dart';
import '../player/player_controller.dart';
import '../playlists/playlist_store.dart';
import '../playlists/playlists_ui.dart';
import '../ui/common.dart';
import '../ui/playing_bars.dart';
import 'library_controller.dart';
import 'track_search.dart';

enum _TrackAction { playNext, addToQueue, favorite, addToPlaylist, removeFromPlaylist, select, cover, cut, share, delete }

/// A song row: tap plays it, swipe it right to add it to the queue, the "more" button opens its
/// actions. The song that's playing is
/// marked with bouncing bars over its cover.
class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.onLongPress,
    this.selected,
    this.subtitle,
    this.badge,
    this.onRemoveFromPlaylist,
    this.onSelect,
  });

  final Track track;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Non-null while the list is in selection mode: shows a checkbox instead of the "more" button.
  final bool? selected;

  final String? subtitle;

  /// Short label before the subtitle, e.g. the file format.
  final String? badge;

  /// Set inside a playlist: adds "Remove from playlist" to the actions.
  final VoidCallback? onRemoveFromPlaylist;

  /// Set where several songs can be selected: adds "Select" to the actions.
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance;
    final colors = Theme.of(context).colorScheme;
    final tile = ListenableBuilder(
      listenable: Listenable.merge([player.currentUri, player.isPlaying]),
      builder: (context, _) {
        final current = player.currentUri.value == track.uri;
        return ListTile(
          contentPadding: const EdgeInsets.only(left: 16, right: 4),
          leading: SizedBox.square(
            dimension: 52,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Artwork(uri: track.uri, size: 52, radius: 14),
                if (current)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(child: PlayingBars(playing: player.isPlaying.value, color: Colors.white)),
                  ),
              ],
            ),
          ),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: current ? TextStyle(color: colors.primary) : null,
          ),
          subtitle: Row(
            children: [
              if (badge != null) ...[FormatBadge(badge!), const SizedBox(width: 6)],
              Expanded(
                child: Text(
                  subtitle ?? track.details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          onTap: onTap,
          onLongPress: onLongPress,
          selected: selected ?? false,
          selectedColor: colors.onSurface,
          selectedTileColor: colors.secondaryContainer.withValues(alpha: 0.5),
          trailing: selected != null
              ? Checkbox(value: selected, shape: const CircleBorder(), onChanged: (_) => onTap())
              : IconButton(
                  tooltip: 'More',
                  onPressed: () => showTrackActions(
                    context,
                    track,
                    onRemoveFromPlaylist: onRemoveFromPlaylist,
                    onSelect: onSelect,
                  ),
                  icon: const Icon(Icons.more_vert_rounded),
                ),
        );
      },
    );
    return Dismissible(
      key: ValueKey('queue:${track.uri}'),
      direction: selected == null ? DismissDirection.startToEnd : DismissDirection.none,
      dismissThresholds: const {DismissDirection.startToEnd: 0.25},
      background: Container(
        color: colors.primaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        alignment: AlignmentDirectional.centerStart,
        child: Icon(Icons.add_to_queue_rounded, color: colors.onPrimaryContainer),
      ),
      // Never dismissed: the row slides back once the song is queued.
      confirmDismiss: (_) async {
        HapticFeedback.lightImpact();
        await _enqueue(ScaffoldMessenger.of(context), track, next: false);
        return false;
      },
      child: tile,
    );
  }
}

Future<void> _enqueue(ScaffoldMessengerState messenger, Track track, {required bool next}) async {
  await NativeBridge.enqueue([track], next: next);
  showSnack(messenger, next ? '“${track.title}” will play next' : 'Added “${track.title}” to the queue');
}

/// Bottom sheet with everything that can be done with [track]. [playing]: opened from the player,
/// where queueing the song again or hearting it (there's a button for it) makes no sense.
Future<void> showTrackActions(
  BuildContext context,
  Track track, {
  VoidCallback? onRemoveFromPlaylist,
  VoidCallback? onSelect,
  bool playing = false,
}) async {
  final action = await showModalBottomSheet<_TrackAction>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) {
      final theme = Theme.of(sheet);
      final colors = theme.colorScheme;
      Widget item(IconData icon, String label, _TrackAction value, {bool destructive = false}) => ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: Icon(icon, color: destructive ? colors.error : colors.onSurfaceVariant),
            title: Text(label, style: destructive ? TextStyle(color: colors.error) : null),
            onTap: () => Navigator.pop(sheet, value),
          );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                child: Row(
                  children: [
                    Artwork(uri: track.uri, size: 60, radius: 16),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(track.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            track.details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(indent: 24, endIndent: 24),
              const SizedBox(height: 4),
              if (!playing) ...[
                item(Icons.playlist_play_rounded, 'Play next', _TrackAction.playNext),
                item(Icons.add_to_queue_rounded, 'Add to queue', _TrackAction.addToQueue),
              ],
              if (PlaylistStore.instance.isFavorite(track))
                item(Icons.favorite_rounded, 'Remove from favorites', _TrackAction.favorite)
              else
                item(Icons.favorite_border_rounded, 'Add to favorites', _TrackAction.favorite),
              item(Icons.playlist_add_rounded, 'Add to playlist…', _TrackAction.addToPlaylist),
              if (onRemoveFromPlaylist != null)
                item(Icons.playlist_remove_rounded, 'Remove from playlist', _TrackAction.removeFromPlaylist),
              if (onSelect != null) item(Icons.checklist_rounded, 'Select songs', _TrackAction.select),
              item(Icons.palette_outlined, 'Change cover', _TrackAction.cover),
              item(Icons.content_cut_rounded, 'Cut', _TrackAction.cut),
              item(Icons.share_rounded, 'Share', _TrackAction.share),
              item(Icons.delete_outline_rounded, 'Delete file', _TrackAction.delete, destructive: true),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
  if (action == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  switch (action) {
    case _TrackAction.playNext:
      await _enqueue(messenger, track, next: true);
    case _TrackAction.addToQueue:
      await _enqueue(messenger, track, next: false);
    case _TrackAction.favorite:
      await toggleFavorite(context, track);
    case _TrackAction.addToPlaylist:
      await showAddToPlaylistSheet(context, [track]);
    case _TrackAction.removeFromPlaylist:
      onRemoveFromPlaylist!();
    case _TrackAction.select:
      onSelect!();
    case _TrackAction.cover:
      await showSongCoverPicker(context, track);
    case _TrackAction.cut:
      await openEditor(context, track.uri);
    case _TrackAction.share:
      await NativeBridge.shareFile(track.uri);
    case _TrackAction.delete:
      await confirmDelete(context, track);
  }
}

/// Asks for confirmation, then deletes the file from the device.
Future<void> confirmDelete(BuildContext context, Track track) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      return AlertDialog(
        icon: Icon(Icons.delete_outline_rounded, color: colors.error),
        title: const Text('Delete file?'),
        content: Text(
          '“${track.displayName.isNotEmpty ? track.displayName : track.title}” will be permanently deleted from your device.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.error, foregroundColor: colors.onError),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      );
    },
  );
  if (confirmed != true) return;
  try {
    await LibraryController.instance.delete(track);
  } catch (_) {
    showSnack(messenger, "Couldn't delete the file.");
  }
}

/// The two big buttons at the top of a playlist or a folder. Play turns into Pause while the music
/// comes from here ([source]).
class PlayShuffleButtons extends StatelessWidget {
  const PlayShuffleButtons({super.key, required this.tracks, required this.source});

  final List<Track> tracks;
  final PlaySource source;

  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance;
    const size = Size.fromHeight(52);
    return Row(
      children: [
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge([player.source, player.isPlaying]),
            builder: (context, _) {
              final here = player.source.value == source;
              final pause = here && player.isPlaying.value;
              return FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: size),
                onPressed: tracks.isEmpty
                    ? null
                    : here
                        ? player.togglePlay
                        : () => player.playAll(tracks, source: source),
                icon: Icon(pause ? Icons.pause_rounded : Icons.play_arrow_rounded),
                label: Text(pause ? 'Pause' : here ? 'Resume' : 'Play'),
              );
            },
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.tonalIcon(
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: tracks.isEmpty ? null : () => player.shuffleAll(tracks, source: source),
            icon: const Icon(Icons.shuffle_rounded),
            label: const Text('Shuffle'),
          ),
        ),
      ],
    );
  }
}

/// Replaces the mini player while songs are being selected: what can be done with them.
class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.tracks, required this.onDone, this.onRemove});

  final List<Track> tracks;

  /// Ends the selection.
  final VoidCallback onDone;

  /// Set inside a playlist: removes the songs from it.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final none = tracks.isEmpty;
    return Material(
      color: colors.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: none
                      ? null
                      : () async {
                          if (await showAddToPlaylistSheet(context, tracks)) onDone();
                        },
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: const Text('Add to playlist'),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Add to queue',
                onPressed: none
                    ? null
                    : () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await NativeBridge.enqueue(tracks);
                        showSnack(messenger, 'Added ${songCount(tracks.length)} to the queue');
                        onDone();
                      },
                icon: const Icon(Icons.add_to_queue_rounded),
              ),
              if (onRemove != null)
                IconButton(
                  tooltip: 'Remove from playlist',
                  onPressed: none ? null : onRemove,
                  color: colors.error,
                  icon: const Icon(Icons.playlist_remove_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet to pick an order. Returns null if closed.
Future<TrackSort?> showSortSheet(BuildContext context, {required String title, String? message, TrackSort? current}) =>
    showModalBottomSheet<TrackSort>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) {
        final theme = Theme.of(sheet);
        final colors = theme.colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Text(title, style: theme.textTheme.headlineSmall),
                ),
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                    child: Text(message, style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
                  ),
                for (final sort in TrackSort.values)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    title: Text(sort.label),
                    trailing: sort == current ? Icon(Icons.check_rounded, color: colors.primary) : null,
                    onTap: () => Navigator.pop(sheet, sort),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
