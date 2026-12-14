import 'package:flutter_test/flutter_test.dart';
import 'package:b1gtv/stream_lang.dart';

void main() {
  test('language comes from the category name or a tag in the title', () {
    expect(languageOf('Hindi Movies', 'Some Film'), 'Hindi');
    expect(languageOf('2025 Movies', '|UR| Some Film'), 'Urdu');
    expect(languageOf('2025 Movies', 'Some Film (Punjabi)'), 'Punjabi');
    expect(languageOf('2025 Movies', 'French Kiss'), isNull);
  });
}
