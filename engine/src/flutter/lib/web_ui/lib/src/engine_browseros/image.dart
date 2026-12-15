// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// 上流の engine/primitives/image.dart・engine/image_decoder.dart を元に、ブラウザーの
// 画像（HTMLImageElement・ImageBitmap・VideoFrame）を元にする経路を外したもの。

import 'dart:async';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

/// An engine-specific implementation of the [ui.Image] interface.
///
/// This class acts as a frontend representation of an image, delegating its
/// underlying graphics resources to a [BackendImage] while managing lifecycle
/// state and reference counting.
class EngineImage implements ui.Image, StackTraceDebugger {
  /// Creates an [EngineImage] wrapping a [BackendImage].
  EngineImage(BackendImage backendImage, this.width, this.height) {
    // Wrap the backend image in a reference-counted box.
    box = CountedRef<EngineImage, BackendImage>(
      backendImage,
      this,
      'BackendImage',
      onDispose: (BackendImage backendImage) => backendImage.dispose(),
      onDisposed: (EngineImage image) {
        ui.Image.onDispose?.call(image);
      },
    );
    // Initialize the debug stack trace.
    _init();
    // Notify the creation listeners.
    ui.Image.onCreate?.call(this);
  }

  /// Creates a clone of an existing [EngineImage] sharing the same [box].
  ///
  /// Increments the reference count of the [box].
  EngineImage.cloneOf(this.box, this.width, this.height) {
    // Initialize the debug stack trace.
    _init();
    // Reference the shared box.
    box.ref(this);
  }

  // Initialize debug fields, such as capturing the stack trace when the image is created.
  void _init() {
    assert(() {
      _debugStackTrace = StackTrace.current;
      return true;
    }());
  }

  @override
  StackTrace get debugStackTrace => _debugStackTrace;
  late StackTrace _debugStackTrace;

  /// The reference-counted box containing the [BackendImage].
  late final CountedRef<EngineImage, BackendImage> box;

  /// The underlying [BackendImage] managed by this [EngineImage].
  BackendImage get backendImage => box.nativeObject;

  @override
  final int width;

  @override
  final int height;

  // Track whether this image has been disposed to prevent double disposal and use-after-free bugs.
  bool _disposed = false;

  // Helper method used in assertions to check if the image has already been disposed.
  bool _debugCheckIsNotDisposed() {
    assert(!_disposed, 'This image has been disposed.');
    return true;
  }

  @override
  void dispose() {
    assert(!_disposed, 'Cannot dispose an image that has already been disposed.');

    // Protect against double disposal in release mode by returning early.
    if (_disposed) {
      return;
    }
    _disposed = true;
    box.unref(this);
  }

  @override
  bool get debugDisposed {
    bool? result;
    assert(() {
      result = _disposed;
      return true;
    }());
    if (result != null) {
      return result!;
    }
    throw StateError('Image.debugDisposed is only available when asserts are enabled.');
  }

  @override
  EngineImage clone() {
    assert(_debugCheckIsNotDisposed());
    return EngineImage.cloneOf(box, width, height);
  }

  @override
  bool isCloneOf(ui.Image other) {
    assert(_debugCheckIsNotDisposed());
    return other is EngineImage && other.backendImage.isCloneOf(backendImage);
  }

  @override
  List<StackTrace>? debugGetOpenHandleStackTraces() => box.debugGetStackTraces();

  @override
  ui.ColorSpace get colorSpace => ui.ColorSpace.sRGB;

  @override
  Future<ByteData?> toByteData({ui.ImageByteFormat format = ui.ImageByteFormat.rawRgba}) async {
    if (_disposed) {
      throw StateError('Cannot call toByteData on a disposed image.');
    }

    // Clone the image to prevent use-after-free vulnerabilities.
    // If the image is disposed by the user during asynchronous bounds of this method,
    // cloneImage holds a separate reference on the underlying box, keeping the backend
    // pointers fully alive and valid until this method completes.
    final EngineImage cloneImage = clone();
    try {
      // libskwasm.so の Surface で書き出す（PNG も含む）。
      return await renderer.pictureToImageSurface.rasterizeImage(cloneImage, format);
    } finally {
      cloneImage.dispose();
    }
  }

  @override
  String toString() {
    assert(_debugCheckIsNotDisposed());
    return '[$width\u00D7$height]';
  }
}

/// Data for a single frame of an animated image.
class AnimatedImageFrameInfo implements ui.FrameInfo {
  AnimatedImageFrameInfo(this.duration, this.image);

