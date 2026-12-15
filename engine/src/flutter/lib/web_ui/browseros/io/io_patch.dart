// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// BrowserOS 版の dart:io の patch（dart2wasm の `--standalone` で組むアプリのためのもの）。
//
// dart2wasm の io_patch.dart（sdk/lib/_internal/wasm/common/io_patch.dart）は、どの操作も
// UnsupportedError を投げる。BrowserOS は Linux と同じ口（libc・syscall）を持つので、ここではファイル・
// ディレクトリ・リンク・標準入出力・Platform・exit を、Dart VM の Linux 版（runtime/bin の *_linux.cc と
// file.cc・directory.cc）と同じ振る舞いで、libc の関数（→ libc.dart）を呼んで動かす。
//
// - 同期版（`File.readAsBytesSync` など）は、VM のネイティブの関数と同じ値（成功の値か OSError）を返す。
// - 非同期版（`File.readAsBytes` など）は、VM の IO サービスの代わりに同じ同期の操作を呼び、答えを
//   Future で返す（→ io_service.dart）。待つのはこのプロセスのワーカーだけ。
// - ソケット・HttpClient・Process・ファイルの見張り・ZLib・TLS は、この版ではまだ持たない（UnsupportedError）。
//
// browseros/build_sdk.dart がこのディレクトリーを SDK の lib/io/ に写し、libraries.json の dart:io の patch に
// する。

import 'dart:_internal' show patch;
import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:isolate';
import 'dart:typed_data';

part 'libc.dart';
part 'file_system.dart';
part 'io_service.dart';

// ---- ディレクトリ ----

@patch
class _Directory {
  @patch
  static _current(_Namespace namespace) => _BosDirectories.current();

  @patch
  static _setCurrent(_Namespace namespace, Uint8List path) => _BosDirectories.setCurrent(path);

  @patch
  static _createTemp(_Namespace namespace, Uint8List path) => _BosDirectories.createTemp(path);

  @patch
  static String _systemTemp(_Namespace namespace) => _BosDirectories.systemTemp();

  @patch
  static _exists(_Namespace namespace, Uint8List path) => _BosDirectories.exists(path);

  @patch
  static _create(_Namespace namespace, Uint8List path) => _BosDirectories.create(path);

  @patch
  static _deleteNative(_Namespace namespace, Uint8List path, bool recursive) =>
      _BosDirectories.delete(path, recursive);

  @patch
  static _rename(_Namespace namespace, Uint8List path, String newPath) => _BosDirectories.rename(path, newPath);

  @patch
  static void _fillWithDirectoryListing(
    _Namespace namespace,
    List<FileSystemEntity> list,
    Uint8List path,
    bool recursive,
    bool followLinks,
  ) {
    final _BosDirectoryListing listing = _BosDirectoryListing(path, recursive, followLinks);
    try {
      while (true) {
        final (int type, Object? value) = listing.next();
        switch (type) {
          case _AsyncDirectoryLister.listFile:
            list.add(File.fromRawPath(utf8.encode(value! as String)));
          case _AsyncDirectoryLister.listDirectory:
            list.add(Directory.fromRawPath(utf8.encode(value! as String)));
          case _AsyncDirectoryLister.listLink:
            list.add(Link.fromRawPath(utf8.encode(value! as String)));
          case _AsyncDirectoryLister.listError:
            throw FileSystemException._fromOSError(
              value! as OSError,
              'Directory listing failed',
              listing.currentPath,
            );
          default:
            return;
        }
      }
    } finally {
      listing.close();
    }
  }
}

@patch
class _AsyncDirectoryListerOps {
  @patch
  factory _AsyncDirectoryListerOps._(int pointer) => _BosAsyncDirectoryListerOps(pointer);
}

class _BosAsyncDirectoryListerOps implements _AsyncDirectoryListerOps {
  _BosAsyncDirectoryListerOps(this._pointer);

  final int _pointer;

  int? _getPointer() => _pointer;
}

@patch
class _EventHandler {
  @patch
  static void _sendData(Object? sender, SendPort sendPort, int data) {
    throw UnsupportedError("EventHandler._sendData");
  }
}

// ---- ファイル ----

