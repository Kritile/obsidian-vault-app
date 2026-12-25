import 'dart:convert';
import 'dart:typed_data';

enum VaultEntityType {
  note,
  daily,
  project,
  task,
  projectNote,
  training,
  health,
  periodReport,
  base,
  attachment,
}

class VaultFileMetadata {
  const VaultFileMetadata({
    required this.path,
    required this.contentHash,
    required this.size,
    this.modifiedAt,
    this.etag,
    this.remoteOnly = false,
  });

  final String path;
  final String? contentHash;
  final int? size;
  final DateTime? modifiedAt;
  final String? etag;

  /// Discovered server object with no local bytes. Never upload as an empty file.
  final bool remoteOnly;
}

class VaultDocument {
  const VaultDocument({
    required this.path,
    required this.bytes,
    required this.modifiedAt,
    this.etag,
    this.contentHash,
    this.metadataOnly = false,
    this.remoteOnly = false,
  });

  final String path;
  final Uint8List bytes;
  final DateTime modifiedAt;
  final String? etag;
  final String? contentHash;
  final bool metadataOnly;
  final bool remoteOnly;

  bool get isMarkdown => path.toLowerCase().endsWith('.md');
  bool get isBase => path.toLowerCase().endsWith('.base');

  /// Markdown and Obsidian metadata are stored as UTF-8 on disk and WebDAV.
  /// Decoding bytes as Unicode code points corrupts every multibyte character
  /// in the source editor even though the parsed preview remains correct.
  String get text => utf8.decode(bytes, allowMalformed: true);

  VaultDocument copyWith({
    Uint8List? bytes,
    DateTime? modifiedAt,
    String? etag,
    String? contentHash,
    bool? metadataOnly,
    bool? remoteOnly,
  }) => VaultDocument(
    path: path,
    bytes: bytes ?? this.bytes,
    modifiedAt: modifiedAt ?? this.modifiedAt,
    etag: etag ?? this.etag,
    contentHash: contentHash ?? this.contentHash,
    metadataOnly: metadataOnly ?? this.metadataOnly,
    remoteOnly: remoteOnly ?? this.remoteOnly,
  );
}

class ParsedNote {
  const ParsedNote({
    required this.document,
    required this.frontmatter,
    required this.body,
    required this.type,
    required this.tags,
    required this.links,
    required this.tasks,
  });

  final VaultDocument document;
  final Map<String, Object?> frontmatter;
  final String body;
  final VaultEntityType type;
  final List<String> tags;
  final List<WikiLink> links;
  final List<MarkdownTask> tasks;

  List<String> get aliases {
    final value = frontmatter['aliases'];
    if (value is List) return value.map((item) => item.toString()).toList();
    if (value is String && value.trim().isNotEmpty) return [value.trim()];
    return const [];
  }

  String get title {
    final heading = RegExp(r'^#\s+(.+)$', multiLine: true).firstMatch(body);
    return heading?.group(1)?.trim() ??
        document.path.split('/').last.replaceFirst(RegExp(r'\.md$'), '');
  }

  DateTime? get date => _asDate(frontmatter['date'] ?? frontmatter['created']);

  static DateTime? _asDate(Object? value) {
    if (value is DateTime) return value;
    final raw = value?.toString().trim();
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw.length >= 10 ? raw.substring(0, 10) : raw);
  }
}

class WikiLink {
  const WikiLink({required this.target, this.alias, this.embedded = false});
  final String target;
  final String? alias;
  final bool embedded;
}

class MarkdownTask {
  const MarkdownTask({
    required this.line,
    required this.text,
    required this.completed,
  });
  final int line;
  final String text;
  final bool completed;
}

class WorkEntry {
  const WorkEntry({
    required this.description,
    required this.hours,
    required this.projects,
    required this.sourcePath,
    required this.date,
    this.sourceLine,
  });
  final String description;
  final double hours;
  final List<String> projects;
  final String sourcePath;
  final DateTime date;
  /// Exact original prose line, excluding its line terminator.
  final String? sourceLine;
}

class TrainingLog {
  const TrainingLog({
    required this.note,
    required this.sportKey,
    required this.sport,
    required this.metrics,
    required this.assessment,
  });
  final ParsedNote note;
  final String sportKey;
  final String sport;
  final Map<String, double?> metrics;
  final Map<String, Object?> assessment;
}

class ReportPeriod {
  const ReportPeriod({
    required this.start,
    required this.end,
    required this.type,
  });
  final DateTime start;
  final DateTime end;
  final String type;
}

class NoteRevisionChanged implements Exception {
  const NoteRevisionChanged();
  @override
  String toString()=>'Заметка изменилась после открытия';
}

/// A local or catalogue-only object already owns the requested path.
class VaultPathOccupied extends StateError {
  VaultPathOccupied(String path) : super('Файл уже существует: $path');
}
