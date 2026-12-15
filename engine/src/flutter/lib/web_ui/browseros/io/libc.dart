// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// BrowserOS の libc（musl の libc.so）の関数と、線形メモリーとの受け渡し。
//
// dart2wasm は `@Native(assetId: 'libc')` を wasm の import `libc.<symbol>` にし、Dart のローダーが libc.so の
// 同じ名前の関数を渡す。渡すのは libc.so の wasm の関数そのものなので、宣言の型は libc.so の型と同じにする
// （可変長引数の関数は、最後の引数が「残りの引数を並べた領域へのポインター」になる。open・fcntl・ioctl）。
//
// 構造体の形は wasm32 の musl（arch/generic）のもの。

part of "io_patch.dart";

// ---- メモリー ----

@ffi.Native<ffi.Pointer<ffi.Void> Function(ffi.Size)>(symbol: 'malloc', assetId: 'libc', isLeaf: true)
external ffi.Pointer<ffi.Void> _bosMalloc(int size);

@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(symbol: 'free', assetId: 'libc', isLeaf: true)
external void _bosFree(ffi.Pointer<ffi.Void> pointer);

@ffi.Native<ffi.Pointer<ffi.Int32> Function()>(symbol: '__errno_location', assetId: 'libc', isLeaf: true)
external ffi.Pointer<ffi.Int32> _bosErrnoLocation();

@ffi.Native<ffi.Pointer<ffi.Uint8> Function(ffi.Int32)>(symbol: 'strerror', assetId: 'libc', isLeaf: true)
external ffi.Pointer<ffi.Uint8> _bosStrerror(int error);

// ---- ファイル ----

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Int32, ffi.Pointer<ffi.Uint32>)>(
  symbol: 'open',
  assetId: 'libc',
  isLeaf: true,
)
external int _bosOpen(ffi.Pointer<ffi.Uint8> path, int flags, ffi.Pointer<ffi.Uint32> varargs);

@ffi.Native<ffi.Int32 Function(ffi.Int32)>(symbol: 'close', assetId: 'libc', isLeaf: true)
external int _bosClose(int fd);

@ffi.Native<ffi.Int32 Function(ffi.Int32, ffi.Pointer<ffi.Uint8>, ffi.Size)>(symbol: 'read', assetId: 'libc', isLeaf: true)
external int _bosRead(int fd, ffi.Pointer<ffi.Uint8> buffer, int count);

@ffi.Native<ffi.Int32 Function(ffi.Int32, ffi.Pointer<ffi.Uint8>, ffi.Size)>(symbol: 'write', assetId: 'libc', isLeaf: true)
external int _bosWrite(int fd, ffi.Pointer<ffi.Uint8> buffer, int count);

@ffi.Native<ffi.Int64 Function(ffi.Int32, ffi.Int64, ffi.Int32)>(symbol: 'lseek', assetId: 'libc', isLeaf: true)
external int _bosLseek(int fd, int offset, int whence);

@ffi.Native<ffi.Int32 Function(ffi.Int32, ffi.Int64)>(symbol: 'ftruncate', assetId: 'libc', isLeaf: true)
external int _bosFtruncate(int fd, int length);

@ffi.Native<ffi.Int32 Function(ffi.Int32)>(symbol: 'fsync', assetId: 'libc', isLeaf: true)
external int _bosFsync(int fd);

@ffi.Native<ffi.Int32 Function(ffi.Int32, ffi.Int32, ffi.Pointer<ffi.Uint32>)>(symbol: 'fcntl', assetId: 'libc', isLeaf: true)
external int _bosFcntl(int fd, int command, ffi.Pointer<ffi.Uint32> varargs);

@ffi.Native<ffi.Int32 Function(ffi.Int32, ffi.Int32, ffi.Pointer<ffi.Uint32>)>(symbol: 'ioctl', assetId: 'libc', isLeaf: true)
external int _bosIoctl(int fd, int request, ffi.Pointer<ffi.Uint32> varargs);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>)>(symbol: 'stat', assetId: 'libc', isLeaf: true)
external int _bosStat(ffi.Pointer<ffi.Uint8> path, ffi.Pointer<ffi.Uint8> buffer);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>)>(symbol: 'lstat', assetId: 'libc', isLeaf: true)
external int _bosLstat(ffi.Pointer<ffi.Uint8> path, ffi.Pointer<ffi.Uint8> buffer);

