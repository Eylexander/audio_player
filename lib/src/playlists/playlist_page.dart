import 'package:flutter/material.dart';

import '../artwork.dart';
import '../formatting.dart';
import '../library/folders_tab.dart';
import '../library/library_controller.dart';
import '../library/track_search.dart';
import '../library/track_tile.dart';
import '../native_bridge.dart';
import '../player/mini_player.dart';
import '../player/player_controller.dart';
import '../player/track_colors.dart';
import '../search_page.dart';
import '../ui/common.dart';
import '../ui/generated_cover.dart';
import '../ui/header_scroll_view.dart';
import 'playlist_store.dart';
import 'playlists_ui.dart';

void openPlaylist(BuildContext context, Playlist playlist) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    // Lets the player see that the playlist it plays from is already open.
    settings: RouteSettings(name: playlist.source.id),
    builder: (_) => PlaylistPage(playlist: playlist),
  ));
}

enum _PageAction { sort, select, rename, cover, folder, removeMissing, delete }

enum _FolderChoice { copy, move, stopMoving }

/// One playlist: play, shuffle, search, add, remove, sort and reorder songs. The page takes on the
/// colors of its first song's cover.
class PlaylistPage extends StatefulWidget {
  const PlaylistPage({super.key, required this.playlist});

  final Playlist playlist;

