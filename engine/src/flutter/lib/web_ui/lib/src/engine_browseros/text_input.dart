// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// 文字を打つ係。フレームワークの `flutter/textinput`（TextInput.setClient・setEditingState など）を受け、
// windowserver から届いた文字（`text`・`preedit`、打鍵に添えられた文字）を、編集中の文字の状態に入れて
// `TextInputClient.updateEditingState` で返す。
//
// 手本は上流の Linux の embedder（shell/platform/linux/fl_text_input_handler.cc と、
// shell/platform/common/text_input_model.cc）。GTK の IM の `commit` にあたるのが `text` の行、
// `preedit-changed` にあたるのが `preedit` の行である。IME の候補の窓を置く場所は、windowserver の
// `cursor` の行で知らせる（GTK の gtk_im_context_set_cursor_location にあたる）。

import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

const String _newlineInputAction = 'TextInputAction.newline';
const String _multilineInputType = 'TextInputType.multiline';
const String _noneInputType = 'TextInputType.none';

/// 編集中の文字（上流の flutter::TextInputModel の要るぶん）。位置は UTF-16 の単位で、Dart の文字列と同じ。
class TextEditingModel {
  String text = '';
  int selectionBase = 0;
  int selectionExtent = 0;
  bool composing = false;
  int composingStart = 0;
  int composingEnd = 0;

  int get _selectionStart => selectionBase < selectionExtent ? selectionBase : selectionExtent;
  int get _selectionEnd => selectionBase < selectionExtent ? selectionExtent : selectionBase;
  bool get _selectionCollapsed => selectionBase == selectionExtent;

  void _collapseSelection(int position) {
    selectionBase = position;
    selectionExtent = position;
  }

  void setEditingState(Map<Object?, Object?> state) {
    text = state['text'] as String? ?? '';
    int base = (state['selectionBase'] as num? ?? -1).toInt();
    int extent = (state['selectionExtent'] as num? ?? -1).toInt();
    if (base == -1 && extent == -1) {
      base = extent = 0;
    }
    selectionBase = base.clamp(0, text.length);
    selectionExtent = extent.clamp(0, text.length);
    final int composingBase = (state['composingBase'] as num? ?? -1).toInt();
    final int composingExtent = (state['composingExtent'] as num? ?? -1).toInt();
    if (composingBase == -1 && composingExtent == -1) {
      endComposing();
    } else {
      composing = true;
      composingStart = (composingBase < composingExtent ? composingBase : composingExtent).clamp(0, text.length);
      composingEnd = (composingBase < composingExtent ? composingExtent : composingBase).clamp(0, text.length);
    }
  }

  Map<String, Object?> get editingState {
    final bool reportComposing = composing && composingStart != composingEnd;
    return <String, Object?>{
      'text': text,
      'selectionBase': selectionBase,
      'selectionExtent': selectionExtent,
      'selectionAffinity': 'TextAffinity.downstream',
      'selectionIsDirectional': false,
      'composingBase': reportComposing ? composingStart : -1,
      'composingExtent': reportComposing ? composingEnd : -1,
    };
  }

  void _deleteSelected() {
    if (_selectionCollapsed) {
      return;
    }
    final int start = _selectionStart;
    text = text.replaceRange(start, _selectionEnd, '');
    _collapseSelection(start);
    if (composing) {
      composingStart = composingEnd = start;
    }
  }

  /// 文字を入れる（選んでいた範囲・変換中の文字は置き換える）。上流の AddText。
  void addText(String inserted) {
    _deleteSelected();
    if (composing) {
      text = text.replaceRange(composingStart, composingEnd, '');
      _collapseSelection(composingStart);
      composingEnd = composingStart + inserted.length;
    }
    final int position = selectionBase;
    text = text.replaceRange(position, position, inserted);
    _collapseSelection(position + inserted.length);
  }

  void beginComposing() {
    composing = true;
    composingStart = composingEnd = _selectionStart;
  }

  /// 変換中の文字を差し替える。上流の UpdateComposingText。
  void updateComposingText(String composingText) {
    if (!composing) {
      beginComposing();
    }
    final bool collapsed = composingStart == composingEnd;
    if (composingText.isEmpty && collapsed) {
      return;
    }
    final int start = collapsed ? _selectionStart : composingStart;
    final int end = collapsed ? _selectionEnd : composingEnd;
    text = text.replaceRange(start, end, composingText);
    composingStart = start;
    composingEnd = start + composingText.length;
    _collapseSelection(composingEnd);
  }

  void commitComposing() {
    if (composingStart == composingEnd) {
      return;
    }
    composingStart = composingEnd;
  }

  void endComposing() {
    composing = false;
    composingStart = composingEnd = 0;
  }

  bool moveCursorToBeginning() {
    if (_selectionCollapsed && selectionBase == 0) {
      return false;
    }
    _collapseSelection(0);
    return true;
  }

