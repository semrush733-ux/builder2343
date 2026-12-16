/// A JSON object from the website API.
typedef Json = Map<String, dynamic>;

/// Safe readers for API answers.
extension JsonRead on Map<String, dynamic> {
  /// Text (empty when missing).
  String s(String key) {
    final v = this[key];
    return v == null ? '' : '$v';
  }

  /// Whole number (0 when missing).
  int n(String key) {
    final v = this[key];
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  /// True only for `true`.
  bool b(String key) => this[key] == true;

  /// Nested object, or null.
  Json? o(String key) {
    final v = this[key];
    return v is Map ? Map<String, dynamic>.from(v) : null;
  }

  /// List of objects.
  List<Json> list(String key) {
    final v = this[key];
    if (v is! List) return <Json>[];
    return [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)];
  }

  /// List of texts.
  List<String> texts(String key) {
    final v = this[key];
    if (v is! List) return <String>[];
    return [for (final e in v) '$e'];
  }

  /// "Rs 2,000" from a money object.
  String money(String key) => o(key)?.s('label') ?? '';

  /// Amount from a money object.
  int amount(String key) => o(key)?.n('value') ?? 0;

  /// "8 Dec 2026" from a date object.
  String date(String key) => o(key)?.s('label') ?? '';

  /// "2026-12-08" from a date object.
  String dateValue(String key) => o(key)?.s('value') ?? '';
}