@patch
class FileStat {
  @patch
  static _statSync(_Namespace namespace, String path) => _BosFiles.stat(path);
}

@patch
class FileSystemEntity {
  @patch
  static _getTypeNative(_Namespace namespace, Uint8List path, bool followLinks) =>
      _BosFiles.getType(path, followLinks);

  @patch
  static _identicalNative(_Namespace namespace, String path1, String path2) => _BosFiles.identical(path1, path2);

  @patch
  static _resolveSymbolicLinks(_Namespace namespace, Uint8List path) => _BosFiles.resolveSymbolicLinks(path);
}

@patch
class _File {
  @patch
  static _exists(_Namespace namespace, Uint8List path) => _BosFiles.exists(path);

  @patch
  static _create(_Namespace namespace, Uint8List path, bool exclusive) => _BosFiles.create(path, exclusive);

  @patch
  static _createLink(_Namespace namespace, Uint8List path, String target) => _BosFiles.createLink(path, target);

  @patch
  static List<dynamic> _createPipe(_Namespace namespace) {
    throw UnsupportedError("File._createPipe");
  }

  @patch
  static _linkTarget(_Namespace namespace, Uint8List path) => _BosFiles.linkTarget(path);

  @patch
  static _deleteNative(_Namespace namespace, Uint8List path) => _BosFiles.delete(path);

  @patch
  static _deleteLinkNative(_Namespace namespace, Uint8List path) => _BosFiles.deleteLink(path);

  @patch
  static _rename(_Namespace namespace, Uint8List oldPath, String newPath) => _BosFiles.rename(oldPath, newPath);

  @patch
  static _renameLink(_Namespace namespace, Uint8List oldPath, String newPath) =>
      _BosFiles.renameLink(oldPath, newPath);

  @patch
  static _copy(_Namespace namespace, Uint8List oldPath, String newPath) => _BosFiles.copy(oldPath, newPath);

  @patch
  static _lengthFromPath(_Namespace namespace, Uint8List path) => _BosFiles.lengthFromPath(path);

  @patch
  static _lastModified(_Namespace namespace, Uint8List path) => _BosFiles.lastModified(path);

  @patch
  static _lastAccessed(_Namespace namespace, Uint8List path) => _BosFiles.lastAccessed(path);

  @patch
  static _setLastModified(_Namespace namespace, Uint8List path, int micros) =>
      _BosFiles.setLastModified(path, micros);

  @patch
  static _setLastAccessed(_Namespace namespace, Uint8List path, int micros) =>
      _BosFiles.setLastAccessed(path, micros);

  @patch
  static _open(_Namespace namespace, Uint8List path, int mode) => _BosFiles.open(path, mode);

  @patch
  static int _openStdio(int fd) => _BosFiles.openStdio(fd);
}

/// 名前空間（VM ではアイソレートごとのパスの起点）。BrowserOS ではプロセスの cwd が起点なので中身は無い。
class _BosNamespace implements _Namespace {
  const _BosNamespace();
}

@patch
class _Namespace {
  @patch
  static void _setupNamespace(namespace) {}

  @patch
  static _Namespace get _namespace => const _BosNamespace();

  @patch
  static int get _namespacePointer => 0;
}

@patch
class _RandomAccessFileOps {
  @patch
  factory _RandomAccessFileOps._(int pointer) => _BosRandomAccessFileOps(pointer);
}

/// 開いたファイルの同期の操作（VM の _RandomAccessFileOpsImpl）。
class _BosRandomAccessFileOps implements _RandomAccessFileOps {
  _BosRandomAccessFileOps(this._id);

  final int _id;

  _BosOpenFile? get _file => _BosOpenFile.lookup(_id);

  /// 閉じたファイルへの操作（dart:io の側で先に止めるので、来るのは close の後の close だけ）
  static OSError get _closed => _bosOSError(_bosEBADF);

  int _getPointer() => _id;

  int get fd => _file?.fd ?? -1;

  int close() {
    final _BosOpenFile? file = _file;
    if (file == null) {
      return -1;
    }
    file.close();
    return 0;
  }

  readByte() => _file == null ? _closed : _BosFiles.readByte(_file!);

