// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// BrowserOS 用の Flutter の SDK（dart:ui・dart:_engine・dart:_skwasm_impl）を
// 組み立てる。
//
// dart2wasm の --standalone は dart:js_interop を持たないので、ウェブ版の
// dart:_engine は使えない。ここでは lib/ui.dart（dart:ui）はそのまま使い、
// dart:_engine と dart:_skwasm_impl を、engine_parts.txt・skwasm_parts.txt に
// 並べたファイルから組む。並べるのは lib/src/ からの相対パスで、上流の
// engine/ のうち DOM に依らないものと、engine_browseros/ に置いた BrowserOS 版。
//
// やっていることは web_sdk/sdk_rewriter.dart と同じ書き換え（各ファイルを
// part にして import を取り除き、必要な import をライブラリーの頭にまとめる）。
// 依存を持たないように dart:io だけで書いている。
//
// 使い方:
//   dart browseros/build_sdk.dart --dart-sdk <dart-sdk> --out <出力先>
//
// 出力先には lib/ と libraries.json ができる。アプリは dart2wasm で次のように組む
// （package_config.json の flutter はこの fork の packages/flutter を指すこと）。
//
//   S=<dart-sdk>
//   $S/bin/dartaotruntime $S/bin/snapshots/dart2wasm_product.snapshot \
//     --standalone --enable-experimental-ffi \
//     --libraries-spec=<出力先>/libraries.json \
//     --packages=<アプリ>/.dart_tool/package_config.json \
//     -Ddart.vm.product=true <アプリ>/lib/main.dart out.wasm
//
// 出来たモジュールの import は dart.*（dart2wasm の standalone の決まり）、
// skwasm.*（libskwasm.so）、libc.*（libc.so）と ffi.memory だけになる。

