// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// BrowserOS の [ui.PlatformDispatcher]。
//
// 上流の engine/platform_dispatcher.dart は、ビュー・入力・設定をブラウザーの
// DOM から取る。BrowserOS では次のようにする。
//
//  * ビューは暗黙のビュー 1 つ（[kImplicitViewId]）。窓との対応は窓をつなぐ側が
//    [EngineFlutterView.setPhysicalSize] などで入れる。
//  * フレームは [FrameService]（Timer）で回し、描いた結果は [Renderer] が
//    [framePresenter] に渡す。
//  * 入力は窓をつなぐ側が [invokeOnPointerDataPacket] を呼び、キーと文字は [keyboard]・
//    [textInput] に渡す（上流の Linux の embedder と同じく、KeyData・flutter/keyevent・
//    flutter/textinput で届ける）。
//  * プラットフォームのメッセージは、上流の Linux の embedder が受けるもの（flutter/platform の
//    貼り付け板、flutter/textinput、flutter/mousecursor、flutter/keyboard）と、flutter/assets
//    （アセットのファイルを読む）・flutter/skia・shared_preferences の保存・path_provider の置き場
//    （→ path_provider.dart）・file_selector のファイルの選択（→ file_selector.dart）・sensors_plus の加速度と
//    回転速度（→ sensors.dart）を受け、それ以外は null を返す（フレームワークは MissingPluginException として扱う）。

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

const StandardMethodCodec standardCodec = StandardMethodCodec();
const JSONMethodCodec jsonCodec = JSONMethodCodec();

/// プラットフォームのメッセージを出力に書くか（デバッグ用）。
bool debugPrintPlatformMessages = false;

/// [ui.SystemColorPalette] が問い合わせる色の名前。
const List<String> systemColorNames = <String>[
  'AccentColor',
  'AccentColorText',
  'ActiveText',
  'ButtonBorder',
  'ButtonFace',
  'ButtonText',
  'Canvas',
  'CanvasText',
  'Field',
  'FieldText',
  'GrayText',
  'Highlight',
  'HighlightText',
  'LinkText',
  'Mark',
  'MarkText',
  'SelectedItem',
  'SelectedItemText',
  'VisitedText',
];

/// OS の色。BrowserOS では今は持たない（どの色も「無い」と答える）。
class SystemColorPaletteDetector {
  SystemColorPaletteDetector(this.brightness)
    : systemColors = <String, ui.SystemColor>{
        for (final String name in systemColorNames) name: ui.SystemColor(name: name),
      };

  static SystemColorPaletteDetector light = SystemColorPaletteDetector(ui.Brightness.light);
  static SystemColorPaletteDetector dark = SystemColorPaletteDetector(ui.Brightness.dark);

  final ui.Brightness brightness;

  final Map<String, ui.SystemColor> systemColors;
}

/// BrowserOS の [ui.PlatformDispatcher]。
class EnginePlatformDispatcher extends ui.PlatformDispatcher {
  EnginePlatformDispatcher._() {
    _implicitView = EngineFlutterWindow(this, viewId: kImplicitViewId);
    _views[kImplicitViewId] = _implicitView!;
  }

  /// The [EnginePlatformDispatcher] singleton.
  static EnginePlatformDispatcher get instance => _instance ??= _create();
  static EnginePlatformDispatcher? _instance;

  static EnginePlatformDispatcher _create() {
    final dispatcher = EnginePlatformDispatcher._();
    _instance = dispatcher;
    initializeEngine();
    return dispatcher;
  }

  /// 文字を打つ係（flutter/textinput）
  final TextInputHandler textInput = TextInputHandler();

  /// 打鍵を渡す係
  late final BrowserOSKeyboard keyboard = BrowserOSKeyboard(textInput: textInput);

  /// shared_preferences の保存
  late final PreferencesStore preferences = PreferencesStore.fromEnvironment();

  /// ファイルの選択（file_selector）
  final FileSelectorHandler fileSelector = FileSelectorHandler();

