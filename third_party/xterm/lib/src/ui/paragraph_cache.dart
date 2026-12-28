import 'dart:ui';

import 'package:flutter/widgets.dart';

/// A cache of laid out [Paragraph]s. This is used to avoid laying out the same
/// text multiple times, which is expensive.
///
/// Paragraphs hold native resources, so they are disposed as soon as they leave
/// the cache. That is safe even in the middle of a frame: drawing a paragraph
/// copies its glyphs into the canvas, which does not refer to it afterwards.
/// Callers must not keep a returned [Paragraph] beyond the next call, though.
class ParagraphCache {
  ParagraphCache(int maximumSize)
      : assert(maximumSize >= 2),
        _generationSize = maximumSize ~/ 2;

  /// Entries live in two generations. Once the recent one is full, it replaces
  /// the older one, whose remaining entries have not been used for at least
  /// that long. This approximates LRU eviction without having to reorder
  /// anything on a hit, which happens for every cell of every frame.
  final int _generationSize;
  Map<int, Paragraph> _recent = {};
  Map<int, Paragraph> _older = {};

  /// Returns a [Paragraph] for the given [key]. [key] is the same as the
  /// key argument to [performAndCacheLayout].
  Paragraph? getLayoutFromCache(int key) {
    final recent = _recent[key];
    if (recent != null) return recent;

    final older = _older.remove(key);
    if (older != null) _insert(key, older);
    return older;
  }

  void _insert(int key, Paragraph paragraph) {
    if (_recent.length >= _generationSize) {
      _disposeAll(_older);
      _older = _recent;
      _recent = {};
    }
    _recent[key] = paragraph;
  }

  static void _disposeAll(Map<int, Paragraph> paragraphs) {
    for (final paragraph in paragraphs.values) {
      paragraph.dispose();
    }
    paragraphs.clear();
  }

  /// Applies [style] and [textScaler] to [text] and lays it out to create
  /// a [Paragraph]. The [Paragraph] is cached and can be retrieved with the
  /// same [key] by calling [getLayoutFromCache].
  Paragraph performAndCacheLayout(
    String text,
    TextStyle style,
    TextScaler textScaler,
    int key,
  ) {
    final builder = ParagraphBuilder(style.getParagraphStyle());
    builder.pushStyle(style.getTextStyle(textScaler: textScaler));
    builder.addText(text);

    final paragraph = builder.build();
    paragraph.layout(ParagraphConstraints(width: double.infinity));

    _recent.remove(key)?.dispose();
    _older.remove(key)?.dispose();
    _insert(key, paragraph);
    return paragraph;
  }

  /// Clears the cache. This should be called when the same text and style
  /// pair no longer produces the same layout. For example, when a font is
  /// loaded.
  void clear() {
    _disposeAll(_recent);
    _disposeAll(_older);
  }

  /// Returns the number of [Paragraph]s in the cache.
  int get length {
    return _recent.length + _older.length;
  }
}
