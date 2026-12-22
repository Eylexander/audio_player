import '../native_bridge.dart';

const _accents = {
  'àáâãäåāăą': 'a', 'çćĉċč': 'c', 'ďđð': 'd', 'èéêëēĕėęě': 'e', 'ĝğġģ': 'g', 'ìíîïĩīĭįı': 'i', //
  'ł': 'l', 'ñńņň': 'n', 'òóôõöøōŏő': 'o', 'ŕŗř': 'r', 'śŝşš': 's', 'ţťț': 't', 'ùúûüũūŭůűų': 'u',
  'ýÿŷ': 'y', 'źżž': 'z', 'œ': 'oe', 'æ': 'ae', 'ß': 'ss', '’‘': "'",
};

final _folds = {
  for (final MapEntry(key: letters, value: plain) in _accents.entries)
    for (final rune in letters.runes) rune: plain,
};

/// Lowercase without accents, so "beyonce" finds "Beyoncé".
String foldText(String text) {
  final out = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    if (rune >= 0x300 && rune <= 0x36f) continue; // Accents stored as separate characters.
    final plain = _folds[rune];
    plain != null ? out.write(plain) : out.writeCharCode(rune);
  }
  return out.toString();
}

/// The words of a query. A text matches when it has all of them, in any order.
List<String> searchWords(String query) => foldText(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

bool matchesWords(String text, List<String> words) {
  final folded = foldText(text);
  return words.every(folded.contains);
}

/// Folded title, and everything else a song can be found by. Kept as long as the track is.
final _folded = Expando<(String, String)>();

(String, String) _foldedOf(Track t) =>
    _folded[t] ??= (foldText(t.title), foldText('${t.title} ${t.artist ?? ''} ${t.album ?? ''} ${t.displayName}'));

/// The songs matching every word of [query] by title, artist, album or file name. The best matches
/// come first (titles starting with the query, then titles with a word starting with it, then the
/// other titles), in their original order otherwise.
List<Track> searchTracks(List<Track> tracks, String query) {
  final words = searchWords(query);
  if (words.isEmpty) return tracks;
  final whole = words.join(' ');
  final ranked = [<Track>[], <Track>[], <Track>[], <Track>[]];
  for (final t in tracks) {
    final (title, all) = _foldedOf(t);
    if (!words.every(all.contains)) continue;
    final rank = title.startsWith(whole)
        ? 0
        : title.contains(' $whole')
            ? 1
            : words.every(title.contains)
                ? 2
                : 3;
    ranked[rank].add(t);
  }
  return [for (final group in ranked) ...group];
}

enum TrackSort {
  title('Title'),
  artist('Artist'),
  newest('Newest first'),
  oldest('Oldest first'),
  longest('Longest first');

  const TrackSort(this.label);

  final String label;

  int compare(Track a, Track b) {
    int byTitle() => _foldedOf(a).$1.compareTo(_foldedOf(b).$1);
    int byDate() => (a.dateAdded?.millisecondsSinceEpoch ?? 0).compareTo(b.dateAdded?.millisecondsSinceEpoch ?? 0);
    final order = switch (this) {
      title => 0,
      // Songs without an artist go last.
      artist => a.artist == null || b.artist == null
          ? (a.artist == null ? 1 : 0) - (b.artist == null ? 1 : 0)
          : foldText(a.artist!).compareTo(foldText(b.artist!)),
      newest => -byDate(),
      oldest => byDate(),
      longest => b.durationMs.compareTo(a.durationMs),
    };
    return order != 0 ? order : byTitle();
  }

  List<Track> apply(List<Track> tracks) => [...tracks]..sort(compare);
}
