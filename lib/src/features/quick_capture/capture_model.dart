import '../../core/vault/life_hub.dart';
import '../../core/vault/vault_models.dart';
import '../../core/vault/workspace_navigation.dart';

enum CaptureKind { note, task, scan, qr, error }

/// An ephemeral Android intent. It is not acted on until the app is unlocked.
class CaptureRequest {
  const CaptureRequest({
    required this.id,
    required this.kind,
    this.title = '',
    this.text = '',
  });

  final String id;
  final CaptureKind kind;
  final String title;
  final String text;

  static CaptureRequest? fromMap(Map<Object?, Object?>? value) {
    final id = value?['id'];
    final kind = value?['kind'];
    if (id is! String || id.isEmpty || kind is! String) return null;
    final kinds = CaptureKind.values.where(
      (candidate) => candidate.name == kind,
    );
    if (kinds.isEmpty) return null;
    final title = value?['title'];
    final text = value?['text'];
    return CaptureRequest(
      id: id,
      kind: kinds.single,
      title: title is String ? title : '',
      text: text is String ? text : '',
    );
  }
}

/// Strictly a local Obsidian note label, not a URL to be launched.
class ObsidianQrTarget {
  const ObsidianQrTarget(this.vault, this.file, {this.collection, this.specimenId});

  final String vault;
  final String file;
  final String? collection, specimenId;
}

