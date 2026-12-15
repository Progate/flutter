// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// windowserver の `key` の行を、Flutter のキーの出来事にする。
//
// 手本は上流の Linux の embedder（shell/platform/linux の fl_keyboard_manager・
// fl_key_embedder_responder・fl_key_channel_responder）で、1 つの打鍵を次の順に渡す。
//
//  1. [ui.KeyData]（`onKeyData`。フレームワークの HardwareKeyboard になる）
//  2. `flutter/keyevent` の JSON（keymap `linux`・toolkit `gtk`。RawKeyboard になる）
//  3. どちらも扱わなければ、文字を打つ係（[TextInputHandler.filterKeypress]）
//
// windowserver が送るのはキーの番号（evdev の `KEY_*`）と、その打鍵が産んだ文字と、ホストの配列で
// 決まった記号（`key-symbols` と言った接続だけ）である。GTK の keyval は記号から決め、記号の無い
// 名前の付いたキー（Enter・矢印など）は番号から決める。X の keycode は evdev の番号 + 8。
//
// 文字はキーの番号から作らない。打った文字は `key` に添えられた文字か `text` の行で届く
// （→ packages/browser-os の windowserver/protocol.ts）。
//
// **⌘ を Ctrl にする（xkb の `altwin:ctrl_win`）。** 環境変数 XKB_DEFAULT_OPTIONS（libxkbcommon が既定の
// 配列の選択肢として読むもの）に `altwin:ctrl_win` があれば、⌘（KEY_LEFTMETA・KEY_RIGHTMETA）の keysym を
// Control_L・Control_R にし、修飾キーの印も Control にする。X/Wayland の Linux でこの選択肢を入れたときと同じで、
// 変わるのは keysym（logical と GDK の印）だけ、キーの位置（physical・scanCode）は ⌘ のまま。アプリは Linux として
// 動くのでフレームワークの編集・選択のショートカットは Ctrl で引くが、Mac のホストから打つ人は ⌘C・⌘V・⌘A・⌘Z と
// 打つ。Ctrl はそのまま Ctrl なので、どちらで打っても効く（browser-egui の ⌘ も Ctrl も command にする決まりと同じ）。
// 入れるのは Mac のホストで起こすとき（→ packages/browser-flutter の flutter-process.ts）。

import 'dart:async';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

/// Flutter のキーの番号の面（`LogicalKeyboardKey` の planes）。
const int _unicodePlane = 0x00000000000;
const int _gtkPlane = 0x01500000000;

/// GDK の修飾キーの印（`GdkModifierType`）。フレームワークの GtkKeyHelper が読む。
const int _gdkShiftMask = 1 << 0;
const int _gdkLockMask = 1 << 1;
const int _gdkControlMask = 1 << 2;
const int _gdkMod1Mask = 1 << 3;
const int _gdkSuperMask = 1 << 26;

/// 文字のキーでないキーの GTK の keyval（evdev の番号から）。テンキーは NumLock が入った形。
/// ⌘（KEY_LEFTMETA・KEY_RIGHTMETA）は Meta にする（フレームワークの isMetaPressed が見るもの）。
const Map<int, int> _evdevToKeyval = <int, int>{
  1: 0xff1b, // Escape
  14: 0xff08, // BackSpace
  15: 0xff09, // Tab
  28: 0xff0d, // Return
  29: 0xffe3, // Control_L
  42: 0xffe1, // Shift_L
  54: 0xffe2, // Shift_R
  55: 0xffaa, // KP_Multiply
  56: 0xffe9, // Alt_L
  58: 0xffe5, // Caps_Lock
  59: 0xffbe, // F1
  60: 0xffbf,
  61: 0xffc0,
  62: 0xffc1,
  63: 0xffc2,
  64: 0xffc3,
  65: 0xffc4,
  66: 0xffc5,
  67: 0xffc6,
  68: 0xffc7, // F10
  69: 0xff7f, // Num_Lock
  70: 0xff14, // Scroll_Lock
  71: 0xffb7, // KP_7
  72: 0xffb8,
  73: 0xffb9,
  74: 0xffad, // KP_Subtract
  75: 0xffb4,
  76: 0xffb5,
  77: 0xffb6,
  78: 0xffab, // KP_Add
  79: 0xffb1,
  80: 0xffb2,
  81: 0xffb3,
  82: 0xffb0, // KP_0
  83: 0xffae, // KP_Decimal
  87: 0xffc8, // F11
  88: 0xffc9, // F12
  96: 0xff8d, // KP_Enter
  97: 0xffe4, // Control_R
  98: 0xffaf, // KP_Divide
  99: 0xff61, // Print
  100: 0xffea, // Alt_R
  102: 0xff50, // Home
  103: 0xff52, // Up
  104: 0xff55, // Page_Up
  105: 0xff51, // Left
  106: 0xff53, // Right
  107: 0xff57, // End
  108: 0xff54, // Down
  109: 0xff56, // Page_Down
  110: 0xff63, // Insert
  111: 0xffff, // Delete
  119: 0xff13, // Pause
  125: 0xffe7, // Meta_L
  126: 0xffe8, // Meta_R
  127: 0xff67, // Menu
};

