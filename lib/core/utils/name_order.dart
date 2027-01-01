// Puts names in the order iTunes 10.7 shows them. The rules were checked
// against a real library of 14,000 songs in iTunes' own order:
//  * symbols in front of a name don't count: "¿Qué?" is under Q
//  * capitals and accents don't count
//  * inside a name: apostrophe, hyphen, space, other symbols, digits, letters
//  * names starting with a digit come after Z, those of only symbols last
//  * "The", "A" and "An" in front don't count, unless the song has its own
//    sort name (iTunes: Get Info > Sorting)

/// The names iTunes sorts a song by, where they differ from the shown ones.
class SortNames {
  final String? name;
  final String? artist;
  final String? albumArtist;
  final String? album;

  const SortNames({this.name, this.artist, this.albumArtist, this.album});

  static const none = SortNames();

  bool get isEmpty => this == none;

  factory SortNames.fromList(List<Object?> l) => SortNames(
    name: l[0] as String?,
    artist: l[1] as String?,
    albumArtist: l[2] as String?,
    album: l[3] as String?,
  );

  List<String?> toList() => [name, artist, albumArtist, album];

  @override
  bool operator ==(Object other) =>
      other is SortNames &&
      other.name == name &&
      other.artist == artist &&
      other.albumArtist == albumArtist &&
      other.album == album;

  @override
  int get hashCode => Object.hash(name, artist, albumArtist, album);
}

final _article = RegExp(r'^(?:the|an|a)\s+(?=\S)');
final _firstCounted = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _letter = RegExp(r'^\p{L}', unicode: true);
final _digit = RegExp(r'^\p{N}', unicode: true);

/// A text that sorts like [name] does in iTunes. [sortName] is the one set
/// in iTunes, if any. Make it once per name; plain [String.compareTo] does
/// the rest.
String sortKey(String name, [String? sortName]) {
  final own = sortName?.trim().isNotEmpty ?? false;
  final text = _counted(own ? sortName! : name, dropArticle: !own);
  final key = StringBuffer(
    _letter.hasMatch(text)
        ? '1'
        : _digit.hasMatch(text)
        ? '2'
        : '3',
  );
  for (final c in text.codeUnits) {
    key.writeCharCode(_rank(c));
  }
  return key.toString();
}

/// The letter a name is found under: "Q" for "¿Qué?", "1" for "100 Miles".
String sortInitial(String name, [String? sortName]) {
  final own = sortName?.trim().isNotEmpty ?? false;
  final text = _counted(own ? sortName! : name, dropArticle: !own);
  return text.isEmpty
      ? ''
      : String.fromCharCode(text.runes.first).toUpperCase();
}

int compareNames(String a, String b) => sortKey(a).compareTo(sortKey(b));

/// Sorts [items] by keys that are made only once per item.
List<T> sortedByKeys<T>(Iterable<T> items, List<String> Function(T) keysOf) {
  final keyed = [for (final item in items) (keysOf(item), item)];
  final order = List.generate(keyed.length, (i) => i)
    ..sort((a, b) {
      final x = keyed[a].$1, y = keyed[b].$1;
      for (var i = 0; i < x.length; i++) {
        final c = x[i].compareTo(y[i]);
        if (c != 0) return c;
      }
      return a.compareTo(b); // Equal ones keep their order.
    });
  return [for (final i in order) keyed[i].$2];
}

/// What is left of a name once the parts that don't count are gone.
String _counted(String name, {required bool dropArticle}) {
  String fromFirst(String s) {
    final i = s.indexOf(_firstCounted);
    return i < 0 ? s : s.substring(i);
  }

  final text = fromFirst(_plain(name));
  if (!dropArticle) return text;
  final rest = fromFirst(text.replaceFirst(_article, ''));
  return _firstCounted.hasMatch(rest) ? rest : text;
}

int _rank(int c) {
  if (c == 0x27) return 1; // '
  if (c == 0x2D || c == 0x2010 || c == 0x2013) return 2; // hyphens
  if (c == 0x20 || c == 0xA0 || c == 0x09) return 3;
  if (c >= 0x30 && c <= 0x39) return 0x200 + c;
  if (c >= 0x61 && c <= 0x7A) return 0x300 + c;
  // + < = > | ~ come after the other symbols.
  if (c < 0x80) return ('+<=>|~'.codeUnits.contains(c) ? 0x90 : 0x10) + c;
  if (c >= 0x2000 && c < 0x2E80) return 0x1FF; // “ ” ’ … ♥
  if (c < 0xC0) return 0x100 + (c - 0x80);
  return c < 0x380 ? 0x37F : c;
}

/// Lower case without accents.
String _plain(String s) {
  final out = StringBuffer();
  for (final c in s.toLowerCase().codeUnits) {
    if (c < 0x80) {
      out.writeCharCode(c);
    } else if (c < 0x300 || c > 0x36F) {
      out.write(_folded[c] ?? String.fromCharCode(c));
    } // else: a separate accent mark
  }
  return out.toString();
}

final Map<int, String> _folded = {
  for (final e in const {
    'a': 'àáâãäåāăąǎạảấầẩẫậắằẳẵặ',
    'c': 'çćĉċč',
    'd': 'ďđð',
    'e': 'èéêëēĕėęěẹẻẽếềểễệ',
    'g': 'ĝğġģ',
    'h': 'ĥħ',
    'i': 'ìíîïĩīĭįıǐịỉ',
    'j': 'ĵ',
    'k': 'ķ',
    'l': 'ĺļľŀł',
    'n': 'ñńņňŋ',
    'o': 'òóôõöøōŏőǒọỏốồổỗộớờởỡợơ',
    'r': 'ŕŗř',
    's': 'śŝşšș',
    't': 'ţťŧț',
    'u': 'ùúûüũūŭůűųǔụủứừửữựư',
    'w': 'ŵ',
    'y': 'ýÿŷỳỵỷỹ',
    'z': 'źżž',
    'ae': 'æ',
    'oe': 'œ',
    'ss': 'ß',
    'th': 'þ',
  }.entries)
    for (final c in e.value.codeUnits) c: e.key,
};
