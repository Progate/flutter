// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// BrowserOS の画面を配る係（windowserver）から窓をもらい、描いた結果を窓へ出し、
// 窓に届く入力をフレームワークへ渡す。
//
// 取り決めは「DISPLAY（既定 127.0.0.1:6000）の TCP のソケットに 1 行ずつ書く」
// 「画素は係が教えるファイル（/dev/shm/windows/…）に書く」の 2 つだけで、
// どちらも libc（socket・connect・send・recv・fopen・pwrite）で話す。Linux の
// Flutter の embedder が Wayland の合成器へ繋ぐのと同じく、アプリのプロセスが
// そのまま窓のクライアントになる。
//
//   surface <w> <h>                  窓をください（0 0 なら係が決める）
//   ◀ surface <id> <path> <w> <h>    画素はこのファイルへ
//   commit <id> <y> <h> <w> <h>      この行を書き換えた（描いた大きさも添える）
//   ◀ configure <id> <w> <h> …       大きさが変わった
//   ◀ pointer <id> <phase> <x> <y> [button [rootX rootY]] [touch]
//   ◀ close <id>                     閉じてほしい

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

@Native<Int32 Function(Int32, Int32, Int32)>(symbol: 'socket', assetId: 'libc', isLeaf: true)
external int _libcSocket(int domain, int type, int protocol);

@Native<Int32 Function(Int32, Pointer<Uint8>, Uint32)>(symbol: 'connect', assetId: 'libc', isLeaf: true)
external int _libcConnect(int fd, Pointer<Uint8> address, int length);

@Native<IntPtr Function(Int32, Pointer<Uint8>, Size, Int32)>(symbol: 'send', assetId: 'libc', isLeaf: true)
external int _libcSend(int fd, Pointer<Uint8> buffer, int length, int flags);

@Native<IntPtr Function(Int32, Pointer<Uint8>, Size, Int32)>(symbol: 'recv', assetId: 'libc', isLeaf: true)
external int _libcRecv(int fd, Pointer<Uint8> buffer, int length, int flags);

@Native<Int32 Function(Pointer<LibcFile>)>(symbol: 'fileno', assetId: 'libc', isLeaf: true)
external int _libcFileno(Pointer<LibcFile> file);

@Native<IntPtr Function(Int32, Pointer<Uint8>, Size, Int64)>(symbol: 'pwrite', assetId: 'libc', isLeaf: true)
external int _libcPwrite(int fd, Pointer<Uint8> buffer, int length, int offset);

@Native<Int32 Function(Int32)>(symbol: 'close', assetId: 'libc', isLeaf: true)
external int _libcClose(int fd);

@Native<Void Function(Int32)>(symbol: 'exit', assetId: 'libc', isLeaf: true)
external void _libcExit(int code);

const int _afInet = 2;
const int _sockStream = 1;
const int _msgDontWait = 0x40;
const int _msgNoSignal = 0x4000;

/// 窓の出来事を汲みに行く間隔。係の行はソケットに溜まるので、刻んで読む。
const Duration _pollInterval = Duration(milliseconds: 4);

/// 窓 1 つ。[FramePresenter] として描いた結果を窓の画素ファイルへ書く。
class WindowClient implements FramePresenter {
  WindowClient._(this._socket);

  final int _socket;
  final Pointer<Uint8> _receiveBuffer = libcMalloc(_receiveBufferSize).cast<Uint8>();
  static const int _receiveBufferSize = 64 * 1024;
  final BytesBuilder _pending = BytesBuilder(copy: true);
  final Stopwatch _clock = Stopwatch()..start();
  final PointerDataConverter _pointerConverter = PointerDataConverter();
  Timer? _poll;

  int _id = 0;
  int _width = 0;
  int _height = 0;
  int _pixelFd = -1;
  Pointer<LibcFile> _pixelFile = nullptr;
  bool _pointerDown = false;

  /// 出したフレームの数（試験が数える）。
  int presentedFrameCount = 0;