/// 記号が届かなかったとき（ホストが決められなかったキー）の、US 配列の文字（Shift 無し・有り）。
const Map<int, String> _usLayout = <int, String>{
  2: '1!', 3: '2@', 4: '3#', 5: '4\$', 6: '5%', 7: '6^', 8: '7&', 9: '8*', 10: '9(', 11: '0)',
  12: '-_', 13: '=+', 16: 'qQ', 17: 'wW', 18: 'eE', 19: 'rR', 20: 'tT', 21: 'yY', 22: 'uU',
  23: 'iI', 24: 'oO', 25: 'pP', 26: '[{', 27: ']}', 30: 'aA', 31: 'sS', 32: 'dD', 33: 'fF',
  34: 'gG', 35: 'hH', 36: 'jJ', 37: 'kK', 38: 'lL', 39: ';:', 40: "'\"", 41: '`~', 43: '\\|',
  44: 'zZ', 45: 'xX', 46: 'cC', 47: 'vV', 48: 'bB', 49: 'nN', 50: 'mM', 51: ',<', 52: '.>',
  53: '/?', 57: '  ',
};

/// GTK の keyval が表す文字（`gdk_keyval_to_unicode` の要るぶん）。無ければ 0。
int _keyvalToUnicode(int keyval) {
  if ((keyval >= 0x20 && keyval <= 0x7e) || (keyval >= 0xa0 && keyval <= 0xff)) {
    return keyval;
  }
  if (keyval & 0xff000000 == 0x01000000) {
    return keyval & 0x00ffffff;
  }
  if (keyval >= 0xffb0 && keyval <= 0xffb9) {
    return 0x30 + keyval - 0xffb0;
  }
  return switch (keyval) {
    0xff08 => 0x08, // BackSpace
    0xff09 => 0x09, // Tab
    0xff0d || 0xff8d => 0x0d, // Return・KP_Enter
    0xff1b => 0x1b, // Escape
    0xffff => 0x7f, // Delete
    0xffaa => 0x2a, // KP_Multiply
    0xffab => 0x2b, // KP_Add
    0xffad => 0x2d, // KP_Subtract
    0xffae => 0x2e, // KP_Decimal
    0xffaf => 0x2f, // KP_Divide
    _ => 0,
  };
}

/// 文字 1 つの GTK の keyval（Latin-1 はそのまま、それより上は 0x01000000 を足す）。
int _unicodeToKeyval(int codePoint) =>
    (codePoint >= 0x20 && codePoint <= 0x7e) || (codePoint >= 0xa0 && codePoint <= 0xff)
        ? codePoint
        : 0x01000000 | codePoint;

int _toLower(int keyval) {
  if ((keyval >= 0x41 && keyval <= 0x5a) || (keyval >= 0xc0 && keyval <= 0xde && keyval != 0xd7)) {
    return keyval + 0x20;
  }
  return keyval;
}

/// XKB_DEFAULT_OPTIONS（`,` 区切り）に `altwin:ctrl_win` があるか。あれば ⌘ を Ctrl にする。
bool _commandIsControlFromEnvironment() {
  final String options = getEnvironmentVariable('XKB_DEFAULT_OPTIONS') ?? '';
  return options.split(',').map((String option) => option.trim()).contains('altwin:ctrl_win');
}