  read(int bytes) => _file == null ? _closed : _BosFiles.read(_file!, bytes);

  readInto(List<int> buffer, int start, int? end) =>
      _file == null ? _closed : _BosFiles.readInto(_file!, buffer, start, end ?? buffer.length);

  writeByte(int value) => _file == null ? _closed : _BosFiles.writeByte(_file!, value);

  writeFrom(List<int> buffer, int start, int? end) =>
      _file == null ? _closed : _BosFiles.writeFrom(_file!, buffer, start, end ?? buffer.length);

  position() => _file == null ? _closed : _BosFiles.position(_file!);

  setPosition(int position) => _file == null ? _closed : _BosFiles.setPosition(_file!, position);

  truncate(int length) => _file == null ? _closed : _BosFiles.truncate(_file!, length);

  length() => _file == null ? _closed : _BosFiles.length(_file!);

  flush() => _file == null ? _closed : _BosFiles.flush(_file!);

  lock(int lock, int start, int end) => _file == null ? _closed : _BosFiles.lock(_file!, lock, start, end);
}

@patch
class _IOCrypto {
  @patch
  static Uint8List getRandomBytes(int count) => _bosRandomBytes(count);
}

// ---- Platform ----

@patch
class _Platform {
  @patch
  static int _numberOfProcessors() {
    final int count = _bosSysconf(_bosScNprocessorsOnln);
    return count > 0 ? count : 1;
  }

  @patch
  static String _pathSeparator() => '/';

  @patch
  static String _operatingSystem() => 'linux';

  /// uname(2) の「sysname release version」（VM の Linux 版と同じ形）
  @patch
  static _operatingSystemVersion() {
    final ffi.Pointer<ffi.Uint8> buffer = _bosAllocate(65 * 6);
    try {
      if (_bosUname(buffer) != 0) {
        return _bosOSError();
      }
      return '${_bosCString(buffer)} ${_bosCString(buffer + 65 * 2)} ${_bosCString(buffer + 65 * 3)}';
    } finally {
      _bosRelease(buffer);
    }
  }

  @patch
  static _localHostname() {
    final ffi.Pointer<ffi.Uint8> buffer = _bosAllocate(256);
    try {
      buffer[255] = 0;
      return _bosGethostname(buffer, 255) == 0 ? _bosCString(buffer) : _bosOSError();
    } finally {
      _bosRelease(buffer);
    }
  }

  /// プロセスの argv[0]（VM はコマンド行で与えられた dart の名前をそのまま返す）
  @patch
  static _executable() {
    final ffi.Pointer<ffi.Uint8> variable = _bosSymbol('program_invocation_name');
    if (variable == ffi.nullptr) {
      return '';
    }
    final int pointer = variable.cast<ffi.Uint32>().value;
    return pointer == 0 ? '' : _bosCString(ffi.Pointer<ffi.Uint8>.fromAddress(pointer));
  }

  /// `/proc/self/exe` の指す先（VM の Linux 版と同じ）
  @patch
  static _resolvedExecutable() => _BosFiles.readLink('/proc/self/exe');

  @patch
  static List<String> _executableArguments() => <String>[];

  @patch
  static String? _packageConfig() => null;

  /// libc の `environ` の並び（`NAME=VALUE`）。setenv(3) で足したものも見える
  @patch
  static _environment() {
    final ffi.Pointer<ffi.Uint8> variable = _bosSymbol('environ');
    if (variable == ffi.nullptr) {
      return _bosOSError(_bosENOENT);
    }
    final int array = variable.cast<ffi.Uint32>().value;
    final List<String> result = <String>[];
    if (array == 0) {
      return result;
    }
    final ffi.Pointer<ffi.Uint32> entries = ffi.Pointer<ffi.Uint32>.fromAddress(array);
    for (int index = 0; ; index++) {
      final int entry = entries[index];
      if (entry == 0) {
        break;
      }
      result.add(_bosCString(ffi.Pointer<ffi.Uint8>.fromAddress(entry)));
    }
    return result;
  }

  @patch
  static String _version() => _bosDartVersion;

  /// VM の Linux 版と同じく $LANG（無ければ en_US）
  @patch
  static String _localeName() => _bosGetenvString('LANG') ?? 'en_US';

