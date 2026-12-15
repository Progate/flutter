// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/src/engine/skwasm/skwasm_impl.dart';

// BrowserOS では、フォントをネットから取らず、アプリのアセット（FontManifest.json）と
// OS に置いたファイルから読む。読み方は engine_browseros/assets.dart の assetManager。

class SkwasmTypeface extends SkwasmObjectWrapper<RawTypeface> {
  SkwasmTypeface(SkDataHandle data)
    : super(typefaceCreate(data), (TypefaceHandle h) => typefaceDispose(h), 'Typeface');
}

class SkwasmFontCollection implements FlutterFontCollection {
  SkwasmFontCollection() {
    setDefaultFontFamilies(_defaultFontFamilies);
  }

  /// 字が無いときに順に探すファミリー。先頭は Android と同じ Roboto で、OS のフォント
  /// （→ [findSystemFallbackFonts]）が読めたらその後ろに足す。
  final List<String> _defaultFontFamilies = <String>['Roboto'];

  // Most of the time, when an object deals with native handles to skwasm objects,
  // we register it with a finalization registry so that it can clean up the handle
  // when the dart side of object gets GC'd. However, this object is basically a
  // singleton (the renderer creates one and just hangs onto it forever) so it's
  // not really worth it to do the finalization dance here.
  FontCollectionHandle handle = fontCollectionCreate();
  SkwasmNativeTextStyle defaultTextStyle = SkwasmNativeTextStyle.defaultTextStyle();
  final Map<String, List<SkwasmTypeface>> registeredTypefaces = <String, List<SkwasmTypeface>>{};

  void setDefaultFontFamilies(List<String> families) => withStackScope((StackScope scope) {
    final Pointer<SkStringHandle> familyPointers = scope
        .allocPointerArray(families.length)
        .cast<SkStringHandle>();
    for (var i = 0; i < families.length; i++) {
      familyPointers[i] = skStringFromDartString(families[i]);
    }
    textStyleClearFontFamilies(defaultTextStyle.handle);
    textStyleAddFontFamilies(defaultTextStyle.handle, familyPointers, families.length);
    for (var i = 0; i < families.length; i++) {
      skStringFree(familyPointers[i]);
    }
  });

  @override
  void clear() {
    fontCollectionDispose(handle);
    handle = fontCollectionCreate();
  }

  @override
  Future<AssetFontsResult> loadAssetFonts(FontManifest manifest) async {
    final fontFutures = <Future<void>>[];
    final fontFailures = <String, FontLoadError>{};

    /// We need a default fallback font for Skwasm, in order to avoid crashing
    /// while laying out text with an unregistered font. We chose Roboto to
    /// match Android. BrowserOS では OS に置いたフォントのファイルを Roboto として読む。
    if (!manifest.families.any((FontFamily family) => family.name == 'Roboto')) {
      final String? fallbackPath = findFallbackFontFile();
      if (fallbackPath != null) {
        manifest.families.add(
          FontFamily('Roboto', <FontAsset>[FontAsset(fallbackPath, <String, String>{})]),
        );
      }
    }

    // アプリのフォントに無い字（日本語など）は、ウェブ版のようにネットから取らず、OS に置いた
    // フォントで描く。ファミリーを既定の並びに足しておくと、Skia の段落が字ごとに順に探す。
    for (final (String family, String path) in findSystemFallbackFonts()) {
      if (manifest.families.any((FontFamily existing) => existing.name == family)) {
        continue;
      }
      manifest.families.add(FontFamily(family, <FontAsset>[FontAsset(path, <String, String>{})]));
      if (!_defaultFontFamilies.contains(family)) {
        _defaultFontFamilies.add(family);
      }
    }
    setDefaultFontFamilies(_defaultFontFamilies);

    final loadedFonts = <String>[];
    for (final FontFamily family in manifest.families) {
      for (final FontAsset fontAsset in family.fontAssets) {
        loadedFonts.add(fontAsset.asset);
        fontFutures.add(() async {
          final FontLoadError? error = await _downloadFontAsset(fontAsset, family.name);
          if (error != null) {
            fontFailures[fontAsset.asset] = error;
          }
        }());
      }
    }

    await Future.wait(fontFutures);

    loadedFonts.removeWhere((String assetName) => fontFailures.containsKey(assetName));
    return AssetFontsResult(loadedFonts, fontFailures);
  }

  Future<FontLoadError?> _downloadFontAsset(FontAsset asset, String family) async {
    final String path = assetManager.getAssetPath(asset.asset);
    // ファイルを SkData の領域へ直に読む（Dart の並びを経ると 1 バイトずつ 2 度写すことになる）
    SkDataHandle fontData = nullptr;
    final int? size;
    try {
      size = readFileInto(path, (int size) {
        fontData = skDataCreate(size);
        return skDataGetPointer(fontData).cast<Uint8>();
      });
    } catch (error) {
      if (fontData != nullptr) {
        skDataDispose(fontData);
      }
      return FontDownloadError(path, error);
    }
    if (size == null) {
      return FontNotFoundError(path);
    }

    final bool success = _registerTypeface(family, fontData);
    skDataDispose(fontData);

    if (success) {
      return null;
    } else {
      return FontInvalidDataError(assetManager.getAssetPath(asset.asset));
    }
  }

  @override
  Future<bool> loadFontFromBytes(Uint8List list, {String? fontFamily}) async {
    final SkDataHandle fontData = _skDataFromBytes(list);
    final bool success = _registerTypeface(fontFamily, fontData);
    skDataDispose(fontData);

    if (success) {
      fontCollectionClearCaches(handle);
    }
    return success;
  }

  SkDataHandle _skDataFromBytes(Uint8List bytes) {
    final SkDataHandle data = skDataCreate(bytes.length);
    copyBytesToNative(skDataGetPointer(data).cast<Uint8>(), bytes);
    return data;
  }

  bool _registerTypeface(String? familyName, SkDataHandle fontData) {
    final typeface = SkwasmTypeface(fontData);
    if (typeface.handle == nullptr) {
      return false;
    }
    final SkStringHandle familyNameHandle = familyName != null
        ? skStringFromDartString(familyName)
        : nullptr;
    fontCollectionRegisterTypeface(handle, typeface.handle, familyNameHandle);
    if (familyName != null) {
      registeredTypefaces.putIfAbsent(familyName, () => <SkwasmTypeface>[]).add(typeface);
      skStringFree(familyNameHandle);
    }
    return true;
  }
}