/// ⌘（evdev の番号）を Ctrl にしたときの keyval（`altwin:ctrl_win` の Control_L・Control_R）。
const Map<int, int> _commandAsControlKeyval = <int, int>{
  125: 0xffe3, // Control_L
  126: 0xffe4, // Control_R
};

/// 修飾キー（evdev の番号）と、その GDK の印。
const Map<int, int> _modifierMasks = <int, int>{
  42: _gdkShiftMask,
  54: _gdkShiftMask,
  29: _gdkControlMask,
  97: _gdkControlMask,
  56: _gdkMod1Mask,
  100: _gdkMod1Mask,
  125: _gdkSuperMask,
  126: _gdkSuperMask,
};

const int _evdevCapsLock = 58;

/// windowserver の `key` の 1 行。
class WindowKey {
  WindowKey({required this.state, required this.code, this.text, this.symbol});

  /// `down`・`up`・`repeat`
  final String state;

  /// evdev のキーの番号
  final int code;

  /// その打鍵が産んだ文字
  final String? text;

  /// ホストの配列で決まったキーの記号（Shift は効き、Ctrl・Alt・⌘ は効かない）
  final String? symbol;

  bool get isDown => state != 'up';
}

/// GTK の形に直した打鍵（文字を打つ係が読む）。
class GtkKeyEvent {
  GtkKeyEvent({required this.isDown, required this.keyval, required this.state, required this.text});

  final bool isDown;
  final int keyval;

  /// 打鍵の前の修飾キーの印（GDK の決まり）
  final int state;

  /// その打鍵が産んだ文字（windowserver が添えたもの）
  final String? text;

  bool get shift => state & _gdkShiftMask != 0;
  bool get control => state & _gdkControlMask != 0;
  bool get alt => state & _gdkMod1Mask != 0;
  bool get meta => state & _gdkSuperMask != 0;
}

/// 打鍵を Flutter へ渡す係。上流の Linux の FlKeyboardManager にあたる。
class BrowserOSKeyboard {
  BrowserOSKeyboard({required this.textInput, bool? commandIsControl})
    : commandIsControl = commandIsControl ?? _commandIsControlFromEnvironment();

  final TextInputHandler textInput;

  /// ⌘ を Ctrl にするか（XKB_DEFAULT_OPTIONS の `altwin:ctrl_win`）
  final bool commandIsControl;

  final Stopwatch _clock = Stopwatch()..start();

  /// 押されているキー（physical → logical）。上流の pressing_records。
  final Map<int, int> _pressing = <int, int>{};

  /// 押されている修飾キー（evdev の番号）
  final Set<int> _modifiers = <int>{};
  bool _capsLock = false;

  /// 押されているキーの、押したときに決めた keyval（離すときは記号が届かないので、ここから引く）
  final Map<int, int> _keyvals = <int, int>{};

  /// フレームワークの返事を待つ長さ。返事が来ないまま次の打鍵を止め続けないための上限
  static const Duration _responseTimeout = Duration(seconds: 2);

  /// `flutter/keyboard` の `getKeyboardState` の答え（押されているキーの physical → logical）
  Map<int, int> get pressedKeys => Map<int, int>.of(_pressing);

  /// 修飾キーの GDK の印。修飾キーでなければ null
  int? _maskOf(int code) => commandIsControl && _commandAsControlKeyval.containsKey(code) ? _gdkControlMask : _modifierMasks[code];

  int get _state {
    var state = 0;
    for (final int code in _modifiers) {
      state |= _maskOf(code) ?? 0;
    }
    if (_capsLock) {
      state |= _gdkLockMask;
    }
    return state;
  }

  int _keyvalOf(WindowKey key) {
    final int? special = (commandIsControl ? _commandAsControlKeyval[key.code] : null) ?? _evdevToKeyval[key.code];
    if (special != null) {
      return special;
    }
    final String? symbol = key.symbol;
    if (symbol != null && symbol.runes.length == 1 && symbol.runes.first >= 0x20) {
      return _unicodeToKeyval(symbol.runes.first);
    }
    final String? us = _usLayout[key.code];
    if (us != null) {
      final bool shifted = _state & _gdkShiftMask != 0;
      return us.codeUnitAt(shifted ? 1 : 0);
    }
    // 名前を知らないキーは X の keycode のまま GTK の面に置く（上流と同じく番号を作る）
    return 0;
  }

