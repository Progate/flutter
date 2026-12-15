// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// 非同期版の口（`_IOService._dispatch`）。
//
// VM は頼みを IO サービスのスレッドへ送り、そこで同期の操作（runtime/bin の `*Request`）を走らせて答えを
// 返す。BrowserOS のアプリのプロセスはワーカー 1 つなので、ここで同じ同期の操作をそのまま呼び、答えを
// VM の `*Request` と同じ形（成功の値か、`[_osErrorResponse, errno, 文]` などのエラーの並び）にして
// Future で返す。待つのはこのプロセス（ワーカー）だけで、ブラウザーの画面は止まらない。

part of "io_patch.dart";

abstract final class _BosIOService {
  /// 同期の操作の答え（値か OSError）を、IO サービスの答えの形にする。
  static Object? _response(Object? result) {
    if (result is OSError) {
      return <Object?>[_osErrorResponse, result.errorCode, result.message];
    }
    if (result is ArgumentError) {
      return <Object?>[_illegalArgumentResponse];
    }
    return result;
  }

  static final List<Object?> _fileClosed = <Object?>[_fileClosedResponse];

  static Object? dispatch(int request, List data) {
    switch (request) {
      // ---- パスで頼むもの（data[0] は名前空間で、使わない） ----
      case _IOService.fileExists:
        return _response(_BosFiles.exists(data[1] as Uint8List));
      case _IOService.fileCreate:
        return _response(_BosFiles.create(data[1] as Uint8List, data[2] as bool));
      case _IOService.fileDelete:
        return _response(_BosFiles.delete(data[1] as Uint8List));
      case _IOService.fileRename:
        return _response(_BosFiles.rename(data[1] as Uint8List, data[2] as String));
      case _IOService.fileCopy:
        return _response(_BosFiles.copy(data[1] as Uint8List, data[2] as String));
      case _IOService.fileOpen:
        return _response(_BosFiles.open(data[1] as Uint8List, data[2] as int));
      case _IOService.fileResolveSymbolicLinks:
        return _response(_BosFiles.resolveSymbolicLinks(data[1] as Uint8List));
      case _IOService.fileLengthFromPath:
        return _response(_BosFiles.lengthFromPath(data[1] as Uint8List));
      case _IOService.fileLastAccessed:
        return _response(_BosFiles.lastAccessed(data[1] as Uint8List));
      case _IOService.fileSetLastAccessed:
        return _response(_BosFiles.setLastAccessed(data[1] as Uint8List, data[2] as int));
      case _IOService.fileLastModified:
        return _response(_BosFiles.lastModified(data[1] as Uint8List));
      case _IOService.fileSetLastModified:
        return _response(_BosFiles.setLastModified(data[1] as Uint8List, data[2] as int));
      case _IOService.fileCreateLink:
        return _response(_BosFiles.createLink(data[1] as Uint8List, data[2] as String));
      case _IOService.fileDeleteLink:
        return _response(_BosFiles.deleteLink(data[1] as Uint8List));
      case _IOService.fileRenameLink:
        return _response(_BosFiles.renameLink(data[1] as Uint8List, data[2] as String));
      case _IOService.fileLinkTarget:
        return _response(_BosFiles.linkTarget(data[1] as Uint8List));
      case _IOService.fileType:
        final Object type = _BosFiles.getType(data[1] as Uint8List, data[2] as bool);
        return _response(type);
      case _IOService.fileIdentical:
        return _response(_BosFiles.identical(data[1] as String, data[2] as String));
      case _IOService.fileStat:
        final Object stat = _BosFiles.stat(data[1] as String);
        if (stat is Int64List) {
          return <Object?>[_successResponse, <Object?>[...stat]];
        }
        return _response(stat);
      case _IOService.directoryCreate:
        return _response(_BosDirectories.create(data[1] as Uint8List));
      case _IOService.directoryDelete:
        return _response(_BosDirectories.delete(data[1] as Uint8List, data[2] as bool));
      case _IOService.directoryExists:
        return _response(_BosDirectories.exists(data[1] as Uint8List));
      case _IOService.directoryCreateTemp:
        return _response(_BosDirectories.createTemp(data[1] as Uint8List));
      case _IOService.directoryRename:
        return _response(_BosDirectories.rename(data[1] as Uint8List, data[2] as String));
      case _IOService.directoryListStart:
        return _BosDirectoryListing(data[1] as Uint8List, data[2] as bool, data[3] as bool).id;
      case _IOService.directoryListNext:
        return _listNext(data[0] as int);
      case _IOService.directoryListStop:
        _BosDirectoryListing.lookup(data[0] as int)?.close();
        return true;

      // ---- 開いたファイルに頼むもの（data[0] は番号） ----
      case _IOService.fileClose:
        final _BosOpenFile? file = _BosOpenFile.lookup(data[0] as int);
        if (file == null) {
          return -1;
        }
        file.close();
        return 0;
      case _IOService.filePosition:
      case _IOService.fileSetPosition:
      case _IOService.fileTruncate:
      case _IOService.fileLength:
      case _IOService.fileFlush:
      case _IOService.fileReadByte:
      case _IOService.fileWriteByte:
      case _IOService.fileRead:
      case _IOService.fileReadInto:
      case _IOService.fileWriteFrom:
      case _IOService.fileLock:
        final _BosOpenFile? file = _BosOpenFile.lookup(data[0] as int);
        if (file == null || file.isClosed) {
          return _fileClosed;
        }
        return _openFileRequest(request, file, data);
    }
    throw UnsupportedError('_IOService request $request');
  }

