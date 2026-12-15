// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// BrowserOS の描画先と、描いた結果を窓に出す口。
//
// 上流の engine/compositing/ は、描画先を OffscreenCanvas・WebGL に置いて
// ImageBitmap で HTML の canvas に写す。BrowserOS の skwasm は CPU で描き、
// 結果を線形メモリーのピクセル列に残すので、それを [FramePresenter] が
// 窓（windowserver）に渡す。

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

/// 描いた結果のピクセル列（RGBA 8888・premul・sRGB）。
///
/// [pixels] は描画先が持つ線形メモリーの領域を指す。次にその描画先で描くか
/// 大きさを変えるまで有効。
class RenderedPixels {
  const RenderedPixels({
    required this.pixels,
    required this.width,
    required this.height,
    required this.rowBytes,
  });

  final Pointer<Uint8> pixels;
  final int width;
  final int height;
  final int rowBytes;

  /// ピクセル列を Dart の [Uint8List] として見る（写さない）。
  Uint8List asTypedList() => pixels.asTypedList(rowBytes * height);
}

/// 描画先。
abstract class Surface {
  /// [pictures] を順に重ねて [size] の大きさで描く。描けなければ null。
  RenderedPixels? renderPictures(List<ui.Picture> pictures, BitmapSize size);

  /// Converts a `ui.Image` into a `ByteData` object in the specified format.
  Future<ByteData?> rasterizeImage(ui.Image image, ui.ImageByteFormat format);

  /// Sets the maximum number of bytes for the resource cache.
  void setSkiaResourceCacheMaxBytes(int bytes);

  /// Disposes of the surface and its resources.
  void dispose();
}

/// 描いた結果を窓に出す役。窓をつなぐ側が [framePresenter] を差し替える。
abstract class FramePresenter {
  void present(EngineFlutterView view, RenderedPixels pixels);
}

/// 窓がつながるまでの [FramePresenter]。出したフレームを数えるだけ。
class StubFramePresenter implements FramePresenter {
  int presentedFrameCount = 0;

  @override
  void present(EngineFlutterView view, RenderedPixels pixels) {
    presentedFrameCount++;
  }
}

FramePresenter framePresenter = StubFramePresenter();