  bool moveCursorToEnd() {
    if (_selectionCollapsed && selectionBase == text.length) {
      return false;
    }
    _collapseSelection(text.length);
    return true;
  }

  bool selectToBeginning() {
    if (selectionExtent == 0) {
      return false;
    }
    selectionExtent = 0;
    return true;
  }

  bool selectToEnd() {
    if (selectionExtent == text.length) {
      return false;
    }
    selectionExtent = text.length;
    return true;
  }
}

/// 窓の中の四角（画素）。windowserver の `cursor` の行に書く。
class TextCursorRect {
  const TextCursorRect(this.x, this.y, this.width, this.height);

  final int x;
  final int y;
  final int width;
  final int height;

  @override
  bool operator ==(Object other) =>
      other is TextCursorRect && other.x == x && other.y == y && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);
}

/// 文字を打つ場所を windowserver へ言う口（窓のクライアントが受け持つ）。
abstract class TextCursorSink {
  /// [rect] が null なら「いまは文字を打つ場所が無い」。
  void setTextCursor(TextCursorRect? rect);
}

/// 文字を打つ係。上流の FlTextInputHandler にあたる。
class TextInputHandler {
  TextEditingModel model = TextEditingModel();
  int? _clientId;
  String _inputAction = 'TextInputAction.done';
  String _inputType = 'TextInputType.text';
  bool _enableDeltaModel = false;
  bool _shown = false;

  /// フレームワークが教える、編集欄の座標から窓の論理の座標への変換（列優先の 4×4）。
  List<double>? _transform;
  ui.Rect? _caretRect;
  ui.Rect? _markedTextRect;

  /// 文字を打つ場所を言う先（窓に繋がっていれば窓のクライアント）。
  TextCursorSink? cursorSink;
  TextCursorRect? _sentCursor;
  bool _sentNoCursor = false;

  bool get hasClient => _clientId != null;

  /// `flutter/textinput` の頼みを受ける。返事は JSONMethodCodec の封筒。
  ByteData? handleMethodCall(MethodCall call) {
    final Object? arguments = call.arguments;
    switch (call.method) {
      case 'TextInput.setClient':
        final list = arguments! as List<Object?>;
        _clientId = (list[0]! as num).toInt();
        _configure(list[1]! as Map<Object?, Object?>);
      case 'TextInput.updateConfig':
        _configure(arguments! as Map<Object?, Object?>);
      case 'TextInput.show':
        _shown = _inputType != _noneInputType;
        _syncCursor();
      case 'TextInput.hide':
        _shown = false;
        _syncCursor();
      case 'TextInput.clearClient':
        _clientId = null;
        _shown = false;
        _syncCursor();
      case 'TextInput.setEditingState':
        model.setEditingState(arguments! as Map<Object?, Object?>);
        _lastReportedText = model.text;
      case 'TextInput.setEditableSizeAndTransform':
        final Map<Object?, Object?> map = arguments! as Map<Object?, Object?>;
        _transform = (map['transform']! as List<Object?>).map((Object? value) => (value! as num).toDouble()).toList();
        _syncCursor();
      case 'TextInput.setMarkedTextRect':
        _markedTextRect = _rectOf(arguments);
        _syncCursor();
      case 'TextInput.setCaretRect':
        _caretRect = _rectOf(arguments);
        _syncCursor();
    }
    // setStyle・requestAutofill・finishAutofillContext・setSelectionRects などは受け取るだけ。
    return jsonCodec.encodeSuccessEnvelope(null);
  }

  void _configure(Map<Object?, Object?> configuration) {
    _inputAction = configuration['inputAction'] as String? ?? 'TextInputAction.done';
    final Object? inputType = configuration['inputType'];
    _inputType = inputType is Map ? (inputType['name'] as String? ?? 'TextInputType.text') : 'TextInputType.text';
    _enableDeltaModel = configuration['enableDeltaModel'] == true;
  }

  static ui.Rect? _rectOf(Object? arguments) {
    if (arguments is! Map) {
      return null;
    }
    final double x = (arguments['x'] as num? ?? 0).toDouble();
    final double y = (arguments['y'] as num? ?? 0).toDouble();
    final double width = (arguments['width'] as num? ?? -1).toDouble();
    final double height = (arguments['height'] as num? ?? -1).toDouble();
    if (width < 0 || height < 0) {
      return null;
    }
    return ui.Rect.fromLTWH(x, y, width, height);
  }