@ffi.Native<ffi.Int32 Function(ffi.Int32, ffi.Pointer<ffi.Uint8>)>(symbol: 'fstat', assetId: 'libc', isLeaf: true)
external int _bosFstat(int fd, ffi.Pointer<ffi.Uint8> buffer);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>)>(symbol: 'unlink', assetId: 'libc', isLeaf: true)
external int _bosUnlink(ffi.Pointer<ffi.Uint8> path);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>)>(symbol: 'rmdir', assetId: 'libc', isLeaf: true)
external int _bosRmdir(ffi.Pointer<ffi.Uint8> path);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>)>(symbol: 'rename', assetId: 'libc', isLeaf: true)
external int _bosRename(ffi.Pointer<ffi.Uint8> from, ffi.Pointer<ffi.Uint8> to);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Uint32)>(symbol: 'mkdir', assetId: 'libc', isLeaf: true)
external int _bosMkdir(ffi.Pointer<ffi.Uint8> path, int mode);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>)>(symbol: 'symlink', assetId: 'libc', isLeaf: true)
external int _bosSymlink(ffi.Pointer<ffi.Uint8> target, ffi.Pointer<ffi.Uint8> path);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>, ffi.Size)>(
  symbol: 'readlink',
  assetId: 'libc',
  isLeaf: true,
)
external int _bosReadlink(ffi.Pointer<ffi.Uint8> path, ffi.Pointer<ffi.Uint8> buffer, int size);

@ffi.Native<ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>)>(
  symbol: 'realpath',
  assetId: 'libc',
  isLeaf: true,
)
external ffi.Pointer<ffi.Uint8> _bosRealpath(ffi.Pointer<ffi.Uint8> path, ffi.Pointer<ffi.Uint8> resolved);

@ffi.Native<ffi.Int32 Function(ffi.Int32, ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>, ffi.Int32)>(
  symbol: 'utimensat',
  assetId: 'libc',
  isLeaf: true,
)
external int _bosUtimensat(int dirfd, ffi.Pointer<ffi.Uint8> path, ffi.Pointer<ffi.Uint8> times, int flags);

@ffi.Native<ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Uint8>, ffi.Size)>(symbol: 'getcwd', assetId: 'libc', isLeaf: true)
external ffi.Pointer<ffi.Uint8> _bosGetcwd(ffi.Pointer<ffi.Uint8> buffer, int size);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>)>(symbol: 'chdir', assetId: 'libc', isLeaf: true)
external int _bosChdir(ffi.Pointer<ffi.Uint8> path);

@ffi.Native<ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Uint8>)>(symbol: 'opendir', assetId: 'libc', isLeaf: true)
external ffi.Pointer<ffi.Void> _bosOpendir(ffi.Pointer<ffi.Uint8> path);

@ffi.Native<ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Void>)>(symbol: 'readdir', assetId: 'libc', isLeaf: true)
external ffi.Pointer<ffi.Uint8> _bosReaddir(ffi.Pointer<ffi.Void> directory);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Void>)>(symbol: 'closedir', assetId: 'libc', isLeaf: true)
external int _bosClosedir(ffi.Pointer<ffi.Void> directory);

// ---- 端末 ----

@ffi.Native<ffi.Int32 Function(ffi.Int32)>(symbol: 'isatty', assetId: 'libc', isLeaf: true)
external int _bosIsatty(int fd);

@ffi.Native<ffi.Int32 Function(ffi.Int32, ffi.Pointer<ffi.Uint8>)>(symbol: 'tcgetattr', assetId: 'libc', isLeaf: true)
external int _bosTcgetattr(int fd, ffi.Pointer<ffi.Uint8> termios);

@ffi.Native<ffi.Int32 Function(ffi.Int32, ffi.Int32, ffi.Pointer<ffi.Uint8>)>(symbol: 'tcsetattr', assetId: 'libc', isLeaf: true)
external int _bosTcsetattr(int fd, int action, ffi.Pointer<ffi.Uint8> termios);

// ---- プロセス ----