  /// アプリの置き場（path_provider）
  final PathProviderHandler pathProvider = PathProviderHandler();

  /// 傾きの装置（sensors_plus）
  final SensorsHandler sensors = SensorsHandler();

  // Views

  final Map<int, EngineFlutterView> _views = <int, EngineFlutterView>{};
  EngineFlutterWindow? _implicitView;

  @override
  Iterable<ui.Display> get displays => <ui.Display>[EngineFlutterDisplay.instance];

  @override
  Iterable<EngineFlutterView> get views => _views.values;

  @override
  EngineFlutterView? view({required int id}) => _views[id];

  @override
  EngineFlutterWindow? get implicitView => _implicitView;

  @override
  int? get engineId => null;

  // Configuration

  @override
  ui.VoidCallback? get onPlatformConfigurationChanged => _onPlatformConfigurationChanged;
  ui.VoidCallback? _onPlatformConfigurationChanged;
  Zone? _onPlatformConfigurationChangedZone;
  @override
  set onPlatformConfigurationChanged(ui.VoidCallback? callback) {
    _onPlatformConfigurationChanged = callback;
    _onPlatformConfigurationChangedZone = Zone.current;
  }

  void invokeOnPlatformConfigurationChanged() {
    invoke(_onPlatformConfigurationChanged, _onPlatformConfigurationChangedZone);
  }

  @override
  ui.VoidCallback? get onMetricsChanged => _onMetricsChanged;
  ui.VoidCallback? _onMetricsChanged;
  Zone? _onMetricsChangedZone;
  @override
  set onMetricsChanged(ui.VoidCallback? callback) {
    _onMetricsChanged = callback;
    _onMetricsChangedZone = Zone.current;
  }

  void invokeOnMetricsChanged() {
    invoke(_onMetricsChanged, _onMetricsChangedZone);
  }

  @override
  ui.ViewFocusChangeCallback? get onViewFocusChange => _onViewFocusChange;
  ui.ViewFocusChangeCallback? _onViewFocusChange;
  Zone? _onViewFocusChangeZone;
  @override
  set onViewFocusChange(ui.ViewFocusChangeCallback? callback) {
    _onViewFocusChange = callback;
    _onViewFocusChangeZone = Zone.current;
  }

  void invokeOnViewFocusChange(ui.ViewFocusEvent viewFocusEvent) {
    invoke1<ui.ViewFocusEvent>(_onViewFocusChange, _onViewFocusChangeZone, viewFocusEvent);
  }

  @override
  void requestViewFocusChange({
    required int viewId,
    required ui.ViewFocusState state,
    required ui.ViewFocusDirection direction,
  }) {
    // 窓のフォーカスは窓をつなぐ側が受け持つ。
  }

  // Frames

  @override
  ui.FrameCallback? get onBeginFrame => _onBeginFrame;
  ui.FrameCallback? _onBeginFrame;
  Zone? _onBeginFrameZone;
  @override
  set onBeginFrame(ui.FrameCallback? callback) {
    _onBeginFrame = callback;
    _onBeginFrameZone = Zone.current;
  }

  void invokeOnBeginFrame(Duration duration) {
    invoke1<Duration>(_onBeginFrame, _onBeginFrameZone, duration);
  }

  @override
  ui.VoidCallback? get onDrawFrame => _onDrawFrame;
  ui.VoidCallback? _onDrawFrame;
  Zone? _onDrawFrameZone;
  @override
  set onDrawFrame(ui.VoidCallback? callback) {
    _onDrawFrame = callback;
    _onDrawFrameZone = Zone.current;
  }

  void invokeOnDrawFrame() {
    invoke(_onDrawFrame, _onDrawFrameZone);
    frameArena.collect();
  }

  /// フレームを描き終えたときに後始末するもの（Path など）。
  final Arena frameArena = Arena();

  @override
  ui.FrameData get frameData => FrameService.instance.frameData;