  /// 走らせたモジュール（`/proc/self/cmdline` の 2 つ目。Dart のローダーの `dartwasm <app.wasm>` の app.wasm）
  @patch
  static Uri _script() {
    final Object id = _BosFiles.open(utf8.encode('/proc/self/cmdline'), 0);
    if (id is! int) {
      return Uri();
    }
    final _BosOpenFile file = _BosOpenFile.lookup(id)!;
    final BytesBuilder bytes = BytesBuilder(copy: false);
    try {
      while (true) {
        final Uint8List? chunk = file.read(4096);
        if (chunk == null || chunk.isEmpty) {
          break;
        }
        bytes.add(chunk);
      }
    } finally {
      file.close();
    }
    final List<String> arguments = utf8.decode(bytes.takeBytes(), allowMalformed: true).split('\u0000');
    if (arguments.length < 2 || arguments[1].isEmpty) {
      return Uri();
    }
    final String path = arguments[1];
    return Uri.base.resolveUri(Uri.file(path));
  }
}

/// Dart の版（browseros/build_sdk.dart が組むときに SDK の版を書き込む）
const String _bosDartVersion = '@DART_VERSION@';

// ---- プロセス ----

@patch
class _ProcessUtils {
  static int _exitCode = 0;

  @patch
  static Never _exit(int status) {
    _bosExit(status);
    throw StateError('exit($status) returned');
  }

  @patch
  static void _setExitCode(int status) {
    _exitCode = status;
  }

  @patch
  static int _getExitCode() => _exitCode;

  @patch
  static void _sleep(int millis) {
    final ffi.Pointer<ffi.Uint8> request = _bosScratch + 128;
    final ffi.Pointer<ffi.Uint8> remaining = _bosScratch + 160;
    _bosStoreTimespec(request, 0, millis * 1000);
    while (_bosNanosleep(request, remaining) != 0 && _bosErrno() == _bosEINTR) {
      for (int index = 0; index < 16; index++) {
        request[index] = remaining[index];
      }
    }
  }

  @patch
  static int _pid(Process? process) {
    if (process != null) {
      throw UnsupportedError("ProcessUtils._pid");
    }
    return _bosGetpid();
  }

  @patch
  static Stream<ProcessSignal> _watchSignal(ProcessSignal signal) {
    throw UnsupportedError("ProcessUtils._watchSignal");
  }
}

@patch
class ProcessInfo {
  @patch
  static int get currentRss {
    throw UnsupportedError("ProcessInfo.currentRss");
  }

  @patch
  static int get maxRss {
    throw UnsupportedError("ProcessInfo.maxRss");
  }
}

@patch
class Process {
  @patch
  static Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
    bool runInShell = false,
    ProcessStartMode mode = ProcessStartMode.normal,
  }) {
    throw UnsupportedError("Process.start");
  }

  @patch
  static Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
    bool runInShell = false,
    Encoding? stdoutEncoding = systemEncoding,
    Encoding? stderrEncoding = systemEncoding,
  }) {
    throw UnsupportedError("Process.run");
  }

  @patch
  static ProcessResult runSync(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
    bool runInShell = false,
    Encoding? stdoutEncoding = systemEncoding,
    Encoding? stderrEncoding = systemEncoding,
  }) {
    throw UnsupportedError("Process.runSync");
  }

  @patch
  static bool killPid(int pid, [ProcessSignal signal = ProcessSignal.sigterm]) {
    throw UnsupportedError("Process.killPid");
  }
}

// ---- ネットワーク（この版では持たない） ----

@patch
class InternetAddress {
  @patch
  static InternetAddress get loopbackIPv4 {
    throw UnsupportedError("InternetAddress.loopbackIPv4");
  }

  @patch
  static InternetAddress get loopbackIPv6 {
    throw UnsupportedError("InternetAddress.loopbackIPv6");
  }

  @patch
  static InternetAddress get anyIPv4 {
    throw UnsupportedError("InternetAddress.anyIPv4");
  }

  @patch
  static InternetAddress get anyIPv6 {
    throw UnsupportedError("InternetAddress.anyIPv6");
  }

