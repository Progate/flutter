// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/src/engine/skwasm/skwasm_impl.dart';
import 'package:ui/ui.dart' as ui;

/// libskwasm.so の Surface を包む。
///
/// BrowserOS の skwasm は呼んだスレッドで同期に CPU で描き、結果をピクセル列
/// （RGBA 8888・premul・sRGB）に残す。描いたピクセル列を窓へ出すのは
/// [FramePresenter] の役目。
class SkwasmSurface implements Surface {
  SkwasmSurface() : handle = surfaceCreate();

  final SurfaceHandle handle;
  BitmapSize _currentSize = const BitmapSize(0, 0);

  void _setSize(BitmapSize size) {
    if (_currentSize == size) {
      return;
    }
    if (!surfaceSetSize(handle, size.width, size.height)) {
      throw StateError('Failed to resize the skwasm surface to $size.');
    }
    _currentSize = size;
  }

  @override
  RenderedPixels? renderPictures(List<ui.Picture> pictures, BitmapSize size) {
    _setSize(size);
    final bool rendered = withStackScope((StackScope scope) {
      final Pointer<PictureHandle> pictureHandles = scope
          .allocPointerArray(pictures.length)
          .cast<PictureHandle>();
      for (var i = 0; i < pictures.length; i++) {
        pictureHandles[i] = (pictures[i] as SkwasmPicture).handle;
      }
      return surfaceRenderPictures(handle, pictureHandles, pictures.length);
    });
    if (!rendered) {
      return null;
    }
    final Pointer<Uint8> pixels = surfaceGetPixels(handle);
    if (pixels == nullptr) {
      return null;
    }
    return RenderedPixels(
      pixels: pixels,
      width: surfaceGetWidth(handle),
      height: surfaceGetHeight(handle),
      rowBytes: surfaceGetRowBytes(handle),
    );
  }

  @override
  Future<ByteData?> rasterizeImage(ui.Image image, ui.ImageByteFormat format) async {
    final SkwasmImage skwasmImage;
    if (image case EngineImage(backendImage: final SkwasmImage delegate)) {
      skwasmImage = delegate;
    } else {
      throw ArgumentError('The image being rasterized must be a Skwasm image.');
    }

    final SkDataHandle dataHandle = surfaceRasterizeImage(
      handle,
      skwasmImage.handle,
      format.index,
    );
    if (dataHandle == nullptr) {
      return null;
    }
    final int byteCount = skDataGetSize(dataHandle);
    final Pointer<Uint8> dataPointer = skDataGetConstPointer(dataHandle).cast<Uint8>();
    final output = Uint8List.fromList(dataPointer.asTypedList(byteCount));
    skDataDispose(dataHandle);

    if (format == ui.ImageByteFormat.rawStraightRgba) {
      unpremultiplyRawRgba(output);
    }
    return ByteData.sublistView(output);
  }

  @override
  void setSkiaResourceCacheMaxBytes(int bytes) {
    surfaceSetResourceCacheLimitBytes(handle, bytes);
  }

  @override
  void dispose() {
    surfaceDestroy(handle);
  }
}
