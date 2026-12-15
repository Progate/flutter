// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// アプリのアセットを、BrowserOS のファイルから読む。
//
// アセットの置き場は環境変数 FLUTTER_ASSETS（無ければ今のディレクトリの
// flutter_assets/）。中身は `flutter build` が作る assets/ と同じ
// （AssetManifest.bin・FontManifest.json・fonts/・packages/ など）。

import 'dart:convert';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';

class AssetManager {
  AssetManager({String? assetBase}) : assetBase = _withSlash(assetBase ?? _defaultAssetBase());

  /// アセットの置き場（`/` で終わる）。
  final String assetBase;

  static String _defaultAssetBase() => getEnvironmentVariable('FLUTTER_ASSETS') ?? 'flutter_assets';

  static String _withSlash(String path) => path.endsWith('/') ? path : '$path/';

  /// [asset] のファイルのパス。`/` で始まるものはそのままのパスとして扱う。
  String getAssetPath(String asset) {
    if (asset.startsWith('/')) {
      return asset;
    }
    return '$assetBase${Uri.decodeFull(asset)}';
  }

  /// [asset] を読む。無ければ null。
  Uint8List? readBytes(String asset) => readFileBytes(getAssetPath(asset));

  /// [asset] を読む。無ければ [AssetManagerException] を投げる。
  Future<ByteData> load(String asset) async {
    final Uint8List? bytes = readBytes(asset);
    if (bytes == null) {
      throw AssetManagerException(getAssetPath(asset));
    }
    return ByteData.sublistView(bytes);
  }
}

class AssetManagerException implements Exception {
  AssetManagerException(this.path);

  final String path;

  @override
  String toString() => 'Failed to load asset at "$path"';
}

AssetManager assetManager = AssetManager();

/// 既定のフォント（Roboto）が FontManifest.json に無いときに使うフォントの
/// ファイル。環境変数 FLUTTER_FALLBACK_FONT か、OS のよくある置き場から探す。
String? findFallbackFontFile() {
  final String? fromEnvironment = getEnvironmentVariable('FLUTTER_FALLBACK_FONT');
  final candidates = <String>[
    ?fromEnvironment,
    '/usr/share/fonts/roboto/Roboto-Regular.ttf',
    '/usr/share/fonts/truetype/roboto/Roboto-Regular.ttf',
    '/usr/share/fonts/TTF/Roboto-Regular.ttf',
  ];
  for (final candidate in candidates) {
    if (fileExists(candidate)) {
      return candidate;
    }
  }
  return null;
}

/// アプリのフォントに無い字（日本語など）を描くために、OS に置いたフォントのうち在るものを
/// `(ファミリーの名前, ファイル)` で返す。置き場は Debian の fonts-noto-cjk と同じ。
List<(String, String)> findSystemFallbackFonts() {
  const candidates = <(String, String)>[
    ('Noto Sans JP', '/usr/share/fonts/opentype/noto/NotoSansJP-Regular.otf'),
  ];
  return <(String, String)>[
    for (final (String, String) candidate in candidates)
      if (fileExists(candidate.$2)) candidate,
  ];
}

/// FontManifest.json を読む。無ければ空。
FontManifest readFontManifest() {
  final Uint8List? bytes = assetManager.readBytes('FontManifest.json');
  if (bytes == null) {
    printWarning('Font manifest does not exist at `${assetManager.getAssetPath('FontManifest.json')}` - ignoring.');
    return FontManifest(<FontFamily>[]);
  }
  final fontManifestJson = json.decode(utf8.decode(bytes)) as List<dynamic>;
  final families = <FontFamily>[];
  for (final Object? familyJson in fontManifestJson) {
    final family = familyJson! as Map<String, Object?>;
    final familyName = family['family']! as String;
    final fontAssets = <FontAsset>[];
    for (final Object? fontJson in family['fonts']! as List<Object?>) {
      final font = fontJson! as Map<String, Object?>;
      final descriptors = <String, String>{};
      String? asset;
      for (final MapEntry<String, Object?> entry in font.entries) {
        if (entry.key == 'asset') {
          asset = entry.value! as String;
        } else {
          descriptors[entry.key] = '${entry.value}';
        }
      }
      if (asset != null) {
        fontAssets.add(FontAsset(asset, descriptors));
      }
    }
    families.add(FontFamily(familyName, fontAssets));
  }
  return FontManifest(families);
}
