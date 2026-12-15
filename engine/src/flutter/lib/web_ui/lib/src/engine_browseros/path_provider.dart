// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// アプリの置き場（`plugins.flutter.io/path_provider` のチャンネル）を答える。
//
// BrowserOS のアプリはプラグインの登録（registrant）を持たないので、path_provider は既定の
// MethodChannelPathProvider のまま、このチャンネルへ getTemporaryDirectory などを送ってくる。ここは Linux の実装
// （path_provider_linux）と同じ置き場を答える。
//
// - 一時: $TMPDIR（無ければ /tmp）
// - アプリの支え・キャッシュ: $XDG_DATA_HOME・$XDG_CACHE_HOME（無ければ ~/.local/share・~/.cache）の下の
//   アプリの名前のディレクトリ（無ければ作る）。名前は path_provider_linux では GApplication の id で、
//   BrowserOS のアプリは持たないので `flutter` にする（shared_preferences の保存（→ preferences.dart）が
//   path_provider_linux と同じく `<支え>/shared_preferences.json` に当たる）
// - 書類・ダウンロード: xdg-user-dir と同じく ~/.config/user-dirs.dirs の XDG_DOCUMENTS_DIR・XDG_DOWNLOAD_DIR
//   （無ければ $HOME）
//
// Linux の実装の持たないもの（ライブラリー・外部の置き場）には答えない（フレームワークには
// MissingPluginException になる）。

import 'dart:convert';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';

/// `plugins.flutter.io/path_provider` を受ける係。
class PathProviderHandler {
  static const String channel = 'plugins.flutter.io/path_provider';

  /// アプリの名前（置き場のディレクトリの名前）
  static const String applicationId = 'flutter';

  /// チャンネルの頼みを受ける。返事は StandardMethodCodec の封筒（答えないものは null）。
  ByteData? handleMethodCall(MethodCall call) {
    final String? path = switch (call.method) {
      'getTemporaryDirectory' => _temporary(),
      'getApplicationSupportDirectory' => _created('${_xdgHome('XDG_DATA_HOME', '.local/share')}/$applicationId'),
      'getApplicationCacheDirectory' => _created('${_xdgHome('XDG_CACHE_HOME', '.cache')}/$applicationId'),
      'getApplicationDocumentsDirectory' => _userDirectory('DOCUMENTS'),
      'getDownloadsDirectory' => _userDirectory('DOWNLOAD'),
      _ => null,
    };
    return path == null ? null : standardCodec.encodeSuccessEnvelope(path);
  }

  static String _home() => getEnvironmentVariable('HOME') ?? '/';

  static String _temporary() {
    final String? temporary = getEnvironmentVariable('TMPDIR');
    return temporary == null || temporary.isEmpty ? '/tmp' : temporary;
  }

  /// xdg_directories の dataHome・cacheHome（環境変数が無いか空なら $HOME の下）
  static String _xdgHome(String variable, String fallback) {
    final String? value = getEnvironmentVariable(variable);
    return value == null || value.isEmpty ? '${_home()}/$fallback' : value;
  }

  /// path_provider_linux と同じく、モバイルの実装に合わせて在るディレクトリを返す。
  static String _created(String path) {
    makeDirectories(path);
    return path;
  }

  /// xdg-user-dir と同じ答え（user-dirs.dirs に書かれていればそれ、無ければ $HOME）。
  static String _userDirectory(String name) {
    final String home = _home();
    final Uint8List? bytes = readFileBytes('${_xdgHome('XDG_CONFIG_HOME', '.config')}/user-dirs.dirs');
    if (bytes != null) {
      final RegExp line = RegExp('^XDG_${name}_DIR="(.*)"\$', multiLine: true);
      final RegExpMatch? match = line.firstMatch(utf8.decode(bytes, allowMalformed: true));
      if (match != null) {
        return match.group(1)!.replaceAll(r'$HOME', home);
      }
    }
    return home;
  }
}