  /// `DISPLAY` の係に繋いで窓をもらう。係がいなければ null（画面の無い世界）。
  static WindowClient? connect() {
    final String display = getEnvironmentVariable('DISPLAY') ?? '127.0.0.1:6000';
    final List<String> hostAndPort = display.split(':');
    final String host = hostAndPort.first.isEmpty ? '127.0.0.1' : hostAndPort.first;
    // `host:port.screen` の screen は窓をどの画面に置くかで、繋ぐ先には関わらない。
    final int port =
        int.tryParse(hostAndPort.length > 1 ? hostAndPort[1].split('.').first : '') ?? 6000;
    final List<int>? octets = _parseIpv4(host == 'localhost' ? '127.0.0.1' : host);
    if (octets == null) {
      printWarning('windowserver: DISPLAY=$display is not an IPv4 address');
      return null;
    }
    final int socket = _libcSocket(_afInet, _sockStream, 0);
    if (socket < 0) {
      printWarning('windowserver: socket() failed');
      return null;
    }
    final Pointer<Uint8> address = libcMalloc(16).cast<Uint8>();
    // struct sockaddr_in: sin_family（そのままの並び）・sin_port（ネットワークの並び）・sin_addr・0 の詰め物
    copyToNative(address, <int>[_afInet & 0xff, _afInet >> 8, port >> 8, port & 0xff, ...octets, 0, 0, 0, 0, 0, 0, 0, 0]);
    final int connected = _libcConnect(socket, address, 16);
    libcFree(address.cast<Void>());
    if (connected != 0) {
      printWarning('windowserver: cannot connect to DISPLAY=$display');
      _libcClose(socket);
      return null;
    }
    final client = WindowClient._(socket);
    final ui.Size requested = _requestedSize();
    client._send('surface ${requested.width.round()} ${requested.height.round()}');
    // 係の返事（surface）までは待つ。窓が無いまま最初のフレームを描いても出す先が無い。
    while (client._id == 0) {
      if (!client._receive(blocking: true)) {
        return null;
      }
    }
    client._send('title ${client._id} ${_encodeText(_windowTitle())}');
    client._poll = Timer.periodic(_pollInterval, (_) => client._receive(blocking: false));
    return client;
  }

  static ui.Size _requestedSize() {
    final String? size = getEnvironmentVariable('FLUTTER_WINDOW_SIZE');
    final List<String>? parts = size?.split('x');
    if (parts != null && parts.length == 2) {
      final int? width = int.tryParse(parts[0]);
      final int? height = int.tryParse(parts[1]);
      if (width != null && height != null) {
        return ui.Size(width.toDouble(), height.toDouble());
      }
    }
    return ui.Size.zero;
  }

  static String _windowTitle() => getEnvironmentVariable('FLUTTER_WINDOW_TITLE') ?? 'Flutter';

  /// 窓の画素と論理の 1px の比。Flutter の Linux の embedder（GTK）と同じく環境変数 GDK_SCALE で受ける。
  /// 正の数でなければ 1。
  static final double _scale = () {
    final double? scale = double.tryParse(getEnvironmentVariable('GDK_SCALE') ?? '');
    return scale != null && scale.isFinite && scale > 0 ? scale : 1.0;
  }();

  static List<int>? _parseIpv4(String host) {
    final List<int?> octets = host.split('.').map(int.tryParse).toList();
    if (octets.length != 4 || octets.any((int? octet) => octet == null || octet < 0 || octet > 255)) {
      return null;
    }
    return octets.cast<int>();
  }

