// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// BrowserOS の FlutterView と Display。
//
// 上流の engine/window.dart・engine/display.dart は、ビューを HTML の要素に
// 載せて大きさ・DPR をブラウザーから取る。BrowserOS では、ビューは窓 1 つに
// 当たり、大きさと DPR は窓をつなぐ側（[EngineFlutterView.setPhysicalSize]）
// から入れる。窓がつながるまでは [kDefaultPhysicalSize] を使う。

import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

/// 窓の大きさが分かるまでの、ビューの物理ピクセルの大きさ。
const ui.Size kDefaultPhysicalSize = ui.Size(800, 600);

class EngineFlutterDisplay extends ui.Display {
  EngineFlutterDisplay({required this.id, required this.size, required this.refreshRate});

  /// BrowserOS の画面（1 つだけ）。
  static EngineFlutterDisplay get instance => _instance;
  static final EngineFlutterDisplay _instance = EngineFlutterDisplay(
    id: 0,
    size: kDefaultPhysicalSize,
    refreshRate: 60,
  );

  @override
  final int id;

  @override
  ui.Size size;

  @override
  final double refreshRate;

  @override
  double devicePixelRatio = 1.0;
}

/// BrowserOS の [ui.FlutterView]。窓 1 つに当たる。
class EngineFlutterView implements ui.FlutterView {
  EngineFlutterView(this.platformDispatcher, {required this.viewId, ui.Size? physicalSize})
    : _physicalSize = physicalSize ?? kDefaultPhysicalSize;

  @override
  final EnginePlatformDispatcher platformDispatcher;

  @override
  final int viewId;

  bool isDisposed = false;

  void dispose() {
    isDisposed = true;
  }

  @override
  void render(ui.Scene scene, {ui.Size? size}) {
    assert(!isDisposed, 'Trying to render a disposed EngineFlutterView.');
    if (size != null && size != _physicalSize) {
      // フレームワークが求めた大きさで描く（窓の大きさは窓をつなぐ側が決める）。
      _physicalSize = size;
    }
    platformDispatcher.render(scene, this);
  }

  @override
  void updateSemantics(ui.SemanticsUpdate update) {
    platformDispatcher.updateSemantics(update);
  }

  @override
  EngineFlutterDisplay get display => EngineFlutterDisplay.instance;

  @override
  double get devicePixelRatio => display.devicePixelRatio;

  @override
  ViewConstraints get physicalConstraints => ViewConstraints.tight(_physicalSize);

  @override
  ui.Size get physicalSize => _physicalSize;
  ui.Size _physicalSize;

  /// 窓の大きさ（物理ピクセル）と DPR を入れる。変われば onMetricsChanged を呼ぶ。
  void setPhysicalSize(ui.Size size, {double? devicePixelRatio}) {
    final bool dprChanged =
        devicePixelRatio != null && devicePixelRatio != display.devicePixelRatio;
    if (size == _physicalSize && !dprChanged) {
      return;
    }
    _physicalSize = size;
    if (dprChanged) {
      display.devicePixelRatio = devicePixelRatio;
    }
    platformDispatcher.invokeOnMetricsChanged();
  }

  @override
  ViewPadding get viewInsets => ViewPadding.zero;

  @override
  ViewPadding get viewPadding => ViewPadding.zero;

  @override
  ViewPadding get systemGestureInsets => ViewPadding.zero;

  @override
  ViewPadding get padding => ViewPadding.zero;

  @override
  ui.GestureSettings get gestureSettings => const ui.GestureSettings();

  @override
  List<ui.DisplayFeature> get displayFeatures => const <ui.DisplayFeature>[];

  @override
  ui.DisplayCornerRadii? get displayCornerRadii => null;

  @override
  String toString() => 'EngineFlutterView(viewId: $viewId)';
}

/// 暗黙のビュー（`ui.window`）。[ui.SingletonFlutterWindow] の古い API を
/// [EnginePlatformDispatcher] に回す。
final class EngineFlutterWindow extends EngineFlutterView implements ui.SingletonFlutterWindow {
  EngineFlutterWindow(super.platformDispatcher, {required super.viewId});

  @override
  ui.VoidCallback? get onMetricsChanged => platformDispatcher.onMetricsChanged;
  @override
  set onMetricsChanged(ui.VoidCallback? callback) {
    platformDispatcher.onMetricsChanged = callback;
  }

