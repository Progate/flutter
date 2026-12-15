// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// 上流の engine/frame_service.dart を元に、requestAnimationFrame の代わりに
// dart:async の Timer（dart2wasm の standalone では dart.scheduleOnce）で
// フレームを回すもの。窓の vsync につなぐまでは、前のフレームから
// [kFrameInterval] 空けて次のフレームを出す。

import 'dart:async';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

/// フレームの間隔（60 Hz）。
const Duration kFrameInterval = Duration(microseconds: 16667);

class FrameService {
  FrameService();

  static FrameService get instance => _instance ??= FrameService();
  static FrameService? _instance;

  final Stopwatch _clock = Stopwatch()..start();
  Duration? _lastFrameTime;

  ui.FrameData get frameData => _frameData;
  ui.FrameData _frameData = const ui.FrameData();

  bool get isFrameScheduled => _isFrameScheduled;
  bool _isFrameScheduled = false;

  bool get isRenderingFrame => _isRenderingFrame;
  bool _isRenderingFrame = false;

  ui.VoidCallback? onFinishedRenderingFrame;

  void scheduleFrame() {
    if (_isFrameScheduled) {
      return;
    }
    _isFrameScheduled = true;

    var delay = Duration.zero;
    final Duration? last = _lastFrameTime;
    if (last != null) {
      final Duration sinceLast = _clock.elapsed - last;
      if (sinceLast < kFrameInterval) {
        delay = kFrameInterval - sinceLast;
      }
    }
    Timer(delay, () {
      // 描いている途中で次のフレームを求められても受けられるよう、先に戻す。
      _isFrameScheduled = false;
      final Duration now = _clock.elapsed;
      _lastFrameTime = now;
      try {
        _isRenderingFrame = true;
        _frameData = ui.FrameData(frameNumber: _frameData.frameNumber + 1);
        _renderFrame(now);
      } finally {
        _isRenderingFrame = false;
        onFinishedRenderingFrame?.call();
      }
    });
  }

  void scheduleWarmUpFrame({
    required ui.VoidCallback beginFrame,
    required ui.VoidCallback drawFrame,
  }) {
    // 2 つのコールバックの間でマイクロタスクを流すため、Timer を分ける。
    Timer.run(() {
      _isRenderingFrame = true;
      _frameData = ui.FrameData(frameNumber: _frameData.frameNumber + 1);
      try {
        beginFrame();
      } finally {
        _isRenderingFrame = false;
      }
    });

    Timer.run(() {
      _isRenderingFrame = true;
      try {
        drawFrame();
      } finally {
        _isRenderingFrame = false;
        onFinishedRenderingFrame?.call();
      }
    });
  }

  void _renderFrame(Duration frameTime) {
    FrameTimingRecorder.recordCurrentFrameNumber(_frameData.frameNumber);
    FrameTimingRecorder.recordCurrentFrameVsync();
    FrameTimingRecorder.recordCurrentFrameBuildStart();

    final EnginePlatformDispatcher dispatcher = EnginePlatformDispatcher.instance;
    if (dispatcher.onBeginFrame != null) {
      dispatcher.invokeOnBeginFrame(frameTime);
    }
    if (dispatcher.onFrameDataChanged != null) {
      dispatcher.invokeOnFrameDataChanged();
    }
    if (dispatcher.onDrawFrame != null) {
      dispatcher.invokeOnDrawFrame();
    }
  }
}
