/// Quote a spreadsheet cell and force formula-like or leading control values
/// to literal text. CSV quoting alone does not prevent spreadsheet formulas.
String spreadsheetCsvCell(String source) {
  final dangerous = RegExp(r'^[\s\u0000-\u001f\u007f]*[=+\-@]').hasMatch(source) ||
      RegExp(r'^[\u0000-\u001f\u007f]').hasMatch(source);
  final safe = dangerous ? "'$source" : source;
  return '"${safe.replaceAll('"', '""')}"';
}