  /// 打鍵 1 つを渡し終えるまで待つ。
  Future<void> handleKey(WindowKey key) async {
    final bool isDown = key.isDown;
    final int stateBefore = _state;
    final int keyval = isDown ? _keyvalOf(key) : (_keyvals[key.code] ?? _keyvalOf(key));
    if (isDown) {
      _keyvals[key.code] = keyval;
    } else {
      _keyvals.remove(key.code);
    }
    if (_maskOf(key.code) != null) {
      if (isDown) {
        _modifiers.add(key.code);
      } else {
        _modifiers.remove(key.code);
      }
    }
    if (key.code == _evdevCapsLock && isDown && key.state == 'down') {
      _capsLock = !_capsLock;
    }

    final int scanCode = key.code + 8;
    final int physical = _xkbToPhysicalKey[scanCode] ?? (scanCode | _gtkPlane);
    final int logicalFromEvent =
        _gtkKeyvalToLogicalKey[keyval] ??
        (keyval == 0 ? (scanCode | _gtkPlane) : keyval < 256 ? (_toLower(keyval) | _unicodePlane) : (keyval | _gtkPlane));
    final int unicode = _keyvalToUnicode(keyval);
    // 文字のキーは、配列で決まった logical を両方の係へ同じく渡す（上流の specified_logical_key）
    final int? specifiedLogicalKey = keyval > 0 && keyval < 256 ? logicalFromEvent : null;

    final List<Future<bool>> responses = <Future<bool>>[_sendKeyData(physical, logicalFromEvent, isDown, unicode)];
    responses.add(_sendRawKeyEvent(isDown, scanCode, keyval, stateBefore, unicode, specifiedLogicalKey));
    final List<bool> handled = await Future.wait(responses);
    if (handled.any((bool value) => value)) {
      return;
    }
    textInput.filterKeypress(GtkKeyEvent(isDown: isDown, keyval: keyval, state: stateBefore, text: key.text));
  }

  Future<bool> _sendKeyData(int physical, int logical, bool isDown, int unicode) {
    final int? recorded = _pressing[physical];
    final ui.KeyEventType type;
    if (isDown) {
      type = recorded != null ? ui.KeyEventType.repeat : ui.KeyEventType.down;
    } else {
      if (recorded == null) {
        // 押した記録の無いキーを離した（上流と同じく、扱ったことにして何も送らない）
        return Future<bool>.value(true);
      }
      type = ui.KeyEventType.up;
    }
    if (type == ui.KeyEventType.down) {
      _pressing[physical] = logical;
    } else if (type == ui.KeyEventType.up) {
      _pressing.remove(physical);
    }
    final data = ui.KeyData(
      timeStamp: _clock.elapsed,
      type: type,
      physical: physical,
      logical: recorded ?? logical,
      character: isDown && unicode != 0 ? String.fromCharCode(unicode) : null,
      synthesized: false,
    );
    final completer = Completer<bool>();
    EnginePlatformDispatcher.instance.invokeOnKeyData(data, completer.complete);
    return completer.future.timeout(_responseTimeout, onTimeout: () => false);
  }

  /// `flutter/keyevent` へ送る（上流の fl_key_channel_responder と同じ形）。返事の `handled` を返す。
  Future<bool> _sendRawKeyEvent(
    bool isDown,
    int scanCode,
    int keyval,
    int modifiers,
    int unicode,
    int? specifiedLogicalKey,
  ) {
    final message = <String, Object?>{
      'type': isDown ? 'keydown' : 'keyup',
      'keymap': 'linux',
      'scanCode': scanCode,
      'toolkit': 'gtk',
      'keyCode': keyval,
      'modifiers': modifiers,
      if (unicode != 0) 'unicodeScalarValues': unicode,
      if (specifiedLogicalKey != null) 'specifiedLogicalKey': specifiedLogicalKey,
    };
    final completer = Completer<bool>();
    EnginePlatformDispatcher.instance.invokeOnPlatformMessage(
      'flutter/keyevent',
      const JSONMessageCodec().encodeMessage(message),
      (ByteData? response) {
        final Object? decoded = response == null ? null : const JSONMessageCodec().decodeMessage(response);
        completer.complete(decoded is Map && decoded['handled'] == true);
      },
    );
    return completer.future.timeout(_responseTimeout, onTimeout: () => false);
  }