  static Object? _openFileRequest(int request, _BosOpenFile file, List data) {
    switch (request) {
      case _IOService.filePosition:
        return _response(_BosFiles.position(file));
      case _IOService.fileSetPosition:
        return _response(_BosFiles.setPosition(file, data[1] as int));
      case _IOService.fileTruncate:
        return _response(_BosFiles.truncate(file, data[1] as int));
      case _IOService.fileLength:
        return _response(_BosFiles.length(file));
      case _IOService.fileFlush:
        return _response(_BosFiles.flush(file));
      case _IOService.fileReadByte:
        return _response(_BosFiles.readByte(file));
      case _IOService.fileWriteByte:
        return _response(_BosFiles.writeByte(file, data[1] as int));
      case _IOService.fileRead:
        final Object bytes = _BosFiles.read(file, data[1] as int);
        return bytes is Uint8List ? <Object?>[_successResponse, bytes] : _response(bytes);
      case _IOService.fileReadInto:
        final int length = data[1] as int;
        final Uint8List buffer = Uint8List(length);
        final Object read = _BosFiles.readInto(file, buffer, 0, length);
        if (read is int) {
          return <Object?>[_successResponse, read, read == length ? buffer : Uint8List.sublistView(buffer, 0, read)];
        }
        return _response(read);
      case _IOService.fileWriteFrom:
        final Object? written = _BosFiles.writeFrom(
          file,
          data[1] as List<int>,
          data[2] as int,
          data[3] as int,
        );
        return written == null ? true : _response(written);
      case _IOService.fileLock:
        return _response(_BosFiles.lock(file, data[1] as int, data[2] as int, data[3] as int));
    }
    throw UnsupportedError('_IOService request $request');
  }

  /// Directory::ListNext の答え（種類とパスの組を並べる。VM と同じく、一度に何件かまとめて返す）
  static Object? _listNext(int id) {
    final _BosDirectoryListing? listing = _BosDirectoryListing.lookup(id);
    if (listing == null) {
      return <Object?>[_AsyncDirectoryLister.listDone, null];
    }
    const int batch = 128;
    final List<Object?> result = <Object?>[];
    while (result.length < batch * 2) {
      final (int type, Object? value) = listing.next();
      if (type == _AsyncDirectoryLister.listDone) {
        result
          ..add(type)
          ..add(null);
        break;
      }
      if (type == _AsyncDirectoryLister.listError) {
        final OSError error = value! as OSError;
        result
          ..add(type)
          ..add(<Object?>[
            _AsyncDirectoryLister.listError,
            listing.currentPath,
            <Object?>[_osErrorResponse, error.errorCode, error.message],
          ]);
        continue;
      }
      result
        ..add(type)
        ..add(utf8.encode(value! as String));
    }
    return result;
  }
}