  @override
  ui.VoidCallback? get onFrameDataChanged => _onFrameDataChanged;
  ui.VoidCallback? _onFrameDataChanged;
  Zone? _onFrameDataChangedZone;
  @override
  set onFrameDataChanged(ui.VoidCallback? callback) {
    _onFrameDataChanged = callback;
    _onFrameDataChangedZone = Zone.current;
  }

  void invokeOnFrameDataChanged() {
    invoke(_onFrameDataChanged, _onFrameDataChangedZone);
  }

  @override
  void scheduleFrame() {
    FrameService.instance.scheduleFrame();
  }

  @override
  void scheduleWarmUpFrame({
    required ui.VoidCallback beginFrame,
    required ui.VoidCallback drawFrame,
  }) {
    FrameService.instance.scheduleWarmUpFrame(beginFrame: beginFrame, drawFrame: drawFrame);
  }

  /// [view] に [scene] を描く。[EngineFlutterView.render] から呼ばれる。
  void render(ui.Scene scene, EngineFlutterView view) {
    unawaited(renderer.renderScene(scene, view));
  }

  @override
  ui.TimingsCallback? get onReportTimings => _onReportTimings;
  ui.TimingsCallback? _onReportTimings;
  Zone? _onReportTimingsZone;
  @override
  set onReportTimings(ui.TimingsCallback? callback) {
    _onReportTimings = callback;
    _onReportTimingsZone = Zone.current;
  }

  void invokeOnReportTimings(List<ui.FrameTiming> timings) {
    invoke1<List<ui.FrameTiming>>(_onReportTimings, _onReportTimingsZone, timings);
  }

  // Input

  @override
  ui.PointerDataPacketCallback? get onPointerDataPacket => _onPointerDataPacket;
  ui.PointerDataPacketCallback? _onPointerDataPacket;
  Zone? _onPointerDataPacketZone;
  @override
  set onPointerDataPacket(ui.PointerDataPacketCallback? callback) {
    _onPointerDataPacket = callback;
    _onPointerDataPacketZone = Zone.current;
  }

  /// 窓をつなぐ側が、ポインターの出来事を渡す。
  void invokeOnPointerDataPacket(ui.PointerDataPacket dataPacket) {
    invoke1<ui.PointerDataPacket>(_onPointerDataPacket, _onPointerDataPacketZone, dataPacket);
  }

  @override
  ui.KeyDataCallback? get onKeyData => _onKeyData;
  ui.KeyDataCallback? _onKeyData;
  Zone? _onKeyDataZone;
  @override
  set onKeyData(ui.KeyDataCallback? callback) {
    _onKeyData = callback;
    _onKeyDataZone = Zone.current;
  }

  /// 窓をつなぐ側が、キーの出来事を渡す。[onKeyData] が扱えば [callback] に true。
  void invokeOnKeyData(ui.KeyData data, void Function(bool handled) callback) {
    final ui.KeyDataCallback? onKeyData = _onKeyData;
    if (onKeyData != null) {
      invoke(() => callback(onKeyData(data)), _onKeyDataZone);
    } else {
      callback(false);
    }
  }

  // Platform messages

  @override
  ui.PlatformMessageCallback? get onPlatformMessage => _onPlatformMessage;
  ui.PlatformMessageCallback? _onPlatformMessage;
  Zone? _onPlatformMessageZone;
  @override
  set onPlatformMessage(ui.PlatformMessageCallback? callback) {
    _onPlatformMessage = callback;
    _onPlatformMessageZone = Zone.current;
  }

  /// エンジンからフレームワークへメッセージを送る。
  void invokeOnPlatformMessage(
    String name,
    ByteData? data,
    ui.PlatformMessageResponseCallback callback,
  ) {
    if (name == ui.ChannelBuffers.kControlChannelName) {
      // TODO(ianh): move this logic into ChannelBuffers once we remove onPlatformMessage
      try {
        ui.channelBuffers.handleMessage(data!);
      } finally {
        callback(null);
      }
    } else if (_onPlatformMessage != null) {
      invoke3<String, ByteData?, ui.PlatformMessageResponseCallback>(
        _onPlatformMessage,
        _onPlatformMessageZone,
        name,
        data,
        callback,
      );
    } else {
      ui.channelBuffers.push(name, data, callback);
    }
  }