  @override
  final Duration duration;

  @override
  final ui.Image image;
}

// Wraps another codec and resizes each output image.
class ResizingCodec implements ui.Codec {
  ResizingCodec(this.delegate, {this.targetWidth, this.targetHeight, this.allowUpscaling = true});

  final ui.Codec delegate;
  final int? targetWidth;
  final int? targetHeight;
  final bool allowUpscaling;

  @override
  void dispose() => delegate.dispose();

  @override
  int get frameCount => delegate.frameCount;

  @override
  Future<ui.FrameInfo> getNextFrame() async {
    final ui.FrameInfo frameInfo = await delegate.getNextFrame();
    return AnimatedImageFrameInfo(
      frameInfo.duration,
      scaleImage(
        frameInfo.image,
        targetWidth: targetWidth,
        targetHeight: targetHeight,
        allowUpscaling: allowUpscaling,
      ),
    );
  }

  ui.Image scaleImage(
    ui.Image image, {
    int? targetWidth,
    int? targetHeight,
    bool allowUpscaling = true,
  }) => scaleImageIfNeeded(
    image,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
    allowUpscaling: allowUpscaling,
  );

  @override
  int get repetitionCount => delegate.repetitionCount;
}

BitmapSize? scaledImageSize(int width, int height, int? targetWidth, int? targetHeight) {
  if (targetWidth == width && targetHeight == height) {
    // Not scaled
    return null;
  }
  if (targetWidth == null) {
    if (targetHeight == null || targetHeight == height) {
      // Not scaled.
      return null;
    }
    targetWidth = (width * targetHeight / height).round();
  } else if (targetHeight == null) {
    if (targetWidth == width) {
      // Not scaled.
      return null;
    }
    targetHeight = (height * targetWidth / width).round();
  }
  return BitmapSize(targetWidth, targetHeight);
}

ui.Image scaleImageIfNeeded(
  ui.Image image, {
  int? targetWidth,
  int? targetHeight,
  bool allowUpscaling = true,
}) {
  final int width = image.width;
  final int height = image.height;
  final BitmapSize? scaledSize = scaledImageSize(width, height, targetWidth, targetHeight);
  if (scaledSize == null) {
    return image;
  }
  if (!allowUpscaling && (scaledSize.width > width || scaledSize.height > height)) {
    return image;
  }

  final outputRect = ui.Rect.fromLTWH(
    0,
    0,
    scaledSize.width.toDouble(),
    scaledSize.height.toDouble(),
  );
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, outputRect);

  canvas.drawImageRect(
    image,
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    outputRect,
    ui.Paint(),
  );
  final ui.Picture picture = recorder.endRecording();
  final ui.Image finalImage = picture.toImageSync(scaledSize.width, scaledSize.height);
  picture.dispose();
  image.dispose();
  return finalImage;
}

/// Thrown when the web engine fails to decode an image, either due to a
/// network issue, corrupted image contents, or missing codec.
class ImageCodecException implements Exception {
  ImageCodecException(this._message);

  final String _message;

  @override
  String toString() => 'ImageCodecException: $_message';
}

class SingleFrameInfo implements ui.FrameInfo {
  SingleFrameInfo(this.image);

  @override
  Duration get duration => Duration.zero;

  @override
  final ui.Image image;
}

/// Mutates the [pixels] in-place, converting them from premultiplied alpha
/// RGBA layout to straight/unpremultiplied RGBA layout.
void unpremultiplyRawRgba(Uint8List pixels) {
  assert(pixels.length % 4 == 0, 'Pixel buffer length must be a multiple of 4.');
  for (var i = 0; i < pixels.length; i += 4) {
    final int a = pixels[i + 3];
    if (a == 0) {
      pixels[i] = 0;
      pixels[i + 1] = 0;
      pixels[i + 2] = 0;
    } else if (a < 255) {
      // Divide the color channel by the alpha value to unpremultiply it.
      // Adding 'a ~/ 2' (half the divisor) before dividing by 'a' performs
      // correct integer rounding to the nearest integer instead of truncating,
      // which prevents color-channel drift and banding.
      pixels[i] = ((pixels[i] * 255 + a ~/ 2) ~/ a).clamp(0, 255);
      pixels[i + 1] = ((pixels[i + 1] * 255 + a ~/ 2) ~/ a).clamp(0, 255);
      pixels[i + 2] = ((pixels[i + 2] * 255 + a ~/ 2) ~/ a).clamp(0, 255);
    }
  }
}