@ffi.Native<ffi.Pointer<ffi.Uint8> Function(ffi.Pointer<ffi.Uint8>)>(symbol: 'getenv', assetId: 'libc', isLeaf: true)
external ffi.Pointer<ffi.Uint8> _bosGetenv(ffi.Pointer<ffi.Uint8> name);

@ffi.Native<ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Uint8>)>(
  symbol: 'dlsym',
  assetId: 'libc',
  isLeaf: true,
)
external ffi.Pointer<ffi.Void> _bosDlsym(ffi.Pointer<ffi.Void> handle, ffi.Pointer<ffi.Uint8> name);

@ffi.Native<ffi.Int32 Function(ffi.Int32)>(symbol: 'sysconf', assetId: 'libc', isLeaf: true)
external int _bosSysconf(int name);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>)>(symbol: 'uname', assetId: 'libc', isLeaf: true)
external int _bosUname(ffi.Pointer<ffi.Uint8> buffer);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Size)>(symbol: 'gethostname', assetId: 'libc', isLeaf: true)
external int _bosGethostname(ffi.Pointer<ffi.Uint8> buffer, int size);

@ffi.Native<ffi.Int32 Function()>(symbol: 'getpid', assetId: 'libc', isLeaf: true)
external int _bosGetpid();

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>)>(symbol: 'nanosleep', assetId: 'libc', isLeaf: true)
external int _bosNanosleep(ffi.Pointer<ffi.Uint8> request, ffi.Pointer<ffi.Uint8> remaining);

@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Size, ffi.Uint32)>(symbol: 'getrandom', assetId: 'libc', isLeaf: true)
external int _bosGetrandom(ffi.Pointer<ffi.Uint8> buffer, int size, int flags);

@ffi.Native<ffi.Void Function(ffi.Int32)>(symbol: 'exit', assetId: 'libc')
external void _bosExit(int status);

// ---- 定数（Linux・musl の値） ----

const int _bosEINTR = 4;
const int _bosENOENT = 2;
const int _bosEBADF = 9;
const int _bosENOMEM = 12;
const int _bosEACCES = 13;
const int _bosEFAULT = 14;
const int _bosEEXIST = 17;
const int _bosENOTDIR = 20;
const int _bosEISDIR = 21;
const int _bosEINVAL = 22;
const int _bosERANGE = 34;
const int _bosEOVERFLOW = 75;

const int _bosORdonly = 0;
const int _bosOWronly = 1;
const int _bosORdwr = 2;
const int _bosOCreat = 0x40; // 0100
const int _bosOExcl = 0x80; // 0200
const int _bosOTrunc = 0x200; // 01000
const int _bosOCloexec = 0x80000; // 02000000

const int _bosSeekSet = 0;
const int _bosSeekCur = 1;
const int _bosSeekEnd = 2;

const int _bosSIfmt = 0xf000;
const int _bosSIfdir = 0x4000;
const int _bosSIfreg = 0x8000;
const int _bosSIflnk = 0xa000;
const int _bosSIfsock = 0xc000;
const int _bosSIfifo = 0x1000;
const int _bosSIfchr = 0x2000;

const int _bosDtUnknown = 0;
const int _bosDtDir = 4;
const int _bosDtLnk = 10;

const int _bosAtFdcwd = -100;

// struct stat（arch/generic/bits/stat.h。wasm32 では 128 バイト）
const int _bosStatSize = 128;
const int _bosStatDev = 0;
const int _bosStatIno = 8;
const int _bosStatMode = 16;
const int _bosStatSizeField = 48;
const int _bosStatAtime = 72;
const int _bosStatMtime = 88;
const int _bosStatCtime = 104;

// struct dirent
const int _bosDirentType = 18;
const int _bosDirentName = 19;

// struct termios の c_lflag と、その印
const int _bosTermiosSize = 64;
const int _bosTermiosLflag = 12;
const int _bosEcho = 0x8;
const int _bosEchonl = 0x40;
const int _bosIcanon = 0x2;

const int _bosTiocgwinsz = 0x5413;
const int _bosScNprocessorsOnln = 84;

// F_SETLK・F_SETLKW（long が 32 ビットの的の番号）と struct flock
const int _bosFSetlk = 13;
const int _bosFSetlkw = 14;
const int _bosFRdlck = 0;
const int _bosFWrlck = 1;
const int _bosFUnlck = 2;

