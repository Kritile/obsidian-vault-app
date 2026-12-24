import 'life_hub.dart';

List<MusicTrack> _pending(Iterable<MusicTrack> tracks) =>
    tracks.where((track) => !track.downloaded).toList()
      ..sort((a, b) {
        for (final order in [
          a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
          a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          a.album.toLowerCase().compareTo(b.album.toLowerCase()),
          a.id.compareTo(b.id),
        ]) {
          if (order != 0) return order;
        }
        return 0;
      });

String _oneLine(String source) => source.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();

/// A portable metadata list only: no media, links, downloads or status changes.
String musicDownloadQueueText(Iterable<MusicTrack> tracks) => _pending(tracks)
    .map((track) {
      final artist = _oneLine(track.artist);
      final title = _oneLine(track.title);
      final album = _oneLine(track.album);
      return '${artist.isEmpty ? title : '$artist — $title'}${album.isEmpty ? '' : ' · $album'}';
    })
    .join('\n');

String _csvCell(String source) {
  // A quoted CSV cell may still be evaluated as an Excel formula. Preserve
  // literal text by prefixing cells that begin with formula markers.
  final safe = RegExp(r'^\s*[=+\-@]').hasMatch(source) ? "'$source" : source;
  return '"${safe.replaceAll('"', '""')}"';
}

String musicDownloadQueueCsv(Iterable<MusicTrack> tracks) => [
  'artist,title,album,genre,release_mbid',
  for (final track in _pending(tracks))
    [track.artist, track.title, track.album, track.genre, track.releaseMbid]
        .map(_csvCell).join(','),
].join('\r\n');
