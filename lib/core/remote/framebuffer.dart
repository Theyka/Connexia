import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// A mutable RGBA framebuffer that decodes to a [ui.Image] for painting.
///
/// Clients push rectangle updates with [apply] and call [flush] once per batch;
/// decoding is coalesced so a burst of rectangles results in a single image.
class Framebuffer extends ChangeNotifier {
  Framebuffer(this.width, this.height)
    : _pixels = Uint8List(width * height * 4);

  int width;
  int height;

  Uint8List _pixels;
  ui.Image? _image;
  bool _dirty = false;
  Timer? _decodeTimer;
  bool _decoding = false;
  bool _disposed = false;
  bool _visible = true;

  Uint8List get pixels => _pixels;
  ui.Image? get image => _image;

  void resize(int w, int h) {
    if (w <= 0 || h <= 0 || (w == width && h == height)) return;
    width = w;
    height = h;
    _pixels = Uint8List(w * h * 4);
    _dirty = true;
    _scheduleDecode();
  }

  /// Copy a tightly packed RGBA [src] rectangle into the framebuffer.
  void apply(int x, int y, int w, int h, Uint8List src) {
    if (w <= 0 || h <= 0) return;
    if (src.length < w * h * 4) return;
    final clip = _clip(x, y, w, h);
    if (clip == null) return;
    final rowBytes = (clip.right - clip.left) * 4;
    for (var dy = clip.top; dy < clip.bottom; dy++) {
      final dstStart = (dy * width + clip.left) * 4;
      final srcStart = ((dy - y) * w + (clip.left - x)) * 4;
      _pixels.setRange(dstStart, dstStart + rowBytes, src, srcStart);
    }
    _dirty = true;
  }

  /// The part of a rectangle that lies inside the framebuffer, as absolute
  /// coordinates with exclusive right/bottom, or `null` when there is none.
  ({int left, int top, int right, int bottom})? _clip(
    int x,
    int y,
    int w,
    int h,
  ) {
    final left = math.max(x, 0);
    final top = math.max(y, 0);
    final right = math.min(x + w, width);
    final bottom = math.min(y + h, height);
    if (left >= right || top >= bottom) return null;
    return (left: left, top: top, right: right, bottom: bottom);
  }

  /// Return a tightly packed RGBA copy of the requested region. Anything
  /// outside the framebuffer is left transparent.
  Uint8List copyRegion(int x, int y, int w, int h) {
    if (w <= 0 || h <= 0) return Uint8List(0);
    final out = Uint8List(w * h * 4);
    final clip = _clip(x, y, w, h);
    if (clip == null) return out;
    final rowBytes = (clip.right - clip.left) * 4;
    for (var sy = clip.top; sy < clip.bottom; sy++) {
      final srcStart = (sy * width + clip.left) * 4;
      final dstStart = ((sy - y) * w + (clip.left - x)) * 4;
      out.setRange(dstStart, dstStart + rowBytes, _pixels, srcStart);
    }
    return out;
  }

  /// Replace the whole framebuffer contents with [src] (tightly packed RGBA).
  void replace(Uint8List src) {
    if (src.length < _pixels.length) return;
    _pixels.setRange(0, _pixels.length, src, 0);
    _dirty = true;
  }

  /// Schedule a decode of the accumulated changes.
  void flush() {
    if (!_dirty) return;
    _scheduleDecode();
  }

  /// Controls whether this framebuffer is currently on screen.
  ///
  /// Background sessions keep accumulating pixels via [apply], but decoding a
  /// full frame to a [ui.Image] is expensive; doing it for every open remote
  /// session (even the ones that are not visible) saturates the UI isolate and
  /// freezes the app. When the buffer becomes visible again the pending changes
  /// are decoded immediately.
  void setVisible(bool visible) {
    if (_visible == visible || _disposed) return;
    _visible = visible;
    if (_visible && _dirty) _scheduleDecode();
  }

  void _scheduleDecode() {
    if (_disposed) return;
    // Skip decoding while off screen; [setVisible] picks the pending changes
    // back up. Decode as soon as the event loop turns: the Rust engine already
    // coalesces updates on a 16ms cadence, so adding another timer here only
    // introduced up to 16ms of extra display latency per frame. If a decode is
    // already in flight it will pick up the new changes when it completes.
    if (!_visible) return;
    _decodeTimer ??= Timer(Duration.zero, _decodeNow);
  }

  void _decodeNow() {
    _decodeTimer = null;
    if (_disposed || _decoding || !_dirty) return;
    _dirty = false;
    _decoding = true;
    final buffer = Uint8List.fromList(_pixels);
    ui.decodeImageFromPixels(buffer, width, height, ui.PixelFormat.rgba8888, (
      image,
    ) {
      _decoding = false;
      if (_disposed) {
        image.dispose();
        return;
      }
      final old = _image;
      _image = image;
      old?.dispose();
      notifyListeners();
      if (_dirty) _scheduleDecode();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _decodeTimer?.cancel();
    _image?.dispose();
    _image = null;
    super.dispose();
  }
}