  /// 係と同じ `%XX` で書く（英数字だけそのまま）。
  static String _encodeText(String text) {
    final buffer = StringBuffer();
    for (final int byte in utf8.encode(text)) {
      final bool plain =
          (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5a) || (byte >= 0x61 && byte <= 0x7a);
      if (plain) {
        buffer.writeCharCode(byte);
      } else {
        buffer.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return buffer.toString();
  }

  /// 環境変数 FLUTTER_WINDOW_DEBUG があれば、係と交わした行を書く。
  static final bool _debug = getEnvironmentVariable('FLUTTER_WINDOW_DEBUG') != null;

  void _send(String line) {
    if (_debug) {
      print('windowserver ◀ $line');
    }
    final Uint8List bytes = utf8.encode('$line\n');
    final Pointer<Uint8> buffer = libcMalloc(bytes.length).cast<Uint8>();
    copyToNative(buffer, bytes);
    var offset = 0;
    while (offset < bytes.length) {
      final int sent = _libcSend(_socket, buffer + offset, bytes.length - offset, _msgNoSignal);
      if (sent <= 0) {
        break;
      }
      offset += sent;
    }
    libcFree(buffer.cast<Void>());
  }

  /// ソケットに届いた行を読んで処理する。繋がりが切れていれば false。
  bool _receive({required bool blocking}) {
    while (true) {
      final int received = _libcRecv(
        _socket,
        _receiveBuffer,
        _receiveBufferSize,
        blocking ? 0 : _msgDontWait,
      );
      if (received == 0) {
        _onDisconnected();
        return false;
      }
      if (received < 0) {
        // EAGAIN（まだ何も来ていない）。
        return true;
      }
      _pending.add(copyFromNative(_receiveBuffer, received));
      _dispatchLines();
      if (blocking || received < _receiveBufferSize) {
        return true;
      }
    }
  }

  void _dispatchLines() {
    final Uint8List bytes = _pending.takeBytes();
    var start = 0;
    for (var index = 0; index < bytes.length; index++) {
      if (bytes[index] == 0x0a) {
        _handleLine(utf8.decode(Uint8List.sublistView(bytes, start, index)));
        start = index + 1;
      }
    }
    if (start < bytes.length) {
      _pending.add(Uint8List.sublistView(bytes, start));
    }
  }

  void _handleLine(String line) {
    if (_debug) {
      print('windowserver ▶ $line');
    }
    final List<String> fields = line.trim().split(' ');
    if (fields.isEmpty) {
      return;
    }
    int number(int at) => at < fields.length ? (int.tryParse(fields[at]) ?? 0) : 0;
    double decimal(int at) => at < fields.length ? (double.tryParse(fields[at]) ?? 0) : 0;
    switch (fields.first) {
      case 'surface':
        _id = number(1);
        _openPixels(fields.length > 2 ? fields[2] : '');
        _resize(number(3), number(4));
      case 'configure':
        if (number(1) == _id) {
          _resize(number(2), number(3));
        }
      case 'pointer':
        if (number(1) == _id && fields.length >= 5) {
          _handlePointer(
            fields[2],
            decimal(3),
            decimal(4),
            button: number(5),
            touch: fields.last == 'touch',
          );
        }
      case 'scroll':
        if (number(1) == _id && fields.length >= 6) {
          _handleScroll(decimal(2), decimal(3), decimal(4), decimal(5));
        }
      case 'close':
        if (number(1) == _id) {
          _close();
          _libcExit(0);
        }
    }
  }

  void _openPixels(String path) {
    if (_pixelFile != nullptr) {
      libcFclose(_pixelFile);
      _pixelFile = nullptr;
      _pixelFd = -1;
    }
    final Pointer<Uint8> nativePath = toNativeUtf8(path);
    final Pointer<Uint8> mode = toNativeUtf8('r+b');
    _pixelFile = libcFopen(nativePath, mode);
    libcFree(nativePath.cast<Void>());
    libcFree(mode.cast<Void>());
    _pixelFd = _pixelFile == nullptr ? -1 : _libcFileno(_pixelFile);
    if (_pixelFd < 0) {
      printWarning('windowserver: cannot open the window pixels at $path');
    }
  }

  void _resize(int width, int height) {
    _width = width;
    _height = height;
    final EngineFlutterView? view = EnginePlatformDispatcher.instance.implicitView;
    view?.setPhysicalSize(ui.Size(width.toDouble(), height.toDouble()), devicePixelRatio: _scale);
    // 大きさが変わったら描き直す（configure の後は前の絵が窓に合わない）。
    EnginePlatformDispatcher.instance.scheduleFrame();
  }

  Duration get _timeStamp => _clock.elapsed;

  void _handlePointer(String phase, double x, double y, {required int button, required bool touch}) {
    final ui.PointerDeviceKind kind = touch ? ui.PointerDeviceKind.touch : ui.PointerDeviceKind.mouse;
    final int device = touch ? 1 : 0;
    // X の番号（1 左・2 中・3 右）を Flutter のボタンの印へ。
    // （Flutter の kPrimaryButton 1・kSecondaryButton 2・kMiddleMouseButton 4）
    final int buttons = switch (button) {
      3 => 0x02,
      2 => 0x04,
      _ => 0x01,
    };
    final ui.PointerChange change;
    final int pressed;
    switch (phase) {
      case 'down':
        _pointerDown = true;
        change = ui.PointerChange.down;
        pressed = buttons;
      case 'up':
        _pointerDown = false;
        change = ui.PointerChange.up;
        pressed = 0;
      default:
        change = _pointerDown ? ui.PointerChange.move : ui.PointerChange.hover;
        pressed = _pointerDown ? buttons : 0;
    }
    if (touch && change == ui.PointerChange.hover) {
      return;
    }
    final data = <ui.PointerData>[];
    _pointerConverter.convert(
      data,
      viewId: kImplicitViewId,
      timeStamp: _timeStamp,
      change: change,
      kind: kind,
      device: device,
      physicalX: x,
      physicalY: y,
      buttons: pressed,
      pressure: pressed == 0 ? 0 : 1,
      pressureMax: 1,
    );
    EnginePlatformDispatcher.instance.invokeOnPointerDataPacket(ui.PointerDataPacket(data: data));
  }

  void _handleScroll(double x, double y, double deltaX, double deltaY) {
    final data = <ui.PointerData>[];
    _pointerConverter.convert(
      data,
      viewId: kImplicitViewId,
      timeStamp: _timeStamp,
      change: _pointerDown ? ui.PointerChange.move : ui.PointerChange.hover,
      kind: ui.PointerDeviceKind.mouse,
      signalKind: ui.PointerSignalKind.scroll,
      physicalX: x,
      physicalY: y,
      scrollDeltaX: deltaX,
      scrollDeltaY: deltaY,
    );
    EnginePlatformDispatcher.instance.invokeOnPointerDataPacket(ui.PointerDataPacket(data: data));
  }

  @override
  void present(EngineFlutterView view, RenderedPixels pixels) {
    if (_pixelFd < 0 || _width == 0 || _height == 0) {
      return;
    }
    final int width = pixels.width < _width ? pixels.width : _width;
    final int height = pixels.height < _height ? pixels.height : _height;
    final int windowRowBytes = _width * 4;
    if (pixels.rowBytes == windowRowBytes && width == _width) {
      // 行の幅が窓と同じなら、画素をそのまま 1 回で書く（写しは作らない）。
      _libcPwrite(_pixelFd, pixels.pixels, windowRowBytes * height, 0);
    } else {
      for (var row = 0; row < height; row++) {
        _libcPwrite(_pixelFd, pixels.pixels + row * pixels.rowBytes, width * 4, row * windowRowBytes);
      }
    }
    _send('commit $_id 0 $height ${pixels.width} ${pixels.height}');
    presentedFrameCount++;
  }

  void _onDisconnected() {
    _close();
  }

  void _close() {
    _poll?.cancel();
    _poll = null;
    if (_pixelFile != nullptr) {
      libcFclose(_pixelFile);
      _pixelFile = nullptr;
      _pixelFd = -1;
    }
  }
}

/// 窓を開いて [framePresenter] にする。係がいなければ何もしない（描いた結果は捨てる）。
void connectWindow() {
  final WindowClient? client = WindowClient.connect();
  if (client != null) {
    framePresenter = client;
  }
}