import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  String? dartSdk;
  String? out;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--dart-sdk':
        dartSdk = args[++i];
      case '--out':
        out = args[++i];
      default:
        stderr.writeln('unknown argument: ${args[i]}');
        exit(64);
    }
  }
  if (dartSdk == null || out == null) {
    stderr.writeln('usage: build_sdk.dart --dart-sdk <dart-sdk> --out <dir>');
    exit(64);
  }

  final Directory webUi = File.fromUri(Platform.script).parent.parent;
  final String lib = '${webUi.path}/lib';
  final String browseros = '${webUi.path}/browseros';
  final outDir = Directory(out);
  if (outDir.existsSync()) {
    outDir.deleteSync(recursive: true);
  }

  // dart:ui
  for (final FileSystemEntity entity in Directory(lib).listSync()) {
    if (entity is! File || !entity.path.endsWith('.dart')) {
      continue;
    }
    final String name = entity.uri.pathSegments.last;
    _write('$out/lib/ui/$name', _rewriteUi(entity.readAsStringSync()));
  }

  // dart:_engine
  _buildLibrary(
    lib: lib,
    out: '$out/lib/_engine',
    libraryName: 'dart._engine',
    apiFile: 'engine.dart',
    parts: _readList('$browseros/engine_parts.txt'),
    header: <String>[
      "import 'dart:async';",
      "import 'dart:collection';",
      "import 'dart:convert' hide Codec;",
      "import 'dart:developer' as developer;",
      "import 'dart:ffi';",
      "import 'dart:math' as math;",
      "import 'dart:typed_data';",
      "import 'dart:ui' as ui;",
      "import 'dart:_skwasm_impl';",
    ],
  );

  // dart:_skwasm_impl
  _buildLibrary(
    lib: lib,
    out: '$out/lib/_skwasm_impl',
    libraryName: 'dart._skwasm_impl',
    apiFile: 'skwasm_impl.dart',
    parts: _readList('$browseros/skwasm_parts.txt'),
    annotations: <String>["@DefaultAsset('skwasm')"],
    header: <String>[
      "import 'dart:async';",
      "import 'dart:collection';",
      "import 'dart:convert' hide Codec;",
      "import 'dart:developer' as developer;",
      "import 'dart:ffi';",
      "import 'dart:math' as math;",
      "import 'dart:typed_data';",
      "import 'dart:ui' as ui;",
      "import 'dart:_engine';",
    ],
  );

  // dart:io: wasm の io_patch.dart はどの操作も投げる。BrowserOS は Linux と同じ口を持つので、browseros/io/ の
  // patch（ファイル・ディレクトリ・標準入出力・Platform などを libc で動かすもの）に差し替える。
  final String sdkLib = Directory('$dartSdk/lib').absolute.path;
  _writeIoPatch(
    from: '$browseros/io',
    out: '$out/lib/io',
    upstreamPatch: File('$sdkLib/_internal/wasm/common/io_patch.dart').readAsStringSync(),
    // バイナリの SDK には version があり、ソースの sdk/ には無い（そのときは組んでいる Dart の版。同じ版で組む）
    dartVersion: File('$dartSdk/version').existsSync()
        ? File('$dartSdk/version').readAsStringSync().trim()
        : Platform.version.split(' ').first,
  );

  // libraries.json: dart-sdk の wasm_standalone を土台に、dart:ui などを足す。
  //
  // 条件付き import（`if (dart.library.<名前>)`）の答えは Linux の Dart VM に寄せる。dart:io は動くので true にする
  // （cross_file などが io 版を選ぶ）。dart:isolate は dart2wasm では新しい isolate を起こせないので、dart2js と同じく
  // false にする（package:flutter の _window.dart は、これで VM だけが複数の窓のネイティブの実装を選ぶ）。
  final String sdkLibraries = File('$dartSdk/lib/libraries.json').absolute.path;
  final Map<String, Object?> wasmCommon =
      ((json.decode(File(sdkLibraries).readAsStringSync()) as Map<String, Object?>)['wasm_common']!
              as Map<String, Object?>)['libraries']!
          as Map<String, Object?>;
  final Object? isolatePatches = (wasmCommon['isolate']! as Map<String, Object?>)['patches'];
  final spec = <String, Object?>{
    'comment:0': 'NOTE: THIS FILE IS GENERATED by browseros/build_sdk.dart.',
    'wasm_standalone': <String, Object?>{
      'include': <Object?>[
        <String, Object?>{'path': sdkLibraries, 'target': 'wasm_standalone'},
      ],
      'libraries': <String, Object?>{
        'ui': <String, Object?>{'uri': 'lib/ui/ui.dart'},
        '_engine': <String, Object?>{'uri': 'lib/_engine/engine.dart'},
        '_skwasm_impl': <String, Object?>{'uri': 'lib/_skwasm_impl/skwasm_impl.dart'},
        'io': <String, Object?>{
          'uri': '$sdkLib/io/io.dart',
          'patches': 'lib/io/io_patch.dart',
          'support_conditional_import': true,
        },
        'isolate': <String, Object?>{
          'uri': '$sdkLib/isolate/isolate.dart',
          'patches': <Object?>[
            for (final Object? patch in isolatePatches is List ? isolatePatches : <Object?>[isolatePatches])
              '$sdkLib/$patch',
          ],
          'support_conditional_import': false,
        },
      },
    },
  };
  _write('$out/libraries.json', '${const JsonEncoder.withIndent('  ').convert(spec)}\n');
}

List<String> _readList(String path) => File(path)
    .readAsLinesSync()
    .map((String line) => line.trim())
    .where((String line) => line.isNotEmpty && !line.startsWith('#'))
    .toList();

void _write(String path, String contents) {
  File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);
}

String _stripMeta(String source) => source
    .replaceAll(RegExp(r"import\s*'package:meta/meta.dart';"), '')
    .replaceAll('@required', '')
    .replaceAll('@protected', '')
    .replaceAll('@mustCallSuper', '')
    .replaceAll('@immutable', '')
    .replaceAll('@visibleForTesting', '');