  @override
  ui.Locale get locale => platformDispatcher.locale;
  @override
  List<ui.Locale> get locales => platformDispatcher.locales;

  @override
  ui.Locale? computePlatformResolvedLocale(List<ui.Locale> supportedLocales) {
    return platformDispatcher.computePlatformResolvedLocale(supportedLocales);
  }

  @override
  ui.VoidCallback? get onLocaleChanged => platformDispatcher.onLocaleChanged;
  @override
  set onLocaleChanged(ui.VoidCallback? callback) {
    platformDispatcher.onLocaleChanged = callback;
  }

  @override
  String get initialLifecycleState => platformDispatcher.initialLifecycleState;

  @override
  double get textScaleFactor => platformDispatcher.textScaleFactor;

  @override
  bool get nativeSpellCheckServiceDefined => platformDispatcher.nativeSpellCheckServiceDefined;

  @override
  bool get supportsShowingSystemContextMenu => platformDispatcher.supportsShowingSystemContextMenu;

  @override
  bool get brieflyShowPassword => platformDispatcher.brieflyShowPassword;

  @override
  bool get alwaysUse24HourFormat => platformDispatcher.alwaysUse24HourFormat;

  @override
  ui.VoidCallback? get onTextScaleFactorChanged => platformDispatcher.onTextScaleFactorChanged;
  @override
  set onTextScaleFactorChanged(ui.VoidCallback? callback) {
    platformDispatcher.onTextScaleFactorChanged = callback;
  }

  @override
  ui.Brightness get platformBrightness => platformDispatcher.platformBrightness;

  @override
  ui.VoidCallback? get onPlatformBrightnessChanged =>
      platformDispatcher.onPlatformBrightnessChanged;
  @override
  set onPlatformBrightnessChanged(ui.VoidCallback? callback) {
    platformDispatcher.onPlatformBrightnessChanged = callback;
  }

  @override
  String? get systemFontFamily => platformDispatcher.systemFontFamily;

  @override
  ui.VoidCallback? get onSystemFontFamilyChanged => platformDispatcher.onSystemFontFamilyChanged;
  @override
  set onSystemFontFamilyChanged(ui.VoidCallback? callback) {
    platformDispatcher.onSystemFontFamilyChanged = callback;
  }

  @override
  ui.FrameCallback? get onBeginFrame => platformDispatcher.onBeginFrame;
  @override
  set onBeginFrame(ui.FrameCallback? callback) {
    platformDispatcher.onBeginFrame = callback;
  }

  @override
  ui.VoidCallback? get onDrawFrame => platformDispatcher.onDrawFrame;
  @override
  set onDrawFrame(ui.VoidCallback? callback) {
    platformDispatcher.onDrawFrame = callback;
  }

  @override
  ui.TimingsCallback? get onReportTimings => platformDispatcher.onReportTimings;
  @override
  set onReportTimings(ui.TimingsCallback? callback) {
    platformDispatcher.onReportTimings = callback;
  }

  @override
  ui.PointerDataPacketCallback? get onPointerDataPacket => platformDispatcher.onPointerDataPacket;
  @override
  set onPointerDataPacket(ui.PointerDataPacketCallback? callback) {
    platformDispatcher.onPointerDataPacket = callback;
  }

  @override
  ui.KeyDataCallback? get onKeyData => platformDispatcher.onKeyData;
  @override
  set onKeyData(ui.KeyDataCallback? callback) {
    platformDispatcher.onKeyData = callback;
  }

  @override
  String get defaultRouteName => platformDispatcher.defaultRouteName;

  @override
  void scheduleFrame() => platformDispatcher.scheduleFrame();

  @override
  bool get semanticsEnabled => platformDispatcher.semanticsEnabled;

  @override
  ui.VoidCallback? get onSemanticsEnabledChanged => platformDispatcher.onSemanticsEnabledChanged;
  @override
  set onSemanticsEnabledChanged(ui.VoidCallback? callback) {
    platformDispatcher.onSemanticsEnabledChanged = callback;
  }

  @override
  ui.FrameData get frameData => platformDispatcher.frameData;

