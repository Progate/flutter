// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// 傾きの装置（windowserver の `motion`）を、sensors_plus のチャンネルで渡す。
//
// BrowserOS のアプリはプラグインの登録（registrant）を持たないので、sensors_plus は既定の
// MethodChannelSensors のまま、次のチャンネルを使う。
//
// | チャンネル | 渡すもの |
// | --- | --- |
// | `dev.fluttercommunity.plus/sensors/method` | サンプリングの間隔（setAccelerationSamplingPeriod など）。受けるだけ |
// | `dev.fluttercommunity.plus/sensors/accelerometer`（EventChannel） | 重力を含む加速度 `[x, y, z, 時刻(µs)]`（m/s²） |
// | `dev.fluttercommunity.plus/sensors/gyroscope`（EventChannel） | X/Y/Z 軸まわりの回転速度 `[x, y, z, 時刻(µs)]`（rad/s） |
//
// windowserver が運ぶのは、焦点のある窓への重力込みの加速度（m/s² の µ 単位）と、回転速度（deg/s の µ 単位）
// だけである（→ packages/browser-os の windowserver/protocol.ts の `motion`）。重力を抜いた加速度
// （user_accel）・地磁気・気圧の装置は無いので、それらのチャンネルには答えない（フレームワークには
// MissingPluginException になる）。

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

/// windowserver の `motion` の 1 通（単位をほどいたもの）。
class MotionSample {
  const MotionSample({
    required this.x,
    required this.y,
    required this.z,
    required this.rx,
    required this.ry,
    required this.rz,
  });

  /// 重力を含む加速度（m/s²）
  final double x;
  final double y;
  final double z;

  /// X/Y/Z 軸まわりの回転速度（deg/s）
  final double rx;
  final double ry;
  final double rz;
}

/// sensors_plus のチャンネルを受ける係。
class SensorsHandler {
  static const String methodChannel = 'dev.fluttercommunity.plus/sensors/method';
  static const String accelerometerChannel = 'dev.fluttercommunity.plus/sensors/accelerometer';
  static const String gyroscopeChannel = 'dev.fluttercommunity.plus/sensors/gyroscope';

  /// 聞かれているイベントのチャンネル（EventChannel の listen から cancel まで）
  final Set<String> _listening = <String>{};

  /// [name] がこの係のチャンネルなら受けて true。
  bool handleMessage(String name, ByteData? data, ui.PlatformMessageResponseCallback? callback) {
    switch (name) {
      case methodChannel:
        // 間隔は装置（ホスト）が決めるので、受けたことだけ返す。答えないと sensors_plus が
        // await せずに投げた呼び出しが MissingPluginException で落ちる
        EnginePlatformDispatcher.instance.replyToPlatformMessage(callback, standardCodec.encodeSuccessEnvelope(null));
        return true;
      case accelerometerChannel:
      case gyroscopeChannel:
        final MethodCall call = standardCodec.decodeMethodCall(data);
        switch (call.method) {
          case 'listen':
            _listening.add(name);
          case 'cancel':
            _listening.remove(name);
        }
        EnginePlatformDispatcher.instance.replyToPlatformMessage(callback, standardCodec.encodeSuccessEnvelope(null));
        return true;
    }
    return false;
  }

  /// windowserver の `motion` を、聞かれているチャンネルへ流す。
  void handleMotion(MotionSample sample) {
    if (_listening.isEmpty) {
      return;
    }
    final double timestamp = DateTime.now().microsecondsSinceEpoch.toDouble();
    if (_listening.contains(accelerometerChannel)) {
      _send(accelerometerChannel, <double>[sample.x, sample.y, sample.z, timestamp]);
    }
    if (_listening.contains(gyroscopeChannel)) {
      const double toRadians = math.pi / 180;
      _send(gyroscopeChannel, <double>[sample.rx * toRadians, sample.ry * toRadians, sample.rz * toRadians, timestamp]);
    }
  }

  void _send(String name, List<double> event) {
    EnginePlatformDispatcher.instance.invokeOnPlatformMessage(
      name,
      standardCodec.encodeSuccessEnvelope(event),
      (_) {},
    );
  }
}
