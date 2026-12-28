import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: implementation_imports
import 'package:xterm/src/ui/paragraph_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  dynamic layout(ParagraphCache cache, int key) => cache.performAndCacheLayout(
    'a',
    const TextStyle(fontSize: 12),
    TextScaler.noScaling,
    key,
  );

  test('evicts and disposes entries that are no longer used', () {
    final cache = ParagraphCache(8);
    final unused = layout(cache, 0);
    final used = layout(cache, 1);
    for (var key = 2; key < 40; key++) {
      layout(cache, key);
      expect(cache.getLayoutFromCache(1), same(used));
      expect(cache.length, lessThanOrEqualTo(8));
    }
    expect(cache.getLayoutFromCache(0), isNull);
    expect(unused.debugDisposed, isTrue);
    expect(used.debugDisposed, isFalse);
  });

  test('disposes replaced and cleared entries', () {
    final cache = ParagraphCache(8);
    final first = layout(cache, 1);
    final second = layout(cache, 1);
    expect(first.debugDisposed, isTrue);
    expect(cache.getLayoutFromCache(1), same(second));
    cache.clear();
    expect(second.debugDisposed, isTrue);
    expect(cache.length, 0);
  });
}
