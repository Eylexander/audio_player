import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_shell.dart';
import '../formatting.dart';
import '../library/folders_tab.dart';
import '../library/library_controller.dart';
import '../native_bridge.dart';
import '../player/player_controller.dart';
import '../settings.dart';
import '../ui/common.dart';
import '../ui/header_scroll_view.dart';
import 'playlist_page.dart';
import 'playlist_store.dart';
import 'playlists_ui.dart';

/// First tab, and the heart of the app: the user's playlists.
class PlaylistsTab extends StatelessWidget {
  const PlaylistsTab({super.key});

  Future<void> _create(BuildContext context) async {
    final name = await showPlaylistNameDialog(context);
    if (name == null || !context.mounted) return;
    openPlaylist(context, PlaylistStore.instance.create(name));
  }

  Future<void> _import(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = await NativeBridge.pickPlaylistFile();
    if (uri == null) return;
    try {
      final result = await PlaylistStore.instance.importM3u(uri);
      final count = result.playlist.entries.length;
      showSnack(
        messenger,
        'Imported “${result.playlist.name}”: ${songCount(count)}'
        '${result.unmatched > 0 ? ', ${result.unmatched} not found on this device' : ''}',
      );
    } catch (_) {
      showSnack(messenger, "Couldn't read this playlist file.");
    }
  }

  Future<void> _add(BuildContext context) async {
    final create = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.add_rounded),
              title: const Text('New playlist'),
              onTap: () => Navigator.pop(sheet, true),
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.file_open_outlined),
              title: const Text('Import a playlist file'),
              subtitle: const Text('.m3u, exported from another player'),
              onTap: () => Navigator.pop(sheet, false),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (create == null || !context.mounted) return;
    await (create ? _create(context) : _import(context));
  }

  @override
  Widget build(BuildContext context) {
    final store = PlaylistStore.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([store, Settings.instance]),
      builder: (context, _) {
        final playlists = store.playlists;
        final noAccess = LibraryController.instance.hasPermission == false;
        final songs = playlists?.fold(0, (sum, p) => sum + p.entries.length) ?? 0;
        return HeaderScrollView(
          title: 'Playlists',
          subtitle: playlists == null || playlists.isEmpty
              ? null
              : '${playlists.length} ${playlists.length == 1 ? 'playlist' : 'playlists'} · ${songCount(songs)}',
          collapsedActions: [searchAction(context)],
          actions: [
            if (playlists != null && !noAccess)
              IconButton(
                tooltip: 'New playlist',
                onPressed: () => _add(context),
                icon: const Icon(Icons.add_rounded),
              ),
            IconButton(
              tooltip: Settings.instance.playlistGrid ? 'Show as a list' : 'Show as covers',
              onPressed: () => Settings.instance.setPlaylistGrid(!Settings.instance.playlistGrid),
              icon: Icon(Settings.instance.playlistGrid ? Icons.view_list_rounded : Icons.grid_view_rounded),
            ),
            settingsAction(context),
          ],
          slivers: [
            if (!noAccess) const SliverToBoxAdapter(child: SearchPill()),
            if (playlists == null)
              const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
            else if (noAccess)
              const SliverFillRemaining(hasScrollBody: false, child: PermissionNeeded())
            else if (playlists.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.queue_music_rounded,
                  title: 'No playlists yet',
                  message: 'Create one and pick its songs, or bring one over from another player.',
                  action: Column(
                    children: [
                      FilledButton.icon(
                        onPressed: () => _create(context),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('New playlist'),
                      ),
                      const SizedBox(height: 8),
                      TextButton(onPressed: () => _import(context), child: const Text('Import a playlist file (.m3u)')),
                    ],
                  ),
                ),
              )
            else if (Settings.instance.playlistGrid)
              _PlaylistGrid(playlists: playlists)
            else
              SliverList.builder(
                itemCount: playlists.length,
                itemBuilder: (context, i) => PlaylistTile(playlist: playlists[i]),
              ),
          ],
        );
      },
    );
  }
}

class _PlaylistGrid extends StatelessWidget {
  const _PlaylistGrid({required this.playlists});

  final List<Playlist> playlists;

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        const padding = 12.0;
        const spacing = 4.0;
        final available = constraints.crossAxisExtent - 2 * padding;
        final columns = math.max(2, (available / 220).floor());
        final tileWidth = (available - (columns - 1) * spacing) / columns;
        // Cover, then the name and details under it.
        final tileHeight = tileWidth + 22 + textScaler.scale(24) + textScaler.scale(18);
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: padding),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: spacing,
              mainAxisSpacing: 6,
              mainAxisExtent: tileHeight,
            ),
            itemCount: playlists.length,
            itemBuilder: (context, i) => _PlaylistCard(playlist: playlists[i]),
          ),
        );
      },
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final resolved = PlaylistStore.instance.resolve(playlist);
    return Semantics(
      container: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => openPlaylist(context, playlist),
        onLongPress: () => showPlaylistActions(context, playlist),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) => Stack(
                  children: [
                    PlaylistCover(playlist: playlist, size: constraints.maxWidth, radius: 20),
                    if (resolved.tracks.isNotEmpty)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 10, offset: const Offset(0, 3))],
                          ),
                          child: _CardPlayButton(playlist: playlist, tracks: resolved.tracks),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  playlistDetails(resolved),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Plays the playlist, or pauses it while it's the one playing.
class _CardPlayButton extends StatelessWidget {
  const _CardPlayButton({required this.playlist, required this.tracks});

  final Playlist playlist;
  final List<Track> tracks;

  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([player.source, player.isPlaying]),
      builder: (context, _) {
        final here = player.source.value == playlist.source;
        final pause = here && player.isPlaying.value;
        return IconButton.filled(
          tooltip: '${pause ? 'Pause' : 'Play'} ${playlist.name}',
          onPressed: here ? player.togglePlay : () => player.playAll(tracks, source: playlist.source),
          icon: Icon(pause ? Icons.pause_rounded : Icons.play_arrow_rounded),
        );
      },
    );
  }
}

/// A playlist as a row (list view and search results).
class PlaylistTile extends StatelessWidget {
  const PlaylistTile({super.key, required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context) {
    final resolved = PlaylistStore.instance.resolve(playlist);
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: PlaylistCover(playlist: playlist, size: 52, radius: 14),
      title: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(playlistDetails(resolved)),
      onTap: () => openPlaylist(context, playlist),
      onLongPress: () => showPlaylistActions(context, playlist),
      trailing: IconButton(
        tooltip: 'More',
        onPressed: () => showPlaylistActions(context, playlist),
        icon: const Icon(Icons.more_vert_rounded),
      ),
    );
  }
}
