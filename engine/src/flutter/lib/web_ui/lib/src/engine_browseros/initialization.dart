// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// BrowserOS のエンジンの起こし方。
//
// ウェブ版は flutter_bootstrap.js が JS から `bootstrapEngine` を呼んでエンジンを
// 起こしてから main を走らせる。BrowserOS ではアプリの main がそのまま走る
// （アプリごとの JS は無い）ので、`PlatformDispatcher.instance` を最初に
// 触ったときに [initializeEngine] でエンジンを起こす。

import 'dart:async';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

/// The mode the app is running in.
/// Keep these in sync with the same constants on the framework-side under foundation/constants.dart.
const bool kReleaseMode = bool.fromEnvironment('dart.vm.product');

/// A constant that is true if the application was compiled in profile mode.
const bool kProfileMode = bool.fromEnvironment('dart.vm.profile');

/// A constant that is true if the application was compiled in debug mode.
const bool kDebugMode = !kReleaseMode && !kProfileMode;

/// Returns mode of the app is running in as a string.
String get buildMode => kReleaseMode
    ? 'release'
    : kProfileMode
    ? 'profile'
    : 'debug';

/// A benchmark metric that includes frame-related computations prior to
/// submitting layer and picture operations to the underlying renderer.
const String kProfilePrerollFrame = 'preroll_frame';

/// A benchmark metric that includes submitting layer and picture information
/// to the renderer.
const String kProfileApplyFrame = 'apply_frame';

final List<ui.VoidCallback> _hotRestartListeners = <ui.VoidCallback>[];

/// Requests that [listener] is called just before hot restarting the app.
///
/// BrowserOS にはホットリスタートが無いので、呼ばれることは無い。
void registerHotRestartListener(ui.VoidCallback listener) {
  _hotRestartListeners.add(listener);
}

bool _engineInitialized = false;

/// エンジンを起こす。何度呼んでもよい。
///
/// フォントは FontManifest.json（と OS のフォント）から読み、読み終えたら
/// フレームワークに fontsChange を送る。
void initializeEngine() {
  if (_engineInitialized) {
    return;
  }
  _engineInitialized = true;
  connectWindow();
  unawaited(_loadAssetFonts());
}

Future<void> _loadAssetFonts() async {
  final AssetFontsResult result = await renderer.fontCollection.loadAssetFonts(
    readFontManifest(),
  );
  for (final FontLoadError error in result.fontFailures.values) {
    printWarning(error.message);
  }
  if (result.loadedFonts.isNotEmpty) {
    sendFontChangeMessage();
  }
}
