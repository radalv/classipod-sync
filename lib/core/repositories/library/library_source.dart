class LibrarySong {
  final String uri;
  final String volume;
  final String? path;
  final int size;
  final int modified;
  final Map<String, dynamic> metadata;

  const LibrarySong({
    required this.uri,
    required this.volume,
    this.path,
    required this.size,
    required this.modified,
    this.metadata = const {},
  });
}

class LibrarySnapshot {
  final List<LibrarySong> songs;

  final List<String> volumes;

  /// True when [songs] is the whole library (PC sync's music folder):
  /// songs found earlier anywhere else are dropped.
  final bool complete;

  const LibrarySnapshot({
    required this.songs,
    required this.volumes,
    this.complete = false,
  });
}
