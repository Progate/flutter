// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/src/engine/skwasm/skwasm_impl.dart';
import 'package:ui/ui.dart' as ui;

// 画像のデコードは、ブラウザーのデコーダーではなく libskwasm.so（Skia の
// コーデック）で行う。1 枚の画像は image_createFromEncoded、動く画像
// （GIF・WebP のアニメーション）は animatedImage_* を使う。

/// 動かない画像を 1 枚だけ持つコーデック。
class SkwasmImageDecoder implements ui.Codec {
  factory SkwasmImageDecoder(Uint8List imageData) {
    final SkDataHandle data = skDataCreate(imageData.length);
    try {
      copyBytesToNative(skDataGetPointer(data).cast<Uint8>(), imageData);
      final ImageHandle handle = imageCreateFromEncoded(data);
      if (handle == nullptr) {
        throw ImageCodecException('Failed to decode image data');
      }
      return SkwasmImageDecoder._(handle);
    } finally {
      skDataDispose(data);
    }
  }

  SkwasmImageDecoder._(this._handle);

  ImageHandle _handle;

  @override
  void dispose() {
    if (_handle != nullptr) {
      imageDispose(_handle);
      _handle = nullptr;
    }
  }

  @override
  int get frameCount => 1;

  @override
  int get repetitionCount => 0;

  @override
  Future<ui.FrameInfo> getNextFrame() async {
    if (_handle == nullptr) {
      throw StateError('Codec has been disposed.');
    }
    // 返す画像ごとに参照を足す。コーデックの側は dispose で手放す。
    imageRef(_handle);
    final image = EngineImage(SkwasmImage(_handle), imageGetWidth(_handle), imageGetHeight(_handle));
    return SingleFrameInfo(image);
  }
}

class SkwasmAnimatedImageDecoder implements ui.Codec {
  factory SkwasmAnimatedImageDecoder(Uint8List imageData, [int? width, int? height]) {
    final SkDataHandle data = skDataCreate(imageData.length);
    try {
      copyBytesToNative(skDataGetPointer(data).cast<Uint8>(), imageData);

      final AnimatedImageHandle handle = animatedImageCreate(data, width ?? 0, height ?? 0);
      return SkwasmAnimatedImageDecoder._(handle);
    } finally {
      skDataDispose(data);
    }
  }

  SkwasmAnimatedImageDecoder._(this.handle);

  AnimatedImageHandle handle;

  @override
  void dispose() {
    if (handle != nullptr) {
      animatedImageDispose(handle);
      handle = nullptr;
    }
  }

  @override
  int get frameCount {
    return animatedImageGetFrameCount(handle);
  }

  @override
  int get repetitionCount {
    return animatedImageGetRepetitionCount(handle);
  }

  @override
  Future<ui.FrameInfo> getNextFrame() async {
    final duration = Duration(
      milliseconds: animatedImageGetCurrentFrameDurationMilliseconds(handle),
    );

    final ImageHandle frameHandle = animatedImageGetCurrentFrame(handle);

    final image = EngineImage(
      SkwasmImage(frameHandle),
      imageGetWidth(frameHandle),
      imageGetHeight(frameHandle),
    );

    final ui.FrameInfo frameInfo = AnimatedImageFrameInfo(duration, image);
    return frameInfo;
  }
}