  @override
  State<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<PlaylistPage> {
  static const _coverSize = 132.0;

  Playlist get playlist => widget.playlist;

  bool _selecting = false;
  final _selected = <String>{}; // Uris.

  void _toggle(Track track) => setState(() => _selected.remove(track.uri) || _selected.add(track.uri));

  void _select([Track? first]) => setState(() {
        _selecting = true;
        if (first != null) _selected.add(first.uri);
      });

  void _endSelection() => setState(() {
        _selecting = false;
        _selected.clear();
      });

  void _remove(BuildContext context, List<int> entryIndexes, String message) {
    final undo = PlaylistStore.instance.removeEntries(playlist, entryIndexes);
    showSnack(ScaffoldMessenger.of(context), message, onUndo: undo);
  }

  Future<void> _sort(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final by = await showSortSheet(
      context,
      title: 'Sort playlist',
      message: 'You can still move songs by hand afterwards: long-press one, then drag it.',
    );
    if (by == null) return;
    final undo = PlaylistStore.instance.sort(playlist, by);
    showSnack(messenger, 'Sorted: ${by.label.toLowerCase()}', onUndo: undo);
  }

  Future<void> _addSongs(BuildContext context) async {
    final picked = await Navigator.of(context).push<List<Track>>(
      MaterialPageRoute(builder: (_) => TrackPickerPage(playlist: playlist)),
    );
    if (picked == null || picked.isEmpty || !context.mounted) return;
    final result = PlaylistStore.instance.addTracks(playlist, picked);
    await reportAdded(ScaffoldMessenger.of(context), playlist, result);
  }

  /// Asks whether to copy or move the songs into the playlist's folder, then does it.
  Future<void> _putInFolder(BuildContext context) async {
    final store = PlaylistStore.instance;
    final messenger = ScaffoldMessenger.of(context);
    final folder = playlist.folder ?? 'Music/Playlists/${playlist.name}';
    final count = store.outsideFolder(playlist).length;
    if (count == 0 && !playlist.moveSongs) {
      showSnack(messenger, 'Every song is already in $folder');
      return;
    }
    final choice = await showModalBottomSheet<_FolderChoice>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) {
        final theme = Theme.of(sheet);
        final colors = theme.colorScheme;
        Widget choice(IconData icon, String title, String subtitle, _FolderChoice value) => ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
              leading: Icon(icon),
              title: Text(title),
              subtitle: Text(subtitle),
              onTap: () => Navigator.pop(sheet, value),
            );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        count == 0 ? 'Every song is in its folder' : 'Put ${songCount(count)} in a folder',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(folder, style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
                const Divider(indent: 24, endIndent: 24),
                if (count > 0) ...[
                  choice(Icons.copy_rounded, 'Copy', 'The songs stay where they are too. Takes extra space.', _FolderChoice.copy),
                  choice(
                    Icons.drive_file_move_outline,
                    'Move',
                    'The songs leave their current folders, and songs you add later follow. '
                        'Android asks for your permission.',
                    _FolderChoice.move,
                  ),
                ],
                if (playlist.moveSongs)
                  choice(
                    Icons.do_not_disturb_on_outlined,
                    'Stop moving new songs',
                    'Songs you add later stay where they are. Nothing already moved changes.',
                    _FolderChoice.stopMoving,
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
    if (choice == null) return;
    if (choice == _FolderChoice.stopMoving) {
      store.setMoveSongs(playlist, false);
      showSnack(messenger, 'Songs you add will stay where they are');
      return;
    }
    final move = choice == _FolderChoice.move;
    if (move && context.mounted) await offerManageMedia(context);
    try {
      final done = await store.fillFolder(playlist, move: move);
      if (move && done != -1) store.setMoveSongs(playlist, true);
      showSnack(
        messenger,
        switch (done) {
          -1 => 'Nothing was moved',
          0 => move ? "Couldn't move the songs" : 'Every song is already in $folder',
          _ when done < count => '${move ? 'Moved' : 'Copied'} ${songCount(done)} of $count to $folder',
          _ => '${move ? 'Moved' : 'Copied'} ${songCount(done)} to $folder',
        },
      );
    } catch (_) {
      showSnack(messenger, move ? "Couldn't move the songs" : "Couldn't copy the songs");
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = PlaylistStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final resolved = store.resolve(playlist);
        final tracks = resolved.tracks;
        final design = CoverDesign.decode(playlist.cover);
        final selected = [
          for (final (i, t) in tracks.indexed)
            if (_selected.contains(t.uri)) (resolved.entryIndexes[i], t),
        ];
        return PopScope(
          canPop: !_selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _endSelection();
          },
          child: TrackThemed(
            uri: design != null ? '${TrackColors.generated}${design.seed}' : tracks.firstOrNull?.uri,
            child: Builder(
              builder: (context) {
                final theme = Theme.of(context);
                final colors = theme.colorScheme;
                return Scaffold(
                  extendBody: true,
                  body: Stack(
                    children: [
                      // Ambient glow in the playlist's colors, behind the header.
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 400,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [colors.primaryContainer, colors.surface],
                            ),
                          ),
                        ),
                      ),
                      // Rows draw their ripples and selection on this, over the glow.
                      Material(
                        type: MaterialType.transparency,
                        child: HeaderScrollView(
                          title: _selecting ? '${selected.length} selected' : playlist.name,
                          transparentAppBar: true,
                          collapseOffset: _coverSize - 24,
                          alwaysShowTitle: _selecting,
                          actions: _selecting
                              ? [
                                  IconButton(
                                    tooltip: 'Select all',
                                    onPressed: () => setState(() => _selected.addAll(tracks.map((t) => t.uri))),
                                    icon: const Icon(Icons.select_all_rounded),
                                  ),
                                  IconButton(
                                    tooltip: 'Cancel',
                                    onPressed: _endSelection,
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                                ]
                              : [
                                  if (tracks.length > 1)
                                    IconButton(
                                      tooltip: 'Search in this playlist',
                                      onPressed: () => openSearch(context, playlist: playlist),
                                      icon: const Icon(Icons.search_rounded),
                                    ),
                                  IconButton(
                                    tooltip: 'Add songs',
                                    onPressed: () => _addSongs(context),
                                    icon: const Icon(Icons.playlist_add_rounded),
                                  ),
                                  PopupMenuButton<_PageAction>(
                                    tooltip: 'More',
                                    icon: const Icon(Icons.more_vert_rounded),
                                    onSelected: (action) async {
                                      switch (action) {
                                        case _PageAction.sort:
                                          await _sort(context);
                                        case _PageAction.select:
                                          _select();
                                        case _PageAction.rename:
                                          await renamePlaylist(context, playlist);
                                        case _PageAction.cover:
                                          await showCoverPicker(context, playlist);
                                        case _PageAction.folder:
                                          await _putInFolder(context);
                                        case _PageAction.removeMissing:
                                          store.removeMissing(playlist);
                                        case _PageAction.delete:
                                          if (await deletePlaylist(context, playlist) && context.mounted) Navigator.pop(context);
                                      }
                                    },
                                    itemBuilder: (context) => [
                                      if (tracks.length > 1)
                                        const PopupMenuItem(value: _PageAction.sort, child: Text('Sort songs…')),
                                      if (tracks.isNotEmpty)
                                        const PopupMenuItem(value: _PageAction.select, child: Text('Select songs')),
                                      const PopupMenuItem(value: _PageAction.rename, child: Text('Rename')),
                                      const PopupMenuItem(value: _PageAction.cover, child: Text('Change cover')),
                                      if (tracks.isNotEmpty)
                                        const PopupMenuItem(value: _PageAction.folder, child: Text('Put songs in a folder…')),
                                      if (resolved.missing > 0)
                                        const PopupMenuItem(value: _PageAction.removeMissing, child: Text('Remove missing songs')),
                                      const PopupMenuItem(value: _PageAction.delete, child: Text('Delete playlist')),
                                    ],
                                  ),
                                ],
                          header: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(24),
                                        boxShadow: [
                                          BoxShadow(
                                            color: colors.shadow.withValues(alpha: 0.22),
                                            blurRadius: 24,
                                            offset: const Offset(0, 10),
                                          ),
                                        ],
                                      ),
                                      child: Semantics(
                                        button: true,
                                        label: 'Change cover',
                                        child: GestureDetector(
                                          onTap: () => showCoverPicker(context, playlist),
                                          child: PlaylistCover(playlist: playlist, size: _coverSize, radius: 24),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 20),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          // Long-press the name to rename the playlist.
                                          Semantics(
                                            onLongPressHint: 'Rename',
                                            child: GestureDetector(
                                              onLongPress: () {
                                                Feedback.forLongPress(context);
                                                renamePlaylist(context, playlist);
                                              },
                                              child: Text(
                                                playlist.name,
                                                maxLines: 3,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme.textTheme.headlineMedium?.copyWith(color: colors.onSurface),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            playlistDetails(resolved),
                                            style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (tracks.isNotEmpty) ...[
                                  const SizedBox(height: 20),
                                  PlayShuffleButtons(tracks: tracks, source: playlist.source),
                                ],
                              ],
                            ),
                          ),
                          slivers: [
                            if (resolved.missing > 0)
                              SliverToBoxAdapter(
                                child: _MissingBanner(count: resolved.missing, onRemove: () => store.removeMissing(playlist)),
                              ),
                            if (tracks.isEmpty)
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: EmptyState(
                                  icon: Icons.music_note_rounded,
                                  title: 'Nothing here yet',
                                  message: 'Pick songs from your library to fill this playlist.',
                                  action: FilledButton.icon(
                                    onPressed: () => _addSongs(context),
                                    icon: const Icon(Icons.add_rounded),
                                    label: const Text('Add songs'),
                                  ),
                                ),
                              )
                            else
                              SliverReorderableList(
                                itemCount: tracks.length,
                                onReorder: (from, to) {
                                  if (to > from) to--;
                                  store.moveEntry(playlist, resolved.entryIndexes[from], resolved.entryIndexes[to]);
                                },
                                proxyDecorator: (child, index, animation) => Material(
                                  color: colors.surfaceContainerHigh,
                                  elevation: 6,
                                  shadowColor: colors.shadow.withValues(alpha: 0.4),
                                  borderRadius: BorderRadius.circular(16),
                                  child: child,
                                ),
                                // Long-press a song, then drag it.
                                itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
                                  key: ValueKey('${resolved.entryIndexes[i]}:${tracks[i].uri}'),
                                  index: i,
                                  enabled: !_selecting,
                                  child: TrackTile(
                                    track: tracks[i],
                                    selected: _selecting ? _selected.contains(tracks[i].uri) : null,
                                    onTap: _selecting
                                        ? () => _toggle(tracks[i])
                                        : () => PlayerController.instance.playFrom(tracks, i, source: playlist.source),
                                    onSelect: () => _select(tracks[i]),
                                    onRemoveFromPlaylist: () => _remove(
                                      context,
                                      [resolved.entryIndexes[i]],
                                      'Removed “${tracks[i].title}”',
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  bottomNavigationBar: _selecting
                      ? SelectionBar(
                          tracks: [for (final (_, t) in selected) t],
                          onDone: _endSelection,
                          onRemove: () {
                            _remove(context, [for (final (i, _) in selected) i], 'Removed ${songCount(selected.length)}');
                            _endSelection();
                          },
                        )
                      : const MiniPlayer(),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _MissingBanner extends StatelessWidget {
  const _MissingBanner({required this.count, required this.onRemove});

  final int count;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        color: colors.surfaceContainerHighest, // News, not an alarm.
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
          child: Row(
            children: [
              Icon(Icons.link_off_rounded, color: colors.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${songCount(count)} not found on this device (moved or deleted).',
                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurface),
                ),
              ),
              TextButton(
                onPressed: onRemove,
                child: const Text('Remove'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pick songs from the library (with search). Returns them in the order they were checked.
/// Songs already in the playlist are shown as such and can't be picked twice.
class TrackPickerPage extends StatefulWidget {
  const TrackPickerPage({super.key, required this.playlist});

  final Playlist playlist;

  @override
  State<TrackPickerPage> createState() => _TrackPickerPageState();
}

class _TrackPickerPageState extends State<TrackPickerPage> {
  final _selected = <String, Track>{}; // Insertion-ordered: keeps the order songs were checked.
  String _query = '';

  /// Newest first: a playlist mostly gets the songs downloaded since the last visit.
  TrackSort _sort = TrackSort.newest;

  static double _chipsHeight(BuildContext context) => 36 + MediaQuery.textScalerOf(context).scale(20);

  @override
  Widget build(BuildContext context) {
    final library = LibraryController.instance;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // By uri, and by name and size: a copy in the playlist's folder counts as the same song.
    final present = {
      for (final e in widget.playlist.entries) ...[e.uri, '${e.displayName}|${e.sizeBytes}'],
      for (final t in PlaylistStore.instance.resolve(widget.playlist).tracks) t.uri,
    };
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Add songs'),
            Text(
              'to “${widget.playlist.name}”',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(64 + _chipsHeight(context)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Search songs, artists, albums',
                    prefixIcon: Icon(Icons.search_rounded),
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
                SizedBox(
                  height: _chipsHeight(context),
                  child: Row(
                    children: [
                      for (final sort in const [TrackSort.newest, TrackSort.title, TrackSort.artist]) ...[
                        ChoiceChip(
                          label: Text(sort.label),
                          selected: _sort == sort,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _sort = sort),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: library,
        builder: (context, _) {
          if (library.hasPermission == false) return const PermissionNeeded();
          final all = library.tracks;
          if (all == null) return const Center(child: CircularProgressIndicator());
          final tracks = searchTracks(_sort.apply(all), _query);
          if (tracks.isEmpty) {
            return EmptyState(
              icon: Icons.search_off_rounded,
              title: 'No matching songs',
              message: _query.isEmpty ? null : 'Nothing matches “$_query”.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 8),
            itemCount: tracks.length,
            itemBuilder: (context, i) {
              final track = tracks[i];
              final already = present.contains(track.uri) || present.contains('${track.displayName}|${track.sizeBytes}');
              final checked = already || _selected.containsKey(track.uri);
              return CheckboxListTile(
                value: checked,
                selected: _selected.containsKey(track.uri),
                selectedTileColor: colors.secondaryContainer.withValues(alpha: 0.5),
                checkboxShape: const CircleBorder(),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                onChanged: already
                    ? null
                    : (v) => setState(() => v == true ? _selected[track.uri] = track : _selected.remove(track.uri)),
                secondary: Artwork(uri: track.uri, size: 52, radius: 14),
                title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  already
                      ? 'Already in this playlist'
                      : track.details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              );
            },
          );
        },
      ),
      // Lifted above the keyboard, so the button stays reachable while searching.
      bottomNavigationBar: Material(
        color: colors.surfaceContainer,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
            child: FilledButton.icon(
              onPressed: _selected.isEmpty ? null : () => Navigator.pop(context, _selected.values.toList()),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              icon: const Icon(Icons.playlist_add_rounded),
              label: Text(_selected.isEmpty ? 'Select songs' : 'Add ${songCount(_selected.length)}'),
            ),
          ),
        ),
      ),
    );
  }
}
