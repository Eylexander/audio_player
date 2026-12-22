import 'package:flutter/material.dart';

import '../artwork.dart';
import '../native_bridge.dart';
import '../ui/playing_bars.dart';
import 'player_controller.dart';

/// The queue in the order it plays: tap a song to jump to it, drag it by its handle, swipe it left
/// to take it out.
Future<void> showQueueSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 1,
        builder: (_, scroll) => _Queue(scroll: scroll),
      ),
    );

/// A place in the queue. The same song can be there twice, so rows are told apart by identity.
class _Row {
  _Row(this.track);

  final Track track;
}

class _Queue extends StatefulWidget {
  const _Queue({required this.scroll});

  final ScrollController scroll;

  @override
  State<_Queue> createState() => _QueueState();
}

class _QueueState extends State<_Queue> {
  static const _rowHeight = 68.0;

  final _player = PlayerController.instance;
  List<_Row>? _rows;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _player.addListener(_onPlayer);
    _load(scrollToCurrent: true);
  }

  @override
  void dispose() {
    _player.removeListener(_onPlayer);
    super.dispose();
  }

  Future<void> _load({bool scrollToCurrent = false}) async {
    if (_loading) return;
    _loading = true;
    final queue = await NativeBridge.queue();
    _loading = false;
    if (!mounted) return;
    setState(() => _rows = [for (final t in queue) _Row(t)]);
    if (!scrollToCurrent) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.scroll.hasClients) return;
      final position = widget.scroll.position;
      // One song before it stays visible, to show there are some.
      position.jumpTo(((_player.state.index - 1) * _rowHeight).clamp(0.0, position.maxScrollExtent));
    });
  }

  void _onPlayer() {
    final rows = _rows;
    if (rows == null) return;
    final s = _player.state;
    // Changed from elsewhere (shuffled, songs added): read it again.
    if (rows.length != s.count || (s.count > 0 && rows[s.index].track.uri != s.uri)) {
      _load();
    } else {
      setState(() {});
    }
  }

  void _remove(_Row row) {
    final index = _rows!.indexOf(row);
    setState(() => _rows!.removeAt(index));
    NativeBridge.removeFromQueue(index);
  }

  void _move(int from, int to) {
    if (to > from) to--;
    if (from == to) return;
    setState(() => _rows!.insert(to, _rows!.removeAt(from)));
    NativeBridge.moveInQueue(from, to);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rows = _rows;
    final s = _player.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: 'Queue',
                    children: [
                      if (s.count > 0)
                        TextSpan(
                          text: '   ${s.index + 1} of ${s.count}',
                          style: theme.textTheme.titleMedium?.copyWith(color: colors.onSurfaceVariant),
                        ),
                    ],
                  ),
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              IconButton(
                tooltip: s.shuffle ? 'Shuffle: on' : 'Shuffle: off',
                isSelected: s.shuffle,
                onPressed: _player.toggleShuffle,
                color: s.shuffle ? colors.primary : colors.onSurfaceVariant,
                icon: const Icon(Icons.shuffle_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: rows == null
              ? const SizedBox.shrink()
              : ReorderableListView.builder(
                  scrollController: widget.scroll,
                  buildDefaultDragHandles: false,
                  padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 12),
                  itemExtent: _rowHeight,
                  itemCount: rows.length,
                  onReorder: _move,
                  proxyDecorator: (child, _, _) =>
                      Material(color: colors.surfaceContainerHighest, elevation: 6, child: child),
                  itemBuilder: (context, i) => _tile(context, rows[i], i, s),
                ),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, _Row row, int i, PlayerState s) {
    final colors = Theme.of(context).colorScheme;
    final track = row.track;
    final current = i == s.index;
    return Dismissible(
      key: ObjectKey(row),
      direction: current ? DismissDirection.none : DismissDirection.endToStart,
      onDismissed: (_) => _remove(row),
      background: Container(
        color: colors.errorContainer,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        alignment: AlignmentDirectional.centerEnd,
        child: Icon(Icons.playlist_remove_rounded, color: colors.onErrorContainer),
      ),
      child: Opacity(
        opacity: i < s.index ? 0.55 : 1, // Already played.
        child: ListTile(
          contentPadding: const EdgeInsets.only(left: 24, right: 8),
          minTileHeight: 72, // The same with and without an artist.
          leading: Artwork(uri: track.uri, size: 48, radius: 12),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: current ? TextStyle(color: colors.primary) : null,
          ),
          subtitle:
              track.artist == null ? null : Text(track.artist!, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (current) PlayingBars(playing: s.isPlaying, color: colors.primary),
              ReorderableDragStartListener(
                index: i,
                child: Semantics(
                  label: 'Drag to move',
                  child: SizedBox.square(
                    dimension: 48,
                    child: Icon(Icons.drag_handle_rounded, color: colors.onSurfaceVariant),
                  ),
                ),
              ),
            ],
          ),
          onTap: () => current ? _player.togglePlay() : NativeBridge.skipTo(i),
        ),
      ),
    );
  }
}