// ---- 受け渡し ----

/// errno の今の値。失敗した呼び出しの直後に読む。
int _bosErrno() => _bosErrnoLocation().value;

/// errno から作る [OSError]（VM の `OSError()` と同じく strerror の文と番号）。
OSError _bosOSError([int? error]) {
  final int code = error ?? _bosErrno();
  return OSError(_bosCString(_bosStrerror(code)), code);
}

/// 線形メモリーの領域（[_bosMalloc] で取ったもの）を手放す。
void _bosRelease(ffi.Pointer pointer) => _bosFree(pointer.cast<ffi.Void>());

/// [size] バイトの領域。0 でも有効なポインターを返す。
ffi.Pointer<ffi.Uint8> _bosAllocate(int size) {
  final ffi.Pointer<ffi.Void> pointer = _bosMalloc(size == 0 ? 1 : size);
  if (pointer == ffi.nullptr) {
    throw OutOfMemoryError();
  }
  return pointer.cast<ffi.Uint8>();
}

/// 使い回す小さな領域（構造体・可変長引数の受け渡し用）。1 つの isolate からしか呼ばないので共有してよい。
final ffi.Pointer<ffi.Uint8> _bosScratch = _bosAllocate(256);

/// [bytes] の [start]〜[end] を [destination] に写す。
///
/// dart2wasm の Dart の型付きの並びは GC の配列で、線形メモリーを指す並びは作れないので、1 つずつ写す。
void _bosCopyIn(ffi.Pointer<ffi.Uint8> destination, List<int> bytes, int start, int end) {
  for (int index = start; index < end; index++) {
    destination[index - start] = bytes[index];
  }
}

/// [source] から [length] バイトを [target] の [offset] から写す。
void _bosCopyOut(ffi.Pointer<ffi.Uint8> source, int length, List<int> target, int offset) {
  for (int index = 0; index < length; index++) {
    target[offset + index] = source[index];
  }
}

/// [source] から [length] バイトを写した [Uint8List]。
Uint8List _bosBytes(ffi.Pointer<ffi.Uint8> source, int length) {
  final Uint8List result = Uint8List(length);
  _bosCopyOut(source, length, result, 0);
  return result;
}

/// NUL で終わる文字列の長さ。
int _bosStrlen(ffi.Pointer<ffi.Uint8> pointer) {
  int length = 0;
  while (pointer[length] != 0) {
    length++;
  }
  return length;
}

/// NUL で終わる UTF-8 の文字列を読む（VM と同じく、壊れた並びは U+FFFD にする）。
String _bosCString(ffi.Pointer<ffi.Uint8> pointer) {
  if (pointer == ffi.nullptr) {
    return '';
  }
  return utf8.decode(_bosBytes(pointer, _bosStrlen(pointer)), allowMalformed: true);
}

/// パス（dart:io の生のパスは NUL で終わる UTF-8）を NUL で終わる C の文字列にして線形メモリーに置く。
/// 途中に NUL があれば C の側から見えるのはそこまで（VM はこれを不正なパスとして断る → [_bosHasNul]）。
ffi.Pointer<ffi.Uint8> _bosPath(Uint8List rawPath) {
  int length = rawPath.length;
  if (length > 0 && rawPath[length - 1] == 0) {
    length--;
  }
  final ffi.Pointer<ffi.Uint8> pointer = _bosAllocate(length + 1);
  _bosCopyIn(pointer, rawPath, 0, length);
  pointer[length] = 0;
  return pointer;
}

/// [string] を NUL で終わる UTF-8 にして線形メモリーに置く。
ffi.Pointer<ffi.Uint8> _bosString(String string) => _bosPath(utf8.encode(string));

/// 生のパスの途中（最後の NUL より前）に NUL があるか。
bool _bosHasNul(Uint8List rawPath) {
  for (int index = 0; index < rawPath.length - 1; index++) {
    if (rawPath[index] == 0) {
      return true;
    }
  }
  return false;
}

/// 生のパスを文字列にする（エラーの文のため）。
String _bosPathString(Uint8List rawPath) => FileSystemEntity._toStringFromUtf8Array(rawPath);

