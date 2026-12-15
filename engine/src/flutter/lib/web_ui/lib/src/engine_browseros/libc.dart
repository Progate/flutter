// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// BrowserOS の libc（musl の libc.so）の関数。
//
// dart2wasm は `@Native(assetId: 'libc')` を wasm の import `libc.<symbol>` にする。
// 線形メモリーは import の ffi.memory で、libc.so・libskwasm.so と共有する。
// 可変長引数の関数（open など）は wasm での型が合わせにくいので使わず、
// stdio（fopen・fread）で読む。

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

final class LibcFile extends Opaque {}

@Native<Pointer<Void> Function(Size)>(symbol: 'malloc', assetId: 'libc', isLeaf: true)
external Pointer<Void> libcMalloc(int size);

@Native<Void Function(Pointer<Void>)>(symbol: 'free', assetId: 'libc', isLeaf: true)
external void libcFree(Pointer<Void> pointer);

@Native<Pointer<Uint8> Function(Pointer<Uint8>)>(symbol: 'getenv', assetId: 'libc', isLeaf: true)
external Pointer<Uint8> libcGetenv(Pointer<Uint8> name);

@Native<Pointer<LibcFile> Function(Pointer<Uint8>, Pointer<Uint8>)>(
  symbol: 'fopen',
  assetId: 'libc',
  isLeaf: true,
)
external Pointer<LibcFile> libcFopen(Pointer<Uint8> path, Pointer<Uint8> mode);

@Native<Size Function(Pointer<Void>, Size, Size, Pointer<LibcFile>)>(
  symbol: 'fread',
  assetId: 'libc',
  isLeaf: true,
)
external int libcFread(Pointer<Void> buffer, int size, int count, Pointer<LibcFile> file);

@Native<Int32 Function(Pointer<LibcFile>)>(symbol: 'fclose', assetId: 'libc', isLeaf: true)
external int libcFclose(Pointer<LibcFile> file);

@Native<Int32 Function(Pointer<LibcFile>, Long, Int32)>(symbol: 'fseek', assetId: 'libc', isLeaf: true)
external int libcFseek(Pointer<LibcFile> file, int offset, int whence);

@Native<Long Function(Pointer<LibcFile>)>(symbol: 'ftell', assetId: 'libc', isLeaf: true)
external int libcFtell(Pointer<LibcFile> file);

@Native<Size Function(Pointer<Void>, Size, Size, Pointer<LibcFile>)>(
  symbol: 'fwrite',
  assetId: 'libc',
  isLeaf: true,
)
external int libcFwrite(Pointer<Void> buffer, int size, int count, Pointer<LibcFile> file);

@Native<Int32 Function(Pointer<Uint8>, Pointer<Uint8>)>(symbol: 'rename', assetId: 'libc', isLeaf: true)
external int libcRename(Pointer<Uint8> from, Pointer<Uint8> to);

@Native<Int32 Function(Pointer<Uint8>, Uint32)>(symbol: 'mkdir', assetId: 'libc', isLeaf: true)
external int libcMkdir(Pointer<Uint8> path, int mode);

const int _seekSet = 0;
const int _seekEnd = 2;

/// [bytes] を [destination] から始まる線形メモリーに写す。
///
/// dart2wasm の Dart の型付きの並び（[Uint8List] など）は GC の配列で、線形メモリーを指す
/// 並び（`Pointer.asTypedList`）は作れないので、1 つずつ写す（load・store の命令になる）。
void copyToNative(Pointer<Uint8> destination, List<int> bytes, [int start = 0, int? end]) {
  final int stop = end ?? bytes.length;
  for (var index = start; index < stop; index++) {
    destination[index - start] = bytes[index];
  }
}

/// [source] から [length] バイトを写した [Uint8List]。
Uint8List copyFromNative(Pointer<Uint8> source, int length) {
  final result = Uint8List(length);
  for (var index = 0; index < length; index++) {
    result[index] = source[index];
  }
  return result;
}

/// [string] を NUL で終わる UTF-8 にして libc の malloc の領域に置く。
/// 使い終わったら [libcFree] で手放す。
Pointer<Uint8> toNativeUtf8(String string) {
  final Uint8List encoded = utf8.encode(string);
  final Pointer<Uint8> pointer = libcMalloc(encoded.length + 1).cast<Uint8>();
  copyToNative(pointer, encoded);
  pointer[encoded.length] = 0;
  return pointer;
}

/// NUL で終わる UTF-8 の文字列を読む。
String fromNativeUtf8(Pointer<Uint8> pointer) {
  var length = 0;
  while (pointer[length] != 0) {
    length++;
  }
  return utf8.decode(copyFromNative(pointer, length));
}

/// 環境変数 [name] の値。無ければ null。
String? getEnvironmentVariable(String name) {
  final Pointer<Uint8> nativeName = toNativeUtf8(name);
  try {
    final Pointer<Uint8> value = libcGetenv(nativeName);
    return value == nullptr ? null : fromNativeUtf8(value);
  } finally {
    libcFree(nativeName.cast<Void>());
  }
}

