// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// `shared_preferences` の保存（`plugins.flutter.io/shared_preferences` のチャンネル）をファイルで受ける。
//
// BrowserOS のアプリはプラグインの登録（registrant）を持たないので、shared_preferences は既定の
// MethodChannelSharedPreferencesStore のまま、このチャンネルへ getAll・setString などを送ってくる。
// ここはそれを受けて、キーと値の表をファイルに保つ。
//
// ファイルの中身は、ウェブ版の shared_preferences（shared_preferences_web）が localStorage に書くものと
// 同じにしてある。キー（`flutter.` で始まる）ごとに、値を JSON にした文字列を持つ JSON の表で、
// 書き込みのたびに表をまるごと書き直す（localStorage をファイルに写していた前の形と同じファイルが読める）。
//
// 置き場は環境変数 FLUTTER_LOCAL_STORAGE。無ければ shared_preferences_linux と同じく
// `$XDG_DATA_HOME`（無ければ `$HOME/.local/share`）の下の `flutter/shared_preferences.json`。

import 'dart:convert';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';

/// `shared_preferences` の表。
class PreferencesStore {
  PreferencesStore(this.path);

  /// 環境変数から置き場を決める。
  factory PreferencesStore.fromEnvironment() {
    final String? explicit = getEnvironmentVariable('FLUTTER_LOCAL_STORAGE');
    if (explicit != null && explicit.isNotEmpty) {
      return PreferencesStore(explicit);
    }
    final String? dataHome = getEnvironmentVariable('XDG_DATA_HOME');
    final String base = dataHome != null && dataHome.isNotEmpty
        ? dataHome
        : '${getEnvironmentVariable('HOME') ?? '/tmp'}/.local/share';
    return PreferencesStore('$base/flutter/shared_preferences.json');
  }

  final String path;

  /// キー → 値を JSON にした文字列（localStorage と同じ形）
  late final Map<String, String> _items = _load();

  Map<String, String> _load() {
    final Uint8List? bytes = readFileBytes(path);
    if (bytes == null) {
      return <String, String>{};
    }
    try {
      final Object? decoded = json.decode(utf8.decode(bytes));
      if (decoded is Map) {
        return <String, String>{
          for (final MapEntry<Object?, Object?> entry in decoded.entries) '${entry.key}': '${entry.value}',
        };
      }
    } catch (_) {
      // 壊れていたら空で始める（腐った localStorage を捨てるブラウザーと同じ）。
    }
    return <String, String>{};
  }

  bool _store() {
    final int slash = path.lastIndexOf('/');
    if (slash > 0) {
      makeDirectories(path.substring(0, slash));
    }
    return writeFileBytes(path, utf8.encode(json.encode(_items)));
  }

  static bool _matches(String key, String prefix, List<Object?>? allowList) =>
      key.startsWith(prefix) && (allowList == null || allowList.contains(key));

  Map<String, Object> _getAll(String prefix, List<Object?>? allowList) {
    final result = <String, Object>{};
    _items.forEach((String key, String value) {
      if (!_matches(key, prefix, allowList)) {
        return;
      }
      try {
        final Object? decoded = json.decode(value);
        if (decoded is List) {
          result[key] = decoded.map((Object? item) => '$item').toList();
        } else if (decoded != null) {
          result[key] = decoded;
        }
      } catch (_) {
        // JSON でない値（ほかのものが書いた文字列）は飛ばす（shared_preferences_web と同じ）。
      }
    });
    return result;
  }

  /// チャンネルの頼みを受ける。返事は StandardMethodCodec の封筒。
  ByteData? handleMethodCall(MethodCall call) {
    final Object? arguments = call.arguments;
    final Map<Object?, Object?> map = arguments is Map ? arguments : const <Object?, Object?>{};
    switch (call.method) {
      case 'getAll':
        return standardCodec.encodeSuccessEnvelope(_getAll('flutter.', null));
      case 'getAllWithParameters':
        return standardCodec.encodeSuccessEnvelope(
          _getAll(map['prefix'] as String? ?? '', map['allowList'] as List<Object?>?),
        );
      case 'setBool':
      case 'setInt':
      case 'setDouble':
      case 'setString':
      case 'setStringList':
        _items[map['key']! as String] = json.encode(map['value']);
        return standardCodec.encodeSuccessEnvelope(_store());
      case 'remove':
        _items.remove(map['key']! as String);
        return standardCodec.encodeSuccessEnvelope(_store());
      case 'clear':
        _items.removeWhere((String key, _) => key.startsWith('flutter.'));
        return standardCodec.encodeSuccessEnvelope(_store());
      case 'clearWithParameters':
        final String prefix = map['prefix'] as String? ?? '';
        final List<Object?>? allowList = map['allowList'] as List<Object?>?;
        _items.removeWhere((String key, _) => _matches(key, prefix, allowList));
        return standardCodec.encodeSuccessEnvelope(_store());
    }
    return null;
  }
}