  @override
  void sendPlatformMessage(
    String name,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) {
    _sendPlatformMessage(name, data, _zonedPlatformMessageResponseCallback(callback));
  }

  @override
  void sendPortPlatformMessage(String name, ByteData? data, int identifier, Object port) {
    throw UnsupportedError('sendPortPlatformMessage is not supported on BrowserOS.');
  }

  @override
  void registerBackgroundIsolate(ui.RootIsolateToken token) {
    throw UnsupportedError('registerBackgroundIsolate is not supported on BrowserOS.');
  }

  static ui.PlatformMessageResponseCallback? _zonedPlatformMessageResponseCallback(
    ui.PlatformMessageResponseCallback? callback,
  ) {
    if (callback == null) {
      return null;
    }
    final Zone registrationZone = Zone.current;
    return (ByteData? data) {
      registrationZone.runUnaryGuarded(callback, data);
    };
  }

  void _sendPlatformMessage(
    String name,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) {
    if (debugPrintPlatformMessages) {
      print('Sent platform message on channel: "$name"');
    }

    switch (name) {
      case 'flutter/skia':
        final MethodCall decoded = jsonCodec.decodeMethodCall(data);
        switch (decoded.method) {
          case 'Skia.setResourceCacheMaxBytes':
            final cacheSizeInBytes = decoded.arguments as int;
            renderer.resourceCacheMaxBytes = cacheSizeInBytes;
            replyToPlatformMessage(callback, jsonCodec.encodeSuccessEnvelope(<bool>[true]));
            return;
        }

      case 'flutter/assets':
        final String key = utf8.decode(data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
        final Uint8List? bytes = assetManager.readBytes(key);
        replyToPlatformMessage(callback, bytes == null ? null : ByteData.sublistView(bytes));
        return;

      case 'flutter/textinput':
        replyToPlatformMessage(callback, textInput.handleMethodCall(jsonCodec.decodeMethodCall(data)));
        return;

      case 'flutter/mousecursor':
        final MethodCall decoded = standardCodec.decodeMethodCall(data);
        if (decoded.method == 'activateSystemCursor') {
          final Object? arguments = decoded.arguments;
          final String? shape = arguments is Map ? _cursorShapes[arguments['kind']] : null;
          if (shape != null) {
            windowClient?.setCursorShape(shape);
          }
          replyToPlatformMessage(callback, standardCodec.encodeSuccessEnvelope(null));
          return;
        }

      case 'flutter/keyboard':
        final MethodCall decoded = standardCodec.decodeMethodCall(data);
        if (decoded.method == 'getKeyboardState') {
          replyToPlatformMessage(callback, standardCodec.encodeSuccessEnvelope(keyboard.pressedKeys));
          return;
        }

      case FileSelectorHandler.channel:
        fileSelector.handleMessage(data, callback);
        return;

      case SensorsHandler.methodChannel:
      case SensorsHandler.accelerometerChannel:
      case SensorsHandler.gyroscopeChannel:
        sensors.handleMessage(name, data, callback);
        return;

      case PathProviderHandler.channel:
        replyToPlatformMessage(callback, pathProvider.handleMethodCall(standardCodec.decodeMethodCall(data)));
        return;

      case 'plugins.flutter.io/shared_preferences':
        replyToPlatformMessage(callback, preferences.handleMethodCall(standardCodec.decodeMethodCall(data)));
        return;

      case 'flutter/platform':
        final MethodCall decoded = jsonCodec.decodeMethodCall(data);
        switch (decoded.method) {
          case 'Clipboard.setData':
            final Object? arguments = decoded.arguments;
            final Object? text = arguments is Map ? arguments['text'] : null;
            if (text is String) {
              windowClient?.setClipboard(text);
            }
            replyToPlatformMessage(callback, jsonCodec.encodeSuccessEnvelope(null));
            return;
          case 'Clipboard.getData':
            if (decoded.arguments != 'text/plain') {
              replyToPlatformMessage(
                callback,
                jsonCodec.encodeErrorEnvelope(code: 'Unknown Clipboard Format', message: 'BrowserOS clipboard only supports text'),
              );
              return;
            }
            _readClipboard().then((String text) {
              callback?.call(jsonCodec.encodeSuccessEnvelope(text.isEmpty ? null : <String, Object?>{'text': text}));
            });
            return;
          case 'Clipboard.hasStrings':
            _readClipboard().then((String text) {
              callback?.call(jsonCodec.encodeSuccessEnvelope(<String, Object?>{'value': text.isNotEmpty}));
            });
            return;
          case 'SystemChrome.setApplicationSwitcherDescription':
          case 'SystemChrome.setSystemUIOverlayStyle':
          case 'SystemChrome.setPreferredOrientations':
          case 'SystemSound.play':
          case 'HapticFeedback.vibrate':
            // 窓をつなぐまでは受け取るだけ。
            replyToPlatformMessage(callback, jsonCodec.encodeSuccessEnvelope(true));
            return;
        }
    }

    // そのほかのチャンネルは扱わない。
    replyToPlatformMessage(callback, null);
  }

  /// 窓の貼り付け板の文字。窓が無ければ空。
  Future<String> _readClipboard() => windowClient?.readClipboard() ?? Future<String>.value('');

  /// フレームワークのカーソルの種類（mouse_cursor.dart の kind）→ windowserver のカーソルの形の名前。
  /// 上流の Linux の embedder（fl_mouse_cursor_handler.cc）と同じ対応。`none` は windowserver に無いので言わない。
  static const Map<Object?, String> _cursorShapes = <Object?, String>{
    'alias': 'alias',
    'allScroll': 'all-scroll',
    'basic': 'default',
    'cell': 'cell',
    'click': 'pointer',
    'contextMenu': 'context-menu',
    'copy': 'copy',
    'forbidden': 'not-allowed',
    'grab': 'grab',
    'grabbing': 'grabbing',
    'help': 'help',
    'move': 'move',
    'noDrop': 'no-drop',
    'precise': 'crosshair',
    'progress': 'progress',
    'text': 'text',
    'resizeColumn': 'col-resize',
    'resizeDown': 's-resize',
    'resizeDownLeft': 'sw-resize',
    'resizeDownRight': 'se-resize',
    'resizeLeft': 'w-resize',
    'resizeLeftRight': 'ew-resize',
    'resizeRight': 'e-resize',
    'resizeRow': 'row-resize',
    'resizeUp': 'n-resize',
    'resizeUpDown': 'ns-resize',
    'resizeUpLeft': 'nw-resize',
    'resizeUpRight': 'ne-resize',
    'resizeUpLeftDownRight': 'nwse-resize',
    'resizeUpRightDownLeft': 'nesw-resize',
    'verticalText': 'vertical-text',
    'wait': 'wait',
    'zoomIn': 'zoom-in',
    'zoomOut': 'zoom-out',
  };

  /// Calls [callback] with [data] on the next event loop turn.
  void replyToPlatformMessage(ui.PlatformMessageResponseCallback? callback, ByteData? data) {
    Future<void>.delayed(Duration.zero).then((_) {
      if (callback != null) {
        callback(data);
      }
    });
  }

  // Accessibility and semantics

  @override
  double? get lineHeightScaleFactorOverride => null;

  @override
  double? get letterSpacingOverride => null;

  @override
  double? get wordSpacingOverride => null;

  @override
  double? get paragraphSpacingOverride => null;

  @override
  ui.AccessibilityFeatures get accessibilityFeatures => _accessibilityFeatures;
  final ui.AccessibilityFeatures _accessibilityFeatures = EngineAccessibilityFeatures.defaultFeatures;

  @override
  ui.VoidCallback? get onAccessibilityFeaturesChanged => _onAccessibilityFeaturesChanged;
  ui.VoidCallback? _onAccessibilityFeaturesChanged;
  Zone? _onAccessibilityFeaturesChangedZone;
  @override
  set onAccessibilityFeaturesChanged(ui.VoidCallback? callback) {
    _onAccessibilityFeaturesChanged = callback;
    _onAccessibilityFeaturesChangedZone = Zone.current;
  }

  void invokeOnAccessibilityFeaturesChanged() {
    invoke(_onAccessibilityFeaturesChanged, _onAccessibilityFeaturesChangedZone);
  }

  @override
  void updateSemantics(ui.SemanticsUpdate update) {
    // BrowserOS では今はセマンティクスの木を作らない。
  }

  @override
  bool get semanticsEnabled => false;

  @override
  ui.VoidCallback? get onSemanticsEnabledChanged => _onSemanticsEnabledChanged;
  ui.VoidCallback? _onSemanticsEnabledChanged;
  Zone? _onSemanticsEnabledChangedZone;
  @override
  set onSemanticsEnabledChanged(ui.VoidCallback? callback) {
    _onSemanticsEnabledChanged = callback;
    _onSemanticsEnabledChangedZone = Zone.current;
  }

  void invokeOnSemanticsEnabledChanged() {
    invoke(_onSemanticsEnabledChanged, _onSemanticsEnabledChangedZone);
  }

  @override
  ui.SemanticsActionEventCallback? get onSemanticsActionEvent => _onSemanticsActionEvent;
  ui.SemanticsActionEventCallback? _onSemanticsActionEvent;
  Zone? _onSemanticsActionEventZone;
  @override
  set onSemanticsActionEvent(ui.SemanticsActionEventCallback? callback) {
    _onSemanticsActionEvent = callback;
    _onSemanticsActionEventZone = Zone.current;
  }

  void invokeOnSemanticsAction(ui.SemanticsActionEvent event) {
    invoke1<ui.SemanticsActionEvent>(_onSemanticsActionEvent, _onSemanticsActionEventZone, event);
  }

  @override
  ui.HitTestCallback? get onHitTest => _onHitTest;
  ui.HitTestCallback? _onHitTest;
  @override
  set onHitTest(ui.HitTestCallback? callback) {
    _onHitTest = callback;
  }

  @override
  ui.ErrorCallback? get onError => _onError;
  ui.ErrorCallback? _onError;
  @override
  set onError(ui.ErrorCallback? callback) {
    _onError = callback;
  }

  // Locale and text

  /// OS の言語。環境変数 LANG（例: ja_JP.UTF-8）から決める。無ければ en-US。
  static ui.Locale _localeFromEnvironment() {
    final String? lang = getEnvironmentVariable('LC_ALL') ?? getEnvironmentVariable('LANG');
    if (lang == null || lang.isEmpty || lang == 'C' || lang == 'POSIX') {
      return const ui.Locale('en', 'US');
    }
    final String tag = lang.split('.').first.split('@').first;
    final List<String> parts = tag.split('_');
    return ui.Locale(parts[0], parts.length > 1 ? parts[1] : null);
  }

  @override
  ui.Locale get locale => locales.first;

  @override
  late final List<ui.Locale> locales = <ui.Locale>[_localeFromEnvironment()];

  @override
  ui.Locale? computePlatformResolvedLocale(List<ui.Locale> supportedLocales) => null;

  @override
  ui.VoidCallback? get onLocaleChanged => _onLocaleChanged;
  ui.VoidCallback? _onLocaleChanged;
  Zone? _onLocaleChangedZone;
  @override
  set onLocaleChanged(ui.VoidCallback? callback) {
    _onLocaleChanged = callback;
    _onLocaleChangedZone = Zone.current;
  }

  void invokeOnLocaleChanged() {
    invoke(_onLocaleChanged, _onLocaleChangedZone);
  }

  @override
  String get initialLifecycleState => 'AppLifecycleState.resumed';

  @override
  bool get alwaysUse24HourFormat => false;

  @override
  double get textScaleFactor => 1.0;

  @override
  double scaleFontSize(double unscaledFontSize) => unscaledFontSize * textScaleFactor;

  @override
  ui.VoidCallback? get onTextScaleFactorChanged => _onTextScaleFactorChanged;
  ui.VoidCallback? _onTextScaleFactorChanged;
  Zone? _onTextScaleFactorChangedZone;
  @override
  set onTextScaleFactorChanged(ui.VoidCallback? callback) {
    _onTextScaleFactorChanged = callback;
    _onTextScaleFactorChangedZone = Zone.current;
  }

  void invokeOnTextScaleFactorChanged() {
    invoke(_onTextScaleFactorChanged, _onTextScaleFactorChangedZone);
  }

  @override
  ui.Brightness get platformBrightness => ui.Brightness.light;

  @override
  ui.VoidCallback? get onPlatformBrightnessChanged => _onPlatformBrightnessChanged;
  ui.VoidCallback? _onPlatformBrightnessChanged;
  Zone? _onPlatformBrightnessChangedZone;
  @override
  set onPlatformBrightnessChanged(ui.VoidCallback? callback) {
    _onPlatformBrightnessChanged = callback;
    _onPlatformBrightnessChangedZone = Zone.current;
  }

  void invokeOnPlatformBrightnessChanged() {
    invoke(_onPlatformBrightnessChanged, _onPlatformBrightnessChangedZone);
  }

  @override
  String? get systemFontFamily => null;

  @override
  ui.VoidCallback? get onSystemFontFamilyChanged => _onSystemFontFamilyChanged;
  ui.VoidCallback? _onSystemFontFamilyChanged;
  Zone? _onSystemFontFamilyChangedZone;
  @override
  set onSystemFontFamilyChanged(ui.VoidCallback? callback) {
    _onSystemFontFamilyChanged = callback;
    _onSystemFontFamilyChangedZone = Zone.current;
  }

  void invokeOnSystemFontFamilyChanged() {
    invoke(_onSystemFontFamilyChanged, _onSystemFontFamilyChangedZone);
  }

  @override
  String get defaultRouteName => '/';
}

/// Invokes [callback] inside the given [zone].
void invoke(void Function()? callback, Zone? zone) {
  if (callback == null) {
    return;
  }

  assert(zone != null);

  if (identical(zone, Zone.current)) {
    callback();
  } else {
    zone!.runGuarded(callback);
  }
}

/// Invokes [callback] inside the given [zone] passing it [arg].
void invoke1<A>(void Function(A a)? callback, Zone? zone, A arg) {
  if (callback == null) {
    return;
  }

  assert(zone != null);

  if (identical(zone, Zone.current)) {
    callback(arg);
  } else {
    zone!.runUnaryGuarded<A>(callback, arg);
  }
}

/// Invokes [callback] inside the given [zone] passing it [arg1] and [arg2].
void invoke2<A1, A2>(void Function(A1 a1, A2 a2)? callback, Zone? zone, A1 arg1, A2 arg2) {
  if (callback == null) {
    return;
  }

  assert(zone != null);

  if (identical(zone, Zone.current)) {
    callback(arg1, arg2);
  } else {
    zone!.runGuarded(() {
      callback(arg1, arg2);
    });
  }
}

/// Invokes [callback] inside the given [zone] passing it [arg1], [arg2], and [arg3].
void invoke3<A1, A2, A3>(
  void Function(A1 a1, A2 a2, A3 a3)? callback,
  Zone? zone,
  A1 arg1,
  A2 arg2,
  A3 arg3,
) {
  if (callback == null) {
    return;
  }

  assert(zone != null);

  if (identical(zone, Zone.current)) {
    callback(arg1, arg2, arg3);
  } else {
    zone!.runGuarded(() {
      callback(arg1, arg2, arg3);
    });
  }
}
