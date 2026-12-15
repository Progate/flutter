// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// ファイルの選択（`plugins.flutter.io/file_selector` のチャンネル）を windowserver の `pick-files` で受ける。
//
// BrowserOS のアプリはプラグインの登録（registrant）を持たないので、file_selector は既定の
// MethodChannelFileSelector のまま、このチャンネルへ openFile を送ってくる（引数は acceptedTypeGroups・
// initialDirectory・confirmButtonText・multiple。答えはパスの並びで、取り消しは null）。
//
// 選ぶのは windowserver の先にいる人（ホスト）で、選ばれた中身は windowserver が `/dev/shm/picker/` に
// 置いてパスを返す（xdg-desktop-portal の FileChooser にあたる）。そこは次の選択で消えるので、受け取った
// ところで `$XDG_RUNTIME_DIR`（無ければ `$TMPDIR`、`/tmp`）の下の `file_selector/<印>/<名前>` へ写し、
// そのパスを返す（ポータルの document store が選んだファイルをアプリから見える場所に置き続けるのと同じ）。
//
// 保存先・ディレクトリを選ぶ窓（getSavePath・getDirectoryPath・getDirectoryPaths）は windowserver に口が
// 無いので答えない（フレームワークには MissingPluginException になる）。

import 'dart:convert';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

/// `picked-files` の 1 つ（windowserver が `/dev/shm/picker/` に置いたファイル）。
class PickedFile {
  const PickedFile({required this.name, required this.mime, required this.path});

  final String name;
  final String mime;
  final String path;

  /// `picked-files` の JSON（`[{name, mime, path}]`）を読む。形が違うものは捨てる。
  static List<PickedFile> parseList(String text) {
    final Object? decoded;
    try {
      decoded = json.decode(text);
    } on FormatException {
      return const <PickedFile>[];
    }
    if (decoded is! List) {
      return const <PickedFile>[];
    }
    return <PickedFile>[
      for (final Object? entry in decoded)
        if (entry is Map && entry['path'] is String)
          PickedFile(
            name: entry['name'] is String ? entry['name'] as String : '',
            mime: entry['mime'] is String ? entry['mime'] as String : '',
            path: entry['path'] as String,
          ),
    ];
  }
}

/// `plugins.flutter.io/file_selector` を受ける係。
class FileSelectorHandler {
  static const String channel = 'plugins.flutter.io/file_selector';

  /// 写した先の名前に付ける印（同じ名前のファイルを何度選んでも前のものを潰さない）
  int _sequence = 0;

  void handleMessage(ByteData? data, ui.PlatformMessageResponseCallback? callback) {
    final MethodCall call = standardCodec.decodeMethodCall(data);
    switch (call.method) {
      case 'openFile':
        final Object? arguments = call.arguments;
        final Map<Object?, Object?> map = arguments is Map ? arguments.cast<Object?, Object?>() : const <Object?, Object?>{};
        _openFile(
          accept: acceptOf(map['acceptedTypeGroups']),
          multiple: map['multiple'] == true,
        ).then((List<String>? paths) => callback?.call(standardCodec.encodeSuccessEnvelope(paths)));
        return;
    }
    EnginePlatformDispatcher.instance.replyToPlatformMessage(callback, null);
  }

  Future<List<String>?> _openFile({required String accept, required bool multiple}) async {
    final WindowClient? client = windowClient;
    if (client == null) {
      return null;
    }
    final List<PickedFile> picked = await client.pickFiles(accept: accept, multiple: multiple);
    final paths = <String>[];
    for (final file in picked) {
      final String? kept = _keep(file);
      if (kept != null) {
        paths.add(kept);
      }
    }
    // 取り消し（何も選ばなかった）は null。MethodChannelFileSelector の openFile は null を「選ばなかった」と読む
    return paths.isEmpty ? null : paths;
  }

  /// `/dev/shm/picker/` のファイルを、次の選択で消えない場所へ写す。読めなければ null。
  String? _keep(PickedFile file) {
    final Uint8List? bytes = readFileBytes(file.path);
    if (bytes == null) {
      printWarning('file_selector: cannot read ${file.path}');
      return null;
    }
    final String base = _nonEmpty(getEnvironmentVariable('XDG_RUNTIME_DIR')) ??
        _nonEmpty(getEnvironmentVariable('TMPDIR')) ??
        '/tmp';
    final String name = file.name.isEmpty ? file.path.split('/').last : file.name.replaceAll('/', '_');
    final String directory =
        '${base.endsWith('/') ? base.substring(0, base.length - 1) : base}/file_selector/'
        '${DateTime.now().microsecondsSinceEpoch}-${_sequence++}';
    makeDirectories(directory);
    final path = '$directory/$name';
    if (!writeFileBytes(path, bytes)) {
      printWarning('file_selector: cannot write $path');
      return null;
    }
    return path;
  }

  static String? _nonEmpty(String? value) => value == null || value.isEmpty ? null : value;

  /// file_selector の XTypeGroup の並び（toJSON の形）を、`<input type=file>` の accept の書き方にする
  /// （file_selector_web がする変換と同じ。拡張子は `.` を付け、MIME と webWildCards はそのまま）。
  /// どれかの組が何でもよい（全部空）なら、全部を受ける空の文字列。
  static String acceptOf(Object? groups) {
    if (groups is! List || groups.isEmpty) {
      return '';
    }
    final accepted = <String>[];
    for (final Object? group in groups) {
      if (group is! Map) {
        continue;
      }
      final List<String> extensions = _strings(group['extensions']);
      final List<String> mimeTypes = _strings(group['mimeTypes']);
      final List<String> wildCards = _strings(group['webWildCards']);
      if (extensions.isEmpty && mimeTypes.isEmpty && wildCards.isEmpty) {
        // uniformTypeIdentifiers だけの組（Apple 向け）も、ここでは絞れないので何でもよいにする
        return '';
      }
      accepted
        ..addAll(extensions.map((String extension) => extension.startsWith('.') ? extension : '.$extension'))
        ..addAll(mimeTypes)
        ..addAll(wildCards);
    }
    return accepted.join(',');
  }

  static List<String> _strings(Object? value) =>
      value is List ? <String>[for (final Object? item in value) if (item is String && item.isNotEmpty) item] : const <String>[];
}
