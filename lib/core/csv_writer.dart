// CSV for spreadsheets (the console's «Экспорт»): «;» between cells (Excel
// in ru / uz / ky locales splits on it), CRLF between rows, a cell quoted
// when it holds the separator, a quote or a line break. A text cell that
// starts with = + - @ (or a tab / CR) gets a leading apostrophe, so a
// spreadsheet never runs it as a formula (store names and comments are
// typed by other people). Numbers are written as they are.
import 'dart:convert';

/// The table [rows] (the first one is the header) as CSV text.
String csvTable(List<List<Object?>> rows, {String separator = ';'}) =>
    rows.map((r) => r.map((c) => csvCell(c, separator: separator)).join(separator)).join('\r\n');

/// One cell: null is empty, numbers as digits, text escaped.
String csvCell(Object? v, {String separator = ';'}) {
  if (v == null) return '';
  if (v is num) return '$v';
  var s = '$v';
  if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
  if (s.contains(separator) || s.contains('"') || s.contains('\n') || s.contains('\r')) {
    s = '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

/// [csv] as UTF-8 with a byte order mark (Excel then reads Cyrillic and
/// the Uzbek ʻ correctly).
List<int> csvBytes(String csv) => utf8.encode('﻿$csv');