  @patch
  factory InternetAddress(String address, {InternetAddressType? type}) {
    throw UnsupportedError("InternetAddress");
  }

  @patch
  factory InternetAddress.fromRawAddress(Uint8List rawAddress, {InternetAddressType? type}) {
    throw UnsupportedError("InternetAddress.fromRawAddress");
  }

  @patch
  static Future<List<InternetAddress>> lookup(String host, {InternetAddressType type = InternetAddressType.any}) {
    throw UnsupportedError("InternetAddress.lookup");
  }

  @patch
  static InternetAddress _cloneWithNewHost(InternetAddress address, String host) {
    throw UnsupportedError("InternetAddress._cloneWithNewHost");
  }

  @patch
  static InternetAddress? tryParse(String address) {
    throw UnsupportedError("InternetAddress.tryParse");
  }
}

@patch
class NetworkInterface {
  @patch
  static bool get listSupported {
    throw UnsupportedError("NetworkInterface.listSupported");
  }

  @patch
  static Future<List<NetworkInterface>> list({
    bool includeLoopback = false,
    bool includeLinkLocal = false,
    InternetAddressType type = InternetAddressType.any,
  }) {
    throw UnsupportedError("NetworkInterface.list");
  }
}

@patch
class RawServerSocket {
  @patch
  static Future<RawServerSocket> bind(address, int port, {int backlog = 0, bool v6Only = false, bool shared = false}) {
    throw UnsupportedError("RawServerSocket.bind");
  }
}

@patch
class ServerSocket {
  @patch
  static Future<ServerSocket> _bind(address, int port, {int backlog = 0, bool v6Only = false, bool shared = false}) {
    throw UnsupportedError("ServerSocket.bind");
  }
}

@patch
class RawSocket {
  @patch
  static Future<RawSocket> connect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) {
    throw UnsupportedError("RawSocket constructor");
  }

  @patch
  static Future<ConnectionTask<RawSocket>> startConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
  }) {
    throw UnsupportedError("RawSocket constructor");
  }
}

@patch
class Socket {
  @patch
  static Future<Socket> _connect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) {
    throw UnsupportedError("Socket constructor");
  }

  @patch
  static Future<ConnectionTask<Socket>> _startConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
  }) {
    throw UnsupportedError("Socket constructor");
  }
}

@patch
class SocketControlMessage {
  @patch
  factory SocketControlMessage.fromHandles(List<ResourceHandle> handles) {
    throw UnsupportedError("SocketControlMessage constructor");
  }
}

@patch
class ResourceHandle {
  @patch
  factory ResourceHandle.fromFile(RandomAccessFile file) {
    throw UnsupportedError("ResourceHandle.fromFile constructor");
  }

  @patch
  factory ResourceHandle.fromSocket(Socket socket) {
    throw UnsupportedError("ResourceHandle.fromSocket constructor");
  }

  @patch
  factory ResourceHandle.fromRawSocket(RawSocket rawSocket) {
    throw UnsupportedError("ResourceHandle.fromRawSocket constructor");
  }

  @patch
  factory ResourceHandle.fromRawDatagramSocket(RawDatagramSocket rawDatagramSocket) {
    throw UnsupportedError("ResourceHandle.fromRawDatagramSocket constructor");
  }

  @patch
  factory ResourceHandle.fromStdin(Stdin stdin) {
    throw UnsupportedError("ResourceHandle.fromStdin constructor");
  }

  @patch
  factory ResourceHandle.fromStdout(Stdout stdout) {
    throw UnsupportedError("ResourceHandle.fromStdout constructor");
  }

  @patch
  factory ResourceHandle.fromReadPipe(ReadPipe pipe) {
    throw UnsupportedError("ResourceHandle.fromReadPipe constructor");
  }

  @patch
  factory ResourceHandle.fromWritePipe(WritePipe pipe) {
    throw UnsupportedError("ResourceHandle.fromWritePipe constructor");
  }
}

@patch
class SecureSocket {
  @patch
  factory SecureSocket._(RawSecureSocket rawSocket) {
    throw UnsupportedError("SecureSocket constructor");
  }
}

@patch
class RawSynchronousSocket {
  @patch
  static RawSynchronousSocket connectSync(dynamic host, int port) {
    throw UnsupportedError("RawSynchronousSocket.connectSync");
  }
}