  /// 文字を打つ場所を windowserver へ言う。変換中なら変換中の文字の四角、そうでなければキャレットの四角。
  void _syncCursor() {
    final TextCursorSink? sink = cursorSink;
    if (sink == null) {
      return;
    }
    if (_clientId == null || !_shown) {
      // 一度も場所を言っていなければ黙っておく（申告しない窓のままにしておく）。
      if (_sentCursor != null && !_sentNoCursor) {
        _sentNoCursor = true;
        _sentCursor = null;
        sink.setTextCursor(null);
      }
      return;
    }
    final ui.Rect local =
        (model.composing ? _markedTextRect : null) ?? _caretRect ?? ui.Rect.zero;
    final List<double>? m = _transform;
    double tx(double x, double y) => m == null ? x : m[0] * x + m[4] * y + m[12];
    double ty(double x, double y) => m == null ? y : m[1] * x + m[5] * y + m[13];
    final double scale = EngineFlutterDisplay.instance.devicePixelRatio;
    final double left = tx(local.left, local.top) * scale;
    final double top = ty(local.left, local.top) * scale;
    final double right = tx(local.right, local.bottom) * scale;
    final double bottom = ty(local.right, local.bottom) * scale;
    final rect = TextCursorRect(
      left.round(),
      top.round(),
      (right - left).round().clamp(1, 1 << 20),
      (bottom - top).round().clamp(1, 1 << 20),
    );
    if (rect == _sentCursor) {
      return;
    }
    _sentCursor = rect;
    _sentNoCursor = false;
    sink.setTextCursor(rect);
  }

  /// IME の確定・キーを伴わない文字（windowserver の `text`）。上流の im_commit_cb。
  void commit(String text) {
    if (_clientId == null || text.isEmpty) {
      return;
    }
    model.addText(text);
    if (model.composing) {
      model.commitComposing();
      model.endComposing();
    }
    _updateEditingState();
  }

  /// 変換中の文字（windowserver の `preedit`）。空なら変換をやめた。上流の im_preedit_changed_cb・im_preedit_end_cb。
  void preedit(String text) {
    if (_clientId == null) {
      return;
    }
    if (text.isEmpty) {
      if (!model.composing) {
        return;
      }
      model.updateComposingText('');
      model.endComposing();
    } else {
      model.updateComposingText(text);
    }
    _updateEditingState();
    _syncCursor();
  }

  /// フレームワークが扱わなかった打鍵。上流の fl_text_input_handler_filter_keypress（GTK の IM の
  /// filter_keypress が文字を打つところは、windowserver が打鍵に添えた文字を入れる）。
  bool filterKeypress(GtkKeyEvent event) {
    if (_clientId == null || !event.isDown) {
      return false;
    }
    var changed = false;
    var doAction = false;
    final String? text = event.text;
    // Ctrl・⌘ を押しているときの文字は打たない（Alt を伴うものは AltGr・Option の文字なので打つ）
    final bool typesText = text != null &&
        text.isNotEmpty &&
        !text.runes.any((int rune) => rune < 0x20 || rune == 0x7f) &&
        (!(event.control || event.meta) || event.alt);
    if (typesText) {
      model.addText(text);
      if (model.composing) {
        model.commitComposing();
        model.endComposing();
      }
      changed = true;
    } else {
      switch (event.keyval) {
        case 0xff57: // End
        case 0xff9c: // KP_End
          changed = event.shift ? model.selectToEnd() : model.moveCursorToEnd();
        case 0xff0d: // Return
        case 0xff8d: // KP_Enter
        case 0xfe34: // ISO_Enter
          if (_inputType == _multilineInputType && _inputAction == _newlineInputAction) {
            model.addText('\n');
            changed = true;
          }
          doAction = true;
        case 0xff50: // Home
        case 0xff95: // KP_Home
          changed = event.shift ? model.selectToBeginning() : model.moveCursorToBeginning();
      }
    }
    if (changed) {
      _updateEditingState();
    }
    if (doAction) {
      _invoke('TextInputClient.performAction', <Object?>[_clientId, _inputAction]);
    }
    return changed;
  }

  void _updateEditingState() {
    final int? clientId = _clientId;
    if (clientId == null) {
      return;
    }
    // 差分で受けるクライアント（enableDeltaModel）にも、上流の updateEditingStateWithDeltas と同じ意味の
    // 「全体を置き換える差分」で渡す。
    if (_enableDeltaModel) {
      final Map<String, Object?> state = model.editingState;
      _invoke('TextInputClient.updateEditingStateWithDeltas', <Object?>[
        clientId,
        <String, Object?>{
          'deltas': <Object?>[
            <String, Object?>{
              'oldText': _lastReportedText,
              'deltaText': model.text,
              'deltaStart': 0,
              'deltaEnd': _lastReportedText.length,
              for (final MapEntry<String, Object?> entry in state.entries)
                if (entry.key != 'text') entry.key: entry.value,
            },
          ],
        },
      ]);
    } else {
      _invoke('TextInputClient.updateEditingState', <Object?>[clientId, model.editingState]);
    }
    _lastReportedText = model.text;
  }

  /// フレームワークが知っている文字（差分の oldText）
  String _lastReportedText = '';

  void _invoke(String method, Object? arguments) {
    EnginePlatformDispatcher.instance.invokeOnPlatformMessage(
      'flutter/textinput',
      jsonCodec.encodeMethodCall(MethodCall(method, arguments)),
      (_) {},
    );
  }
}