  /// 窓から焦点が外れた。押されていたキーは、離したことにする（上流は次の打鍵の修飾キーの印で揃える）。
  void releaseAll() {
    for (final MapEntry<int, int> entry in _pressing.entries.toList()) {
      EnginePlatformDispatcher.instance.invokeOnKeyData(
        ui.KeyData(
          timeStamp: _clock.elapsed,
          type: ui.KeyEventType.up,
          physical: entry.key,
          logical: entry.value,
          character: null,
          synthesized: true,
        ),
        (_) {},
      );
    }
    _pressing.clear();
    _modifiers.clear();
    _keyvals.clear();
  }
}

// 上流の fl_key_mapping.g.cc の写し（X の keycode → physical、GTK の keyval → logical）。
// packages/flutter/lib/src/services/keyboard_maps.g.dart から、使うキーのぶんだけ取り出した。
const Map<int, int> _xkbToPhysicalKey = <int, int>{
  9: 0x00000070029, // escape
  10: 0x0000007001e, // digit1
  11: 0x0000007001f, // digit2
  12: 0x00000070020, // digit3
  13: 0x00000070021, // digit4
  14: 0x00000070022, // digit5
  15: 0x00000070023, // digit6
  16: 0x00000070024, // digit7
  17: 0x00000070025, // digit8
  18: 0x00000070026, // digit9
  19: 0x00000070027, // digit0
  20: 0x0000007002d, // minus
  21: 0x0000007002e, // equal
  22: 0x0000007002a, // backspace
  23: 0x0000007002b, // tab
  24: 0x00000070014, // keyQ
  25: 0x0000007001a, // keyW
  26: 0x00000070008, // keyE
  27: 0x00000070015, // keyR
  28: 0x00000070017, // keyT
  29: 0x0000007001c, // keyY
  30: 0x00000070018, // keyU
  31: 0x0000007000c, // keyI
  32: 0x00000070012, // keyO
  33: 0x00000070013, // keyP
  34: 0x0000007002f, // bracketLeft
  35: 0x00000070030, // bracketRight
  36: 0x00000070028, // enter
  37: 0x000000700e0, // controlLeft
  38: 0x00000070004, // keyA
  39: 0x00000070016, // keyS
  40: 0x00000070007, // keyD
  41: 0x00000070009, // keyF
  42: 0x0000007000a, // keyG
  43: 0x0000007000b, // keyH
  44: 0x0000007000d, // keyJ
  45: 0x0000007000e, // keyK
  46: 0x0000007000f, // keyL
  47: 0x00000070033, // semicolon
  48: 0x00000070034, // quote
  49: 0x00000070035, // backquote
  50: 0x000000700e1, // shiftLeft
  51: 0x00000070031, // backslash
  52: 0x0000007001d, // keyZ
  53: 0x0000007001b, // keyX
  54: 0x00000070006, // keyC
  55: 0x00000070019, // keyV
  56: 0x00000070005, // keyB
  57: 0x00000070011, // keyN
  58: 0x00000070010, // keyM
  59: 0x00000070036, // comma
  60: 0x00000070037, // period
  61: 0x00000070038, // slash
  62: 0x000000700e5, // shiftRight
  63: 0x00000070055, // numpadMultiply
  64: 0x000000700e2, // altLeft
  65: 0x0000007002c, // space
  66: 0x00000070039, // capsLock
  67: 0x0000007003a, // f1
  68: 0x0000007003b, // f2
  69: 0x0000007003c, // f3
  70: 0x0000007003d, // f4
  71: 0x0000007003e, // f5
  72: 0x0000007003f, // f6
  73: 0x00000070040, // f7
  74: 0x00000070041, // f8
  75: 0x00000070042, // f9
  76: 0x00000070043, // f10
  77: 0x00000070053, // numLock
  78: 0x00000070047, // scrollLock
  79: 0x0000007005f, // numpad7
  80: 0x00000070060, // numpad8
  81: 0x00000070061, // numpad9
  82: 0x00000070056, // numpadSubtract
  83: 0x0000007005c, // numpad4
  84: 0x0000007005d, // numpad5
  85: 0x0000007005e, // numpad6
  86: 0x00000070057, // numpadAdd
  87: 0x00000070059, // numpad1
  88: 0x0000007005a, // numpad2
  89: 0x0000007005b, // numpad3
  90: 0x00000070062, // numpad0
  91: 0x00000070063, // numpadDecimal
  93: 0x00000070094, // lang5
  94: 0x00000070064, // intlBackslash
  95: 0x00000070044, // f11
  96: 0x00000070045, // f12
  97: 0x00000070087, // intlRo
  98: 0x00000070092, // lang3
  99: 0x00000070093, // lang4
  100: 0x0000007008a, // convert
  101: 0x00000070088, // kanaMode
  102: 0x0000007008b, // nonConvert
  104: 0x00000070058, // numpadEnter
  105: 0x000000700e4, // controlRight
  106: 0x00000070054, // numpadDivide
  107: 0x00000070046, // printScreen
  108: 0x000000700e6, // altRight
  110: 0x0000007004a, // home
  111: 0x00000070052, // arrowUp
  112: 0x0000007004b, // pageUp
  113: 0x00000070050, // arrowLeft
  114: 0x0000007004f, // arrowRight
  115: 0x0000007004d, // end
  116: 0x00000070051, // arrowDown
  117: 0x0000007004e, // pageDown
  118: 0x00000070049, // insert
  119: 0x0000007004c, // delete
  121: 0x0000007007f, // audioVolumeMute
  122: 0x00000070081, // audioVolumeDown
  123: 0x00000070080, // audioVolumeUp
  124: 0x00000070066, // power
  125: 0x00000070067, // numpadEqual
  126: 0x000000700d7, // numpadSignChange
  127: 0x00000070048, // pause
  128: 0x000000c029f, // showAllWindows
  129: 0x00000070085, // numpadComma
  130: 0x00000070090, // lang1
  131: 0x00000070091, // lang2
  132: 0x00000070089, // intlYen
  133: 0x000000700e3, // metaLeft
  134: 0x000000700e7, // metaRight
  135: 0x00000070065, // contextMenu
  136: 0x000000c0226, // browserStop
  137: 0x00000070079, // again
  139: 0x0000007007a, // undo
  140: 0x00000070077, // select
  141: 0x0000007007c, // copy
  142: 0x00000070074, // open
  143: 0x0000007007d, // paste
  144: 0x0000007007e, // find
  145: 0x0000007007b, // cut
  146: 0x00000070075, // help
  148: 0x000000c0192, // launchApp2
  150: 0x00000010082, // sleep
  151: 0x00000010083, // wakeUp
  152: 0x000000c0194, // launchApp1
  158: 0x000000c0196, // launchInternetBrowser
  160: 0x000000c019e, // lockScreen
  163: 0x000000c018a, // launchMail
  164: 0x000000c022a, // browserFavorites
  166: 0x000000c0224, // browserBack
  167: 0x000000c0225, // browserForward
  169: 0x000000c00b8, // eject
  171: 0x000000c00b5, // mediaTrackNext
  172: 0x000000c00cd, // mediaPlayPause
  173: 0x000000c00b6, // mediaTrackPrevious
  174: 0x000000c00b7, // mediaStop
  175: 0x000000c00b2, // mediaRecord
  176: 0x000000c00b4, // mediaRewind
  177: 0x000000c008c, // launchPhone
  179: 0x000000c0183, // mediaSelect
  180: 0x000000c0223, // browserHome
  181: 0x000000c0227, // browserRefresh
  182: 0x000000c0094, // exit
  187: 0x000000700b6, // numpadParenLeft
  188: 0x000000700b7, // numpadParenRight
  189: 0x000000c0201, // newKey
  190: 0x000000c0279, // redo
  191: 0x00000070068, // f13
  192: 0x00000070069, // f14
  193: 0x0000007006a, // f15
  194: 0x0000007006b, // f16
  195: 0x0000007006c, // f17
  196: 0x0000007006d, // f18
  197: 0x0000007006e, // f19
  198: 0x0000007006f, // f20
  199: 0x00000070070, // f21
  200: 0x00000070071, // f22
  201: 0x00000070072, // f23
  202: 0x00000070073, // f24
  209: 0x000000c00b1, // mediaPause
  214: 0x000000c0203, // close
  215: 0x000000c00b0, // mediaPlay
  216: 0x000000c00b3, // mediaFastForward
  217: 0x000000c00e5, // bassBoost
  218: 0x000000c0208, // print
  225: 0x000000c0221, // browserSearch
  232: 0x000000c0070, // brightnessDown
  233: 0x000000c006f, // brightnessUp
  235: 0x000000100b5, // displayToggleIntExt
  237: 0x000000c007a, // kbdIllumDown
  238: 0x000000c0079, // kbdIllumUp
  239: 0x000000c028c, // mailSend
  240: 0x000000c0289, // mailReply
  241: 0x000000c028b, // mailForward
  242: 0x000000c0207, // save
  243: 0x000000c01a7, // launchDocuments
  252: 0x000000c0075, // brightnessAuto
  256: 0x00000000018, // microphoneMuteToggle
};
const Map<int, int> _gtkKeyvalToLogicalKey = <int, int>{
  0xff1b: 0x0010000001b, // escape
  0xff08: 0x00100000008, // backspace
  0xff09: 0x00100000009, // tab
  0xff0d: 0x0010000000d, // enter
  0xffe3: 0x00200000100, // controlLeft
  0xffe1: 0x00200000102, // shiftLeft
  0xffe2: 0x00200000103, // shiftRight
  0xffe9: 0x00200000104, // altLeft
  0xffe5: 0x00100000104, // capsLock
  0xffbe: 0x00100000801, // f1
  0xffbf: 0x00100000802, // f2
  0xffc0: 0x00100000803, // f3
  0xffc1: 0x00100000804, // f4
  0xffc2: 0x00100000805, // f5
  0xffc3: 0x00100000806, // f6
  0xffc4: 0x00100000807, // f7
  0xffc5: 0x00100000808, // f8
  0xffc6: 0x00100000809, // f9
  0xffc7: 0x0010000080a, // f10
  0xff7f: 0x0010000010a, // numLock
  0xff14: 0x0010000010c, // scrollLock
  0xffb0: 0x00200000230, // numpad0
  0xffb1: 0x00200000231, // numpad1
  0xffb2: 0x00200000232, // numpad2
  0xffb3: 0x00200000233, // numpad3
  0xffb4: 0x00200000234, // numpad4
  0xffb5: 0x00200000235, // numpad5
  0xffb6: 0x00200000236, // numpad6
  0xffb7: 0x00200000237, // numpad7
  0xffb8: 0x00200000238, // numpad8
  0xffb9: 0x00200000239, // numpad9
  0xffad: 0x0020000022d, // numpadSubtract
  0xffab: 0x0020000022b, // numpadAdd
  0xffae: 0x0000000002e, // period
  0xffaa: 0x0020000022a, // numpadMultiply
  0xffaf: 0x0020000022f, // numpadDivide
  0xff8d: 0x0020000020d, // numpadEnter
  0xffc8: 0x0010000080b, // f11
  0xffc9: 0x0010000080c, // f12
  0xffe4: 0x00200000101, // controlRight
  0xffea: 0x00200000105, // altRight
  0xff50: 0x00100000306, // home
  0xff52: 0x00100000304, // arrowUp
  0xff55: 0x00100000308, // pageUp
  0xff51: 0x00100000302, // arrowLeft
  0xff53: 0x00100000303, // arrowRight
  0xff57: 0x00100000305, // end
  0xff54: 0x00100000301, // arrowDown
  0xff56: 0x00100000307, // pageDown
  0xff63: 0x00100000407, // insert
  0xffff: 0x0010000007f, // delete
  0xff13: 0x00100000509, // pause
  0xffe7: 0x00200000106, // metaLeft
  0xffe8: 0x00200000107, // metaRight
  0xff67: 0x00100000505, // contextMenu
  0xff61: 0x00100000a0c, // print
};