@patch
class RawSocketOption {
  @patch
  static int _getOptionValue(int key) {
    throw UnsupportedError("RawSocketOption._getOptionValue");
  }
}

@patch
class SecurityContext {
  @patch
  factory SecurityContext({bool withTrustedRoots = false}) {
    throw UnsupportedError("SecurityContext constructor");
  }

  @patch
  static SecurityContext get defaultContext {
    throw UnsupportedError("default SecurityContext getter");
  }

  @patch
  static bool get alpnSupported {
    throw UnsupportedError("SecurityContext alpnSupported getter");
  }
}

@patch
class X509Certificate {
  @patch
  factory X509Certificate._() {
    throw UnsupportedError("X509Certificate constructor");
  }
}

@patch
class RawDatagramSocket {
  @patch
  static Future<RawDatagramSocket> bind(
    dynamic host,
    int port, {
    bool reuseAddress = true,
    bool reusePort = false,
    int ttl = 1,
  }) {
    throw UnsupportedError("RawDatagramSocket.bind");
  }
}

@patch
class _SecureFilter {
  @patch
  factory _SecureFilter._() {
    throw UnsupportedError("_SecureFilter._SecureFilter");
  }
}

// ---- 標準入出力 ----

@patch
class _StdIOUtils {
  /// VM は端末・パイプをソケットとして読むが、ここはどれもファイルと同じく read(2) で読む（→ _FileStream.forStdin）
  @patch
  static Stdin _getStdioInputStream(int fd) {
    final Object type = _getStdioHandleType(fd);
    if (type is OSError) {
      throw FileSystemException("Failed to get type of stdio handle (fd $fd)", "", type);
    }
    return Stdin._(_FileStream.forStdin(), fd);
  }

  @patch
  static _getStdioOutputStream(int fd) {
    final Object type = _getStdioHandleType(fd);
    if (type is OSError) {
      throw FileSystemException("Failed to get type of stdio handle (fd $fd)", "", type);
    }
    return Stdout._(IOSink(_StdConsumer._(fd)), fd);
  }

  @patch
  static int _socketType(Socket socket) {
    throw UnsupportedError("StdIOUtils._socketType");
  }

  @patch
  static _getStdioHandleType(int fd) => _BosFiles.stdioHandleType(fd);
}

@patch
class _WindowsCodePageDecoder {
  @patch
  static String _decodeBytes(List<int> bytes) {
    throw UnsupportedError("_WindowsCodePageDecoder._decodeBytes");
  }
}

@patch
class _WindowsCodePageEncoder {
  @patch
  static List<int> _encodeString(String string) {
    throw UnsupportedError("_WindowsCodePageEncoder._encodeString");
  }
}

@patch
class RawZLibFilter {
  @patch
  static RawZLibFilter _makeZLibDeflateFilter(
    bool gzip,
    int level,
    int windowBits,
    int memLevel,
    int strategy,
    List<int>? dictionary,
    bool raw,
  ) {
    throw UnsupportedError("_newZLibDeflateFilter");
  }

  @patch
  static RawZLibFilter _makeZLibInflateFilter(bool gzip, int windowBits, List<int>? dictionary, bool raw) {
    throw UnsupportedError("_newZLibInflateFilter");
  }
}

/// 端末の設定（termios の c_lflag）の 1 つの印を読む・書く（stdio_linux.cc）
abstract final class _BosTerminal {
  static Object getFlag(int fd, int flag) {
    final ffi.Pointer<ffi.Uint8> termios = _bosScratch;
    if (_bosTcgetattr(fd, termios) != 0) {
      return _bosOSError();
    }
    return (_bosLoadU32(termios, _bosTermiosLflag) & flag) != 0;
  }

  static Object? setFlag(int fd, int flag, bool enabled) {
    final ffi.Pointer<ffi.Uint8> termios = _bosScratch;
    if (_bosTcgetattr(fd, termios) != 0) {
      return _bosOSError();
    }
    final ffi.Pointer<ffi.Uint32> lflag = (termios + _bosTermiosLflag).cast<ffi.Uint32>();
    lflag.value = enabled ? lflag.value | flag : lflag.value & ~flag;
    return _bosTcsetattr(fd, 0, termios) == 0 ? null : _bosOSError();
  }

