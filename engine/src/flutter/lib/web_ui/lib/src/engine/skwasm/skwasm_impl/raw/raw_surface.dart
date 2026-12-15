// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

@DefaultAsset('skwasm')
library skwasm_impl;

import 'dart:ffi';

import 'package:ui/src/engine/skwasm/skwasm_impl.dart';

// libskwasm.so の Surface。呼んだスレッドで同期に描き、結果をピクセル列
// （RGBA 8888・premul・sRGB）に残す。skwasm/surface.cc を参照。

final class RawSurface extends Opaque {}

typedef SurfaceHandle = Pointer<RawSurface>;

@Native<SurfaceHandle Function()>(symbol: 'surface_create', isLeaf: true)
external SurfaceHandle surfaceCreate();

@Native<Void Function(SurfaceHandle)>(symbol: 'surface_destroy', isLeaf: true)
external void surfaceDestroy(SurfaceHandle surface);

/// 大きさを変える。成功すれば true。
@Native<Bool Function(SurfaceHandle, Int, Int)>(symbol: 'surface_setSize', isLeaf: true)
external bool surfaceSetSize(SurfaceHandle surface, int width, int height);

@Native<Void Function(SurfaceHandle, Int)>(
  symbol: 'surface_setResourceCacheLimitBytes',
  isLeaf: true,
)
external void surfaceSetResourceCacheLimitBytes(SurfaceHandle surface, int bytes);

/// [pictures] を順に重ねて描き、結果をピクセル列に残す。描けたら true
/// （大きさが 0 のときは false）。
@Native<Bool Function(SurfaceHandle, Pointer<PictureHandle>, Int)>(
  symbol: 'surface_renderPictures',
  isLeaf: true,
)
external bool surfaceRenderPictures(
  SurfaceHandle surface,
  Pointer<PictureHandle> pictures,
  int count,
);

/// [image] を [format]（ui.ImageByteFormat の index）で書き出した SkData を返す。
/// 失敗すれば nullptr。受け取った側が skDataDispose で手放す。
@Native<SkDataHandle Function(SurfaceHandle, ImageHandle, Int)>(
  symbol: 'surface_rasterizeImage',
  isLeaf: true,
)
external SkDataHandle surfaceRasterizeImage(SurfaceHandle handle, ImageHandle image, int format);

/// 描画先のピクセル列の先頭。大きさが 0 なら nullptr。
@Native<Pointer<Uint8> Function(SurfaceHandle)>(symbol: 'surface_getPixels', isLeaf: true)
external Pointer<Uint8> surfaceGetPixels(SurfaceHandle surface);

@Native<Int Function(SurfaceHandle)>(symbol: 'surface_getWidth', isLeaf: true)
external int surfaceGetWidth(SurfaceHandle surface);

@Native<Int Function(SurfaceHandle)>(symbol: 'surface_getHeight', isLeaf: true)
external int surfaceGetHeight(SurfaceHandle surface);

@Native<Size Function(SurfaceHandle)>(symbol: 'surface_getRowBytes', isLeaf: true)
external int surfaceGetRowBytes(SurfaceHandle surface);