ObsidianQrTarget? parseObsidianQr(String raw) {
  if (raw.length > 4096) return null;
  try {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        uri.scheme != 'obsidian' ||
        uri.host != 'open' ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasFragment) {
      return null;
    }
    final query = uri.queryParametersAll;
    final stable = query.length == 4 && query['vellum_id']?.length == 1 && query['vellum_section']?.length == 1;
    if ((query.length != 2 && !stable) ||
        query['vault']?.length != 1 ||
        query['file']?.length != 1) {
      return null;
    }
    final vault = query['vault']!.single;
    final file = query['file']!.single;
    final control = RegExp(r'[\x00-\x1f\x7f]');
    final parts = file.split('/');
    if (vault.trim().isEmpty ||
        vault.length > 256 ||
        file.length > 2048 ||
        control.hasMatch(vault) ||
        control.hasMatch(file) ||
        file.contains('\\') ||
        file.contains(':') ||
        parts.any(
          (part) => part.trim().isEmpty || part == '.' || part == '..',
        )) {
      return null;
    }
    final id = stable ? query['vellum_id']!.single : null;
    final collection = stable ? query['vellum_section']!.single : null;
    if (stable && (!validCollectionLabelId(id!) ||
        (collection != 'arachnids' && collection != 'plants'))) {
      return null;
    }
    return ObsidianQrTarget(vault,file.toLowerCase().endsWith('.md') ? file : '$file.md',
      collection:collection,specimenId:id);

  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

enum QrLookupStatus { found, missing, ambiguous, unsupported }

class QrLookup {
  const QrLookup(this.status, [this.note]);

  final QrLookupStatus status;
  final ParsedNote? note;
}

/// Match an exact path or a unique basename. Do not follow arbitrary aliases,
/// fall back from a missing full path, or open unrelated vault notes.
QrLookup resolveCollectionQr(
  ObsidianQrTarget target,
  Iterable<ParsedNote> notes,
) {
  if (target.specimenId != null || target.collection != null) {
    if (target.specimenId == null || !validCollectionLabelId(target.specimenId!) ||
        (target.collection != 'arachnids' && target.collection != 'plants')) {
      return const QrLookup(QrLookupStatus.unsupported);
    }
    final identities = notes.where((note) {
      final identity = collectionLabelIdentity(note);
      return identity?.collection == target.collection && identity?.id == target.specimenId;
    }).toList();
    // ID labels must not open a different occupant of the original path.
    if (identities.isEmpty) return const QrLookup(QrLookupStatus.missing);
    if (identities.length != 1) return const QrLookup(QrLookupStatus.ambiguous);
    return QrLookup(QrLookupStatus.found,identities.single);
  }
  final fullPath = target.file.contains('/');
  final matches = notes.where((note) {
    final path = note.document.path.replaceFirst(
      RegExp(r'\.md$', caseSensitive: false),
      '.md',
    );
    if (!note.document.isMarkdown) return false;
    return fullPath ? path == target.file : path.split('/').last == target.file;
  }).toList();
  if (matches.isEmpty) return const QrLookup(QrLookupStatus.missing);
  if (matches.length != 1) return const QrLookup(QrLookupStatus.ambiguous);
  final match = matches.single;
  final supported = lifeSections.any(
    (section) =>
        (section.key == 'plants' || section.key == 'arachnids') &&
        section.includes(match),
  );
  if (!supported) return const QrLookup(QrLookupStatus.unsupported);
  return QrLookup(QrLookupStatus.found, match);
}

const quickNoteMaxTitle = 120;
const quickNoteInbox = 'Входящие';

/// Ordinary existing note folders only. A generic capture must not become
/// a fake daily/collection/project entry or be written to a system directory.
bool quickNoteFolderAllowed(String folder){
  if(folder.isEmpty||folder.length>1024||folder.contains('\\'))return false;
  final parts=folder.split('/');
  const reserved={
    'archive','templates','resources','attachments','projects','daily',
    'trash','settings','scripts','excalidraw','creditinals','credentials',
    'credential','secrets','passwords','пароли','секреты',
  };
  final invalid=RegExp(r'[<>:"|?*\x00-\x1f\x7f]');
  final device=RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',caseSensitive:false);
  if(parts.any((part)=>part.isEmpty||part.length>255||
      part!=part.trim()||part.startsWith('.')||part.endsWith('.')||
      invalid.hasMatch(part)||device.hasMatch(part)||reserved.contains(part.toLowerCase()))){
    return false;
  }
  if(!workspaceVisiblePath(folder)||lifeExcluded('$folder/'))return false;
  final normalized=folder.toLowerCase();
  final managed=[
    for(final section in lifeSections)
      if(section.key!='inbox')section.folder.toLowerCase(),
    musicFolder.toLowerCase(),'areas/паукообразные',
  ];
  return !managed.any((path)=>normalized==path||normalized.startsWith('$path/'));
}

List<String> quickNoteFolders(Iterable<ParsedNote> notes){
  final names=<String,Set<String>>{};
  for(final note in notes){
    if(!note.document.isMarkdown||!workspaceNoteVisible(note))continue;
    final path=note.document.path;
    if(path.contains('\\'))continue;
    var slash=path.indexOf('/');
    while(slash>0){
      final folder=path.substring(0,slash);
      if(quickNoteFolderAllowed(folder)){
        names.putIfAbsent(folder.toLowerCase(),()=>{}).add(folder);
      }else{
        // A protected parent cannot have an ordinary child.
        break;
      }
      slash=path.indexOf('/',slash+1);
    }
  }
  final ambiguous=names.entries.where((entry)=>entry.value.length>1).map((entry)=>entry.key).toSet();
  final folders=names.entries.where((entry)=>entry.value.length==1&&
      entry.key!=quickNoteInbox.toLowerCase()&&
      !ambiguous.any((parent)=>entry.key.startsWith('$parent/'))).map((entry)=>entry.value.single).toList()
      ..sort((a,b)=>a.toLowerCase().compareTo(b.toLowerCase()));
  return List.unmodifiable([quickNoteInbox,...folders]);
}


String normalizeCaptureTitle(String title) {
  final value = title
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return String.fromCharCodes(value.runes.take(quickNoteMaxTitle));
}

String suggestCaptureTitle(String subject, String text) {
  final explicit = normalizeCaptureTitle(subject);
  if (explicit.isNotEmpty) return explicit;
  for (final line in text.split(RegExp(r'[\r\n]+'))) {
    final value = normalizeCaptureTitle(line);
    if (value.isNotEmpty) return value;
  }
  return '';
}

/// The input is kept verbatim in a text fence which cannot be closed by
/// existing backticks. This prevents received content from becoming a script,
/// transclusion or DataviewJS block when later opened in Obsidian.
String literalCapturedText(String body) {
  var length = 3;
  for (final match in RegExp(r'`+').allMatches(body)) {
    final next = match.group(0)!.length + 1;
    if (next > length) length = next;
  }
  final fence = '`' * length;
  return '${fence}text\n$body\n$fence';
}

class QuickNoteDraft {
  QuickNoteDraft({
    required String title,
    required this.body,
    required this.created,
    this.shared = false,
    this.folder = quickNoteInbox,
  }) : title = normalizeCaptureTitle(title) {
    if(!quickNoteFolderAllowed(folder))throw const FormatException('Недопустимая папка заметки');
  }

  final String title;
  final String body;
  final DateTime created;
  final bool shared;
  final String folder;

  String get path {
    final cleaned = title
        .replaceAll(RegExp(r'[<>:"/\\|?*#^\[\]]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    final safe = String.fromCharCodes(cleaned.runes.take(60));
    final basename = safe.isEmpty ? 'Заметка' : safe;
    return '$folder/$basename-${lifeNewId(created)}.md';
  }

  String get markdown {
    final heading = shared
        ? title.replaceAllMapped(
            RegExp(r'[\\`*_{}\[\]<>#!|~]'),
            (m) => '\\${m[0]}',
          )
        : title;
    return lifeMarkdown(
      {
        'type': 'note',
        'title': title,
        'created': created.toUtc().toIso8601String(),
        if (shared) 'capture_source': 'android-share',
      },
      heading,
      shared ? literalCapturedText(body) : body,
    );
  }
}