  /// $TERM が ANSI のエスケープを解す端末か（stdio_linux.cc の TermIsKnownToSupportAnsi）
  static bool supportsAnsi(int fd) {
    if (_bosIsatty(fd) == 0) {
      return false;
    }
    final String? term = _bosGetenvString('TERM');
    return term != null &&
        (term.contains('xterm') || term.contains('screen') || term.contains('rxvt') || term.contains('tmux'));
  }

  /// ioctl(TIOCGWINSZ) の [列, 行]。取れなければ null
  static List<int>? size(int fd) {
    final ffi.Pointer<ffi.Uint8> winsize = _bosScratch + 128;
    final ffi.Pointer<ffi.Uint32> varargs = (_bosScratch + 192).cast<ffi.Uint32>();
    varargs.value = winsize.address;
    if (_bosIoctl(fd, _bosTiocgwinsz, varargs) != 0) {
      return null;
    }
    final int rows = winsize.cast<ffi.Uint16>()[0];
    final int columns = winsize.cast<ffi.Uint16>()[1];
    if (rows == 0 && columns == 0) {
      return null;
    }
    return <int>[columns, rows];
  }
}

@patch
class Stdin {
  @patch
  int readByteSync() {
    final ffi.Pointer<ffi.Uint8> byte = _bosScratch + 200;
    int result;
    do {
      result = _bosRead(_fd, byte, 1);
    } while (result < 0 && _bosErrno() == _bosEINTR);
    if (result < 0) {
      throw StdinException("Error reading byte from stdin", _bosOSError());
    }
    return result == 0 ? -1 : byte.value;
  }

  static bool _get(int fd, int flag, String what) {
    final Object result = _BosTerminal.getFlag(fd, flag);
    if (result is OSError) {
      throw StdinException("Error getting terminal $what", result);
    }
    return result as bool;
  }

  static void _set(int fd, int flag, bool enabled, String what) {
    final Object? result = _BosTerminal.setFlag(fd, flag, enabled);
    if (result is OSError) {
      throw StdinException("Error setting terminal $what", result);
    }
  }

  @patch
  bool get echoMode => _get(_fd, _bosEcho, 'echo mode');

  @patch
  void set echoMode(bool enabled) => _set(_fd, _bosEcho, enabled, 'echo mode');

  @patch
  bool get echoNewlineMode => _get(_fd, _bosEchonl, 'echo newline mode');

  @patch
  void set echoNewlineMode(bool enabled) => _set(_fd, _bosEchonl, enabled, 'echo newline mode');

  @patch
  bool get lineMode => _get(_fd, _bosIcanon, 'line mode');

  @patch
  void set lineMode(bool enabled) => _set(_fd, _bosIcanon, enabled, 'line mode');

  @patch
  bool get supportsAnsiEscapes => _BosTerminal.supportsAnsi(_fd);
}

@patch
class Stdout {
  @patch
  bool _hasTerminal(int fd) => _BosTerminal.size(fd) != null;

  @patch
  int _terminalColumns(int fd) => _terminalSize(fd)[0];

  @patch
  int _terminalLines(int fd) => _terminalSize(fd)[1];

  static List<int> _terminalSize(int fd) {
    final List<int>? size = _BosTerminal.size(fd);
    if (size == null) {
      throw StdoutException("Could not get terminal size", _bosOSError());
    }
    return size;
  }

  @patch
  static bool _supportsAnsiEscapes(int fd) => _BosTerminal.supportsAnsi(fd);
}

@patch
class _FileSystemWatcher {
  @patch
  static Stream<FileSystemEvent> _watch(String path, int events, bool recursive) {
    throw UnsupportedError("_FileSystemWatcher.watch");
  }

  @patch
  static bool get isSupported => false;
}

@patch
class _IOService {
  @patch
  static Future<Object?> _dispatch(int request, List data) {
    try {
      return Future<Object?>.value(_BosIOService.dispatch(request, data));
    } catch (error, stackTrace) {
      return Future<Object?>.error(error, stackTrace);
    }
  }
}
