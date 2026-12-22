import 'package:flutter/material.dart';

import 'library/folders_tab.dart';
import 'library/library_controller.dart';
import 'library/track_search.dart';
import 'library/track_tile.dart';
import 'native_bridge.dart';
import 'player/mini_player.dart';
import 'player/player_controller.dart';
import 'playlists/playlist_store.dart';
import 'playlists/playlists_tab.dart';
import 'ui/common.dart';

/// Opens the search, over everything or only over the songs of [playlist].
void openSearch(BuildContext context, {Playlist? playlist}) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SearchPage(playlist: playlist)));
}

/// Search across playlists, folders and songs (title, artist, album, file name). Before anything is
/// typed, it shows the newest songs: a fresh download is what's most often looked for.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.playlist});

  final Playlist? playlist;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _text = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scope = widget.playlist;
    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _text,
          autofocus: true,
          textInputAction: TextInputAction.search,
          style: theme.textTheme.titleMedium,
          decoration: InputDecoration(
            hintText: scope == null ? 'Songs, playlists, folders' : 'Search in “${scope.name}”',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
          onChanged: (v) => setState(() => _query = v.trim()),
        ),
        actions: [
          if (_query.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              onPressed: () {
                _text.clear();
                setState(() => _query = '');
              },
              icon: const Icon(Icons.close_rounded),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([LibraryController.instance, PlaylistStore.instance]),
        builder: (context, _) => _results(context),
      ),
      bottomNavigationBar: const MiniPlayer(),
    );
  }

  static const _recentCount = 50;

  Widget _results(BuildContext context) {
    final query = _query;
    final scope = widget.playlist;
    final library = LibraryController.instance;
    final all = library.tracks ?? const <Track>[];
    if (scope != null) {
      final songs = PlaylistStore.instance.resolve(scope).tracks;
      // Tapping a song plays the playlist from there, not just the results.
      return _list(context, query, tracks: searchTracks(songs, query), queue: songs, source: scope.source);
    }
    if (query.isEmpty) {
      if (all.isEmpty) {
        return const EmptyState(
          icon: Icons.search_rounded,
          title: 'Find anything',
          message: 'Songs by title, artist, album or file name, and your playlists and folders.',
        );
      }
      return _list(
        context,
        query,
        label: 'Recently added',
        tracks: TrackSort.newest.apply(all).take(_recentCount).toList(),
        source: const PlaySource('recent', 'Recently added'),
      );
    }
    final words = searchWords(query);
    return _list(
      context,
      query,
      playlists: [
        for (final p in PlaylistStore.instance.playlists ?? const <Playlist>[])
          if (matchesWords(p.name, words)) p,
      ],
      folders: [
        for (final f in library.folders)
          if (matchesWords(f.name, words)) f,
      ],
      label: 'Songs',
      tracks: searchTracks(all, query),
      source: PlaySource('search:$query', 'Search: $query'),
    );
  }

  Widget _list(
    BuildContext context,
    String query, {
    List<Playlist> playlists = const [],
    List<Folder> folders = const [],
    String? label,
    required List<Track> tracks,
    List<Track>? queue,
    required PlaySource source,
  }) {
    if (playlists.isEmpty && folders.isEmpty && tracks.isEmpty) {
      return EmptyState(icon: Icons.search_off_rounded, title: 'No results', message: 'Nothing matches “$query”.');
    }
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (playlists.isNotEmpty) ...[
          SliverToBoxAdapter(child: SectionLabel('Playlists', trailing: '${playlists.length}')),
          SliverList.builder(
            itemCount: playlists.length,
            itemBuilder: (context, i) => PlaylistTile(playlist: playlists[i]),
          ),
        ],
        if (folders.isNotEmpty) ...[
          SliverToBoxAdapter(child: SectionLabel('Folders', trailing: '${folders.length}')),
          SliverList.builder(
            itemCount: folders.length,
            itemBuilder: (context, i) => FolderTile(folder: folders[i]),
          ),
        ],
        if (tracks.isNotEmpty) ...[
          if (label != null)
            SliverToBoxAdapter(child: SectionLabel(label, trailing: query.isEmpty ? null : '${tracks.length}')),
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, i) => TrackTile(
              track: tracks[i],
              onTap: () {
                FocusScope.of(context).unfocus();
                final songs = queue ?? tracks;
                PlayerController.instance.playFrom(songs, queue == null ? i : songs.indexOf(tracks[i]), source: source);
              },
            ),
          ),
        ],
        SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24)),
      ],
    );
  }
}