/// [path] で [body] を呼び、終わったら領域を手放す。
T _bosWithPath<T>(Uint8List rawPath, T Function(ffi.Pointer<ffi.Uint8> path) body) {
  final ffi.Pointer<ffi.Uint8> path = _bosPath(rawPath);
  try {
    return body(path);
  } finally {
    _bosRelease(path);
  }
}

T _bosWithString<T>(String string, T Function(ffi.Pointer<ffi.Uint8> path) body) =>
    _bosWithPath(utf8.encode(string), body);

/// [address] の 32 ビットの値（wasm32 のポインター・int）。
int _bosLoadU32(ffi.Pointer<ffi.Uint8> base, int offset) => (base + offset).cast<ffi.Uint32>().value;

/// [address] の 64 ビットの値。
int _bosLoadI64(ffi.Pointer<ffi.Uint8> base, int offset) => (base + offset).cast<ffi.Int64>().value;

/// `struct timespec`（tv_sec は 64 ビット、tv_nsec は long）をマイクロ秒に。
int _bosTimespecMicros(ffi.Pointer<ffi.Uint8> base, int offset) =>
    _bosLoadI64(base, offset) * 1000000 + (base + offset + 8).cast<ffi.Int32>().value ~/ 1000;

/// マイクロ秒を `struct timespec` に書く。
void _bosStoreTimespec(ffi.Pointer<ffi.Uint8> base, int offset, int micros) {
  final int seconds = micros ~/ 1000000;
  final int rest = micros % 1000000;
  (base + offset).cast<ffi.Int64>().value = rest < 0 ? seconds - 1 : seconds;
  (base + offset + 8).cast<ffi.Int32>().value = (rest < 0 ? rest + 1000000 : rest) * 1000;
  (base + offset + 12).cast<ffi.Int32>().value = 0;
}

/// stat(2)・lstat(2) の結果（必要な分だけ）。
class _BosStat {
  _BosStat._(ffi.Pointer<ffi.Uint8> buffer)
    : dev = _bosLoadI64(buffer, _bosStatDev),
      ino = _bosLoadI64(buffer, _bosStatIno),
      mode = _bosLoadU32(buffer, _bosStatMode),
      size = _bosLoadI64(buffer, _bosStatSizeField),
      accessed = _bosTimespecMicros(buffer, _bosStatAtime),
      modified = _bosTimespecMicros(buffer, _bosStatMtime),
      changed = _bosTimespecMicros(buffer, _bosStatCtime);

  final int dev;
  final int ino;
  final int mode;
  final int size;
  final int accessed;
  final int modified;
  final int changed;

  int get format => mode & _bosSIfmt;
  bool get isDirectory => format == _bosSIfdir;
  bool get isFile => format == _bosSIfreg;
  bool get isLink => format == _bosSIflnk;
  bool get isSocket => format == _bosSIfsock;
  bool get isPipe => format == _bosSIfifo;
  bool get isCharacterDevice => format == _bosSIfchr;

  /// stat(2)（[followLinks] が false なら lstat(2)）。失敗すれば null で、errno はそのまま。
  static _BosStat? ofPath(ffi.Pointer<ffi.Uint8> path, {bool followLinks = true}) {
    final ffi.Pointer<ffi.Uint8> buffer = _bosScratch;
    final int result = followLinks ? _bosStat(path, buffer) : _bosLstat(path, buffer);
    return result == 0 ? _BosStat._(buffer) : null;
  }

  /// fstat(2)。失敗すれば null。
  static _BosStat? ofFd(int fd) {
    final ffi.Pointer<ffi.Uint8> buffer = _bosScratch;
    return _bosFstat(fd, buffer) == 0 ? _BosStat._(buffer) : null;
  }
}

/// 環境変数 [name] の値。
String? _bosGetenvString(String name) =>
    _bosWithString(name, (ffi.Pointer<ffi.Uint8> pointer) {
      final ffi.Pointer<ffi.Uint8> value = _bosGetenv(pointer);
      return value == ffi.nullptr ? null : _bosCString(value);
    });

/// libc の変数 [name]（`environ` など）の番地。
ffi.Pointer<ffi.Uint8> _bosSymbol(String name) => _bosWithString(
  name,
  (ffi.Pointer<ffi.Uint8> pointer) => _bosDlsym(ffi.nullptr, pointer).cast<ffi.Uint8>(),
);