String _rewriteUi(String source) => _stripMeta(source)
    .replaceAll(RegExp(r'library\s+ui;'), 'library dart.ui;')
    .replaceAll(RegExp(r'part\s+of\s+ui;'), 'part of dart.ui;')
    .replaceAll(
      RegExp(r"import\s*'src/engine.dart'\s*as\s+engine;"),
      "import 'dart:_engine' as engine;",
    )
    // BrowserOS のアプリはプロセスの root isolate で走る（ウェブと違い、フレームワークは kIsWeb が
    // false の道を通り、RootIsolateToken.instance で root isolate かどうかを見る）。
    .replaceAll(
      "throw UnsupportedError('Root isolate not identifiable on web.');",
      'return _rootIsolateToken;',
    )
    .replaceAll(
      'class RootIsolateToken {',
      'final RootIsolateToken _rootIsolateToken = RootIsolateToken();\n\nclass RootIsolateToken {',
    );

/// browseros/io/ の dart:io の patch を [out] に写す。
///
/// SDK の wasm の io_patch.dart が @patch する class をすべて受け持っているかを確かめる（SDK を上げて class が
/// 増えたら、組むときに気付けるように）。
void _writeIoPatch({
  required String from,
  required String out,
  required String upstreamPatch,
  required String dartVersion,
}) {
  final patched = <String>{};
  for (final FileSystemEntity entity in Directory(from).listSync()) {
    if (entity is! File || !entity.path.endsWith('.dart')) {
      continue;
    }
    final String source = entity.readAsStringSync();
    for (final RegExpMatch match in RegExp(r'@patch\s+class\s+(\w+)').allMatches(source)) {
      patched.add(match.group(1)!);
    }
    _write('$out/${entity.uri.pathSegments.last}', source.replaceAll('@DART_VERSION@', '$dartVersion on "linux_wasm32"'));
  }
  for (final RegExpMatch match in RegExp(r'@patch\s+class\s+(\w+)').allMatches(upstreamPatch)) {
    if (!patched.contains(match.group(1))) {
      stderr.writeln('browseros/io: the SDK patches ${match.group(1)}, but browseros/io does not');
      exit(1);
    }
  }
}

String _rewritePart(String source, String libraryName) {
  source = _stripMeta(source);
  source = source
      // ライブラリーの印と library 宣言。
      .replaceAll(RegExp(r'\n@JS(.*)\nlibrary .+;'), '')
      .replaceAll(RegExp(r'\n@DefaultAsset(.*)'), '')
      .replaceAll(RegExp(r'\nlibrary .+;'), '')
      // 条件付きの import（2 行目以降に if が続く形）。
      .replaceAll(RegExp(r"\nimport '.+'\n(\s*\/\/.*\n)?\s*if \(dart\.library\..*\) '.*';"), '')
      .replaceAll(RegExp(r'\nimport\s*.*'), '')
      .replaceAll(RegExp(r'\nexport\s*.*'), '');
  return 'part of $libraryName;\n$source';
}

void _buildLibrary({
  required String lib,
  required String out,
  required String libraryName,
  required String apiFile,
  required List<String> parts,
  required List<String> header,
  List<String> annotations = const <String>[],
}) {
  final api = StringBuffer()
    ..writeln('// NOTE: THIS FILE IS GENERATED by browseros/build_sdk.dart.')
    ..writeln('// ignore_for_file: directives_ordering')
    ..writeln();
  for (final annotation in annotations) {
    api.writeln(annotation);
  }
  api
    ..writeln('library $libraryName;')
    ..writeln();
  header.forEach(api.writeln);
  api.writeln();
  for (final part in parts) {
    final file = File('$lib/src/$part');
    if (!file.existsSync()) {
      stderr.writeln('missing part: ${file.path}');
      exit(1);
    }
    _write('$out/$part', _rewritePart(file.readAsStringSync(), libraryName));
    api.writeln("part '$part';");
  }
  _write('$out/$apiFile', api.toString());
}