/// [path] のファイルを丸ごと読む。開けなければ null。
Uint8List? readFileBytes(String path) {
  final Pointer<Uint8> nativePath = toNativeUtf8(path);
  final Pointer<Uint8> mode = toNativeUtf8('rb');
  final Pointer<LibcFile> file = libcFopen(nativePath, mode);
  libcFree(nativePath.cast<Void>());
  libcFree(mode.cast<Void>());
  if (file == nullptr) {
    return null;
  }
  const chunkSize = 64 * 1024;
  final Pointer<Uint8> chunk = libcMalloc(chunkSize).cast<Uint8>();
  final builder = BytesBuilder(copy: false);
  try {
    while (true) {
      final int read = libcFread(chunk.cast<Void>(), 1, chunkSize, file);
      if (read <= 0) {
        break;
      }
      builder.add(copyFromNative(chunk, read));
      if (read < chunkSize) {
        break;
      }
    }
  } finally {
    libcFree(chunk.cast<Void>());
    libcFclose(file);
  }
  return builder.takeBytes();
}

/// [path] のファイルを丸ごと、[allocate] が返す線形メモリーの領域へ読む。読んだ大きさを返し、
/// 開けなければ null。
///
/// フォントや画像のように、読んだものをそのままエンジン（libskwasm.so）へ渡すときに使う。
/// Dart の並びを経ないので、1 バイトずつの写し（[copyFromNative]・[copyToNative]）が要らない。
int? readFileInto(String path, Pointer<Uint8> Function(int size) allocate) {
  final Pointer<Uint8> nativePath = toNativeUtf8(path);
  final Pointer<Uint8> mode = toNativeUtf8('rb');
  final Pointer<LibcFile> file = libcFopen(nativePath, mode);
  libcFree(nativePath.cast<Void>());
  libcFree(mode.cast<Void>());
  if (file == nullptr) {
    return null;
  }
  try {
    if (libcFseek(file, 0, _seekEnd) != 0) {
      return null;
    }
    final int size = libcFtell(file);
    if (size < 0 || libcFseek(file, 0, _seekSet) != 0) {
      return null;
    }
    final Pointer<Uint8> destination = allocate(size);
    var offset = 0;
    while (offset < size) {
      final int read = libcFread((destination + offset).cast<Void>(), 1, size - offset, file);
      if (read <= 0) {
        break;
      }
      offset += read;
    }
    return offset;
  } finally {
    libcFclose(file);
  }
}


/// [path] のファイルが読めるか。
bool fileExists(String path) {
  final Pointer<Uint8> nativePath = toNativeUtf8(path);
  final Pointer<Uint8> mode = toNativeUtf8('rb');
  final Pointer<LibcFile> file = libcFopen(nativePath, mode);
  libcFree(nativePath.cast<Void>());
  libcFree(mode.cast<Void>());
  if (file == nullptr) {
    return false;
  }
  libcFclose(file);
  return true;
}

/// [path] のディレクトリを、親から順に作る（`mkdir -p`）。在るものはそのまま。
void makeDirectories(String path) {
  final List<String> parts = path.split('/');
  var current = '';
  for (final part in parts) {
    if (part.isEmpty) {
      continue;
    }
    current = '$current/$part';
    final Pointer<Uint8> nativePath = toNativeUtf8(current);
    libcMkdir(nativePath, 0x1ed); // 0755
    libcFree(nativePath.cast<Void>());
  }
}

/// [bytes] を [path] のファイルに書く。隣の一時ファイルに書いてから rename で置き換えるので、
/// 書いている途中で落ちても前の中身が残る。書けなければ false。
bool writeFileBytes(String path, List<int> bytes) {
  final temporary = '$path.tmp';
  final Pointer<Uint8> nativeTemporary = toNativeUtf8(temporary);
  final Pointer<Uint8> mode = toNativeUtf8('wb');
  final Pointer<LibcFile> file = libcFopen(nativeTemporary, mode);
  libcFree(mode.cast<Void>());
  if (file == nullptr) {
    libcFree(nativeTemporary.cast<Void>());
    return false;
  }
  var written = 0;
  if (bytes.isNotEmpty) {
    final Pointer<Uint8> buffer = libcMalloc(bytes.length).cast<Uint8>();
    copyToNative(buffer, bytes);
    written = libcFwrite(buffer.cast<Void>(), 1, bytes.length, file);
    libcFree(buffer.cast<Void>());
  }
  final bool closed = libcFclose(file) == 0;
  final Pointer<Uint8> nativePath = toNativeUtf8(path);
  final bool renamed = written == bytes.length && closed && libcRename(nativeTemporary, nativePath) == 0;
  libcFree(nativeTemporary.cast<Void>());
  libcFree(nativePath.cast<Void>());
  return renamed;
}