  @override
  ui.VoidCallback? get onFrameDataChanged => platformDispatcher.onFrameDataChanged;
  @override
  set onFrameDataChanged(ui.VoidCallback? callback) {
    platformDispatcher.onFrameDataChanged = callback;
  }

  @override
  ui.AccessibilityFeatures get accessibilityFeatures => platformDispatcher.accessibilityFeatures;

  @override
  ui.VoidCallback? get onAccessibilityFeaturesChanged =>
      platformDispatcher.onAccessibilityFeaturesChanged;
  @override
  set onAccessibilityFeaturesChanged(ui.VoidCallback? callback) {
    platformDispatcher.onAccessibilityFeaturesChanged = callback;
  }

  @override
  void sendPlatformMessage(
    String name,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) {
    platformDispatcher.sendPlatformMessage(name, data, callback);
  }

  @override
  ui.PlatformMessageCallback? get onPlatformMessage => platformDispatcher.onPlatformMessage;
  @override
  set onPlatformMessage(ui.PlatformMessageCallback? callback) {
    platformDispatcher.onPlatformMessage = callback;
  }

  @override
  void setIsolateDebugName(String name) => platformDispatcher.setIsolateDebugName(name);
}

/// 暗黙のビューの id。
const int kImplicitViewId = 0;

/// 暗黙のビュー（`ui.window`）。
EngineFlutterWindow get window => EnginePlatformDispatcher.instance.implicitView!;

/// The BrowserOS implementation of [ui.ViewPadding].
class ViewPadding implements ui.ViewPadding {
  const ViewPadding({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  @override
  final double left;
  @override
  final double top;
  @override
  final double right;
  @override
  final double bottom;

  static const ViewPadding zero = ViewPadding(left: 0, top: 0, right: 0, bottom: 0);

  /// Returns true if all padding values are non-negative.
  bool get isNonNegative => left >= 0.0 && top >= 0.0 && right >= 0.0 && bottom >= 0.0;
}

class ViewConstraints implements ui.ViewConstraints {
  const ViewConstraints({
    this.minWidth = 0.0,
    this.maxWidth = double.infinity,
    this.minHeight = 0.0,
    this.maxHeight = double.infinity,
  });

  ViewConstraints.tight(ui.Size size)
    : minWidth = size.width,
      maxWidth = size.width,
      minHeight = size.height,
      maxHeight = size.height;

  @override
  final double minWidth;
  @override
  final double maxWidth;
  @override
  final double minHeight;
  @override
  final double maxHeight;

  @override
  bool isSatisfiedBy(ui.Size size) {
    return (minWidth <= size.width) &&
        (size.width <= maxWidth) &&
        (minHeight <= size.height) &&
        (size.height <= maxHeight);
  }

  @override
  bool get isTight => minWidth >= maxWidth && minHeight >= maxHeight;

  ViewConstraints operator *(double factor) {
    return ViewConstraints(
      minWidth: minWidth * factor,
      maxWidth: maxWidth * factor,
      minHeight: minHeight * factor,
      maxHeight: maxHeight * factor,
    );
  }

  @override
  ViewConstraints operator /(double factor) {
    return ViewConstraints(
      minWidth: minWidth / factor,
      maxWidth: maxWidth / factor,
      minHeight: minHeight / factor,
      maxHeight: maxHeight / factor,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is ViewConstraints &&
        other.minWidth == minWidth &&
        other.maxWidth == maxWidth &&
        other.minHeight == minHeight &&
        other.maxHeight == maxHeight;
  }

  @override
  int get hashCode => Object.hash(minWidth, maxWidth, minHeight, maxHeight);

  @override
  String toString() {
    if (minWidth == double.infinity && minHeight == double.infinity) {
      return 'ViewConstraints(biggest)';
    }
    if (minWidth == 0 &&
        maxWidth == double.infinity &&
        minHeight == 0 &&
        maxHeight == double.infinity) {
      return 'ViewConstraints(unconstrained)';
    }
    String describe(double min, double max, String dim) {
      if (min == max) {
        return '$dim=${min.toStringAsFixed(1)}';
      }
      return '${min.toStringAsFixed(1)}<=$dim<=${max.toStringAsFixed(1)}';
    }

    final String width = describe(minWidth, maxWidth, 'w');
    final String height = describe(minHeight, maxHeight, 'h');
    return 'ViewConstraints($width, $height)';
  }
}
