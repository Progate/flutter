// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// ファイル・ディレクトリ・リンクの操作を libc で行う。
//
// 手本は Dart VM の runtime/bin の Linux 版（file_linux.cc・directory_linux.cc・file.cc・directory.cc）で、
// 同じ syscall を同じ順に呼び、同じ値（成功の値か OSError）を返す。VM のネイティブの関数 1 つにつき、
// ここの関数 1 つ（`_BosFiles.<VM の名前>`）を置き、同期版（io_patch.dart の @patch）と非同期版
// （io_service.dart の `_IOService._dispatch`）の両方から呼ぶ。

part of "io_patch.dart";

// VM の File::Type（FileSystemEntityType._typeList の並び）
const int _bosTypeFile = 0;
const int _bosTypeDirectory = 1;
const int _bosTypeLink = 2;
const int _bosTypeSocket = 3;
const int _bosTypePipe = 4;
const int _bosTypeNotFound = 5;

// VM の File::FileOpenMode
const int _bosModeWrite = 1;
const int _bosModeTruncate = 1 << 2;
const int _bosModeWriteOnly = 1 << 3;

/// 開いたファイル（VM の `File`）。dart:io には番号（[id]）で渡す。
class _BosOpenFile {
  _BosOpenFile(this.fd, {this.ownsFd = true}) : id = _nextId++ {
    _table[id] = this;
  }

  static int _nextId = 1;
  static final Map<int, _BosOpenFile> _table = <int, _BosOpenFile>{};

  static _BosOpenFile? lookup(int id) => _table[id];

  final int id;
  int fd;

  /// 標準入出力（fd 0・1・2）は閉じても fd を残す（print やローダーの出力が続けて使う）。
  final bool ownsFd;

  bool get isClosed => fd < 0;

  void close() {
    if (fd >= 0 && ownsFd) {
      _bosClose(fd);
    }
    fd = -1;
    _table.remove(id);
  }

  /// 全部書くまで write(2) を繰り返す（VM の WriteFully）。書けなければ false で、errno はそのまま。
  bool writeFully(List<int> buffer, int start, int end) {
    const int chunkSize = 64 * 1024;
    int remaining = end - start;
    if (remaining <= 0) {
      return true;
    }
    final ffi.Pointer<ffi.Uint8> chunk = _bosAllocate(remaining < chunkSize ? remaining : chunkSize);
    try {
      int position = start;
      while (position < end) {
        final int count = end - position < chunkSize ? end - position : chunkSize;
        _bosCopyIn(chunk, buffer, position, position + count);
        int written = 0;
        while (written < count) {
          final int result = _bosWrite(fd, chunk + written, count - written);
          if (result < 0) {
            if (_bosErrno() == _bosEINTR) {
              continue;
            }
            return false;
          }
          written += result;
        }
        position += count;
      }
      return true;
    } finally {
      _bosRelease(chunk);
    }
  }

  /// [length] バイトまで読む（read(2) 1 回。VM の File::Read）。読めなければ null で、errno はそのまま。
  Uint8List? read(int length) {
    final ffi.Pointer<ffi.Uint8> buffer = _bosAllocate(length);
    try {
      int result;
      do {
        result = _bosRead(fd, buffer, length);
      } while (result < 0 && _bosErrno() == _bosEINTR);
      if (result < 0) {
        return null;
      }
      return _bosBytes(buffer, result);
    } finally {
      _bosRelease(buffer);
    }
  }
}

/// VM の runtime/bin のファイルの操作。どれも成功の値か [OSError]（あるいは [ArgumentError]）を返す。
abstract final class _BosFiles {
  static Object _nulError() => OSError('Invalid argument', _bosEINVAL);

  /// File::GetType
  static int typeOf(ffi.Pointer<ffi.Uint8> path, bool followLinks) {
    final _BosStat? stat = _BosStat.ofPath(path, followLinks: followLinks);
    if (stat == null) {
      return _bosTypeNotFound;
    }
    if (stat.isDirectory) return _bosTypeDirectory;
    if (stat.isFile) return _bosTypeFile;
    if (stat.isLink) return _bosTypeLink;
    if (stat.isSocket) return _bosTypeSocket;
    if (stat.isPipe) return _bosTypePipe;
    return _bosTypeNotFound;
  }

  /// errno を種類に合わせる（file_linux.cc の SetErrno）。
  static OSError _typeError(int type) => _bosOSError(
    type == _bosTypeDirectory
        ? _bosEISDIR
        : type == _bosTypeNotFound
        ? _bosENOENT
        : _bosEINVAL,
  );

  static bool _isFileLike(int type) => type == _bosTypeFile || type == _bosTypeSocket || type == _bosTypePipe;

  /// File_GetType（同期版も非同期版も種類の番号を返す）
  static Object getType(Uint8List rawPath, bool followLinks) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(rawPath, (path) => typeOf(path, followLinks));
  }

  /// File_Exists
  static Object exists(Uint8List rawPath) {
    if (_bosHasNul(rawPath)) return false;
    return _bosWithPath(rawPath, (path) {
      final _BosStat? stat = _BosStat.ofPath(path);
      // ディレクトリとリンク以外はみな Dart のファイル
      return stat != null && !stat.isDirectory && !stat.isLink;
    });
  }

  static int _open(ffi.Pointer<ffi.Uint8> path, int flags, int mode) {
    final ffi.Pointer<ffi.Uint32> varargs = (_bosScratch + 192).cast<ffi.Uint32>();
    int fd;
    do {
      varargs.value = mode;
      fd = _bosOpen(path, flags, varargs);
    } while (fd < 0 && _bosErrno() == _bosEINTR);
    return fd;
  }

  /// File_Create
  static Object create(Uint8List rawPath, bool exclusive) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(rawPath, (path) {
      final int fd = _open(path, _bosORdonly | _bosOCreat | _bosOCloexec | (exclusive ? _bosOExcl : 0), 0x1b6);
      if (fd < 0) {
        return _bosOSError();
      }
      int error = 0;
      final _BosStat? stat = _BosStat.ofFd(fd);
      if (stat != null && stat.isDirectory) {
        error = _bosEISDIR;
      } else if (stat != null && stat.isLink) {
        error = _bosENOENT;
      }
      _bosClose(fd);
      return error == 0 ? true : _bosOSError(error);
    });
  }

  /// File_Open（VM の File::Open。開けたら番号を返す）
  static Object open(Uint8List rawPath, int dartMode) {
    if (_bosHasNul(rawPath)) return _nulError();
    // DartModeToFileMode: read・write・append・writeOnly・writeOnlyAppend
    final int mode = switch (dartMode) {
      1 => _bosModeWrite | _bosModeTruncate,
      2 => _bosModeWrite,
      3 => _bosModeWriteOnly | _bosModeTruncate,
      4 => _bosModeWriteOnly,
      _ => 0,
    };
    return _bosWithPath(rawPath, (path) {
      final _BosStat? stat = _BosStat.ofPath(path);
      if (stat != null && !stat.isFile && !stat.isCharacterDevice && !stat.isPipe) {
        return _bosOSError(stat.isDirectory ? _bosEISDIR : _bosENOENT);
      }
      int flags = _bosORdonly;
      if ((mode & _bosModeWrite) != 0) {
        flags = _bosORdwr | _bosOCreat;
      }
      if ((mode & _bosModeWriteOnly) != 0) {
        flags = _bosOWronly | _bosOCreat;
      }
      if ((mode & _bosModeTruncate) != 0) {
        flags |= _bosOTrunc;
      }
      flags |= _bosOCloexec;
      final int fd = _open(path, flags, 0x1b6);
      if (fd < 0) {
        return _bosOSError();
      }
      if ((mode & (_bosModeWrite | _bosModeWriteOnly)) != 0 && (mode & _bosModeTruncate) == 0) {
        if (_bosLseek(fd, 0, _bosSeekEnd) < 0) {
          final OSError error = _bosOSError();
          _bosClose(fd);
          return error;
        }
      }
      return _BosOpenFile(fd).id;
    });
  }

  /// File_OpenStdio
  static int openStdio(int fd) => _BosOpenFile(fd, ownsFd: false).id;

  /// File_Delete
  static Object delete(Uint8List rawPath) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(rawPath, (path) {
      final int type = typeOf(path, true);
      if (_isFileLike(type)) {
        return _bosUnlink(path) == 0 ? true : _bosOSError();
      }
      return _typeError(type);
    });
  }

  /// File_DeleteLink
  static Object deleteLink(Uint8List rawPath) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(rawPath, (path) {
      final int type = typeOf(path, false);
      if (type != _bosTypeLink) {
        return _typeError(type);
      }
      return _bosUnlink(path) == 0 ? true : _bosOSError();
    });
  }

  /// File_Rename
  static Object rename(Uint8List rawPath, String newPath) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(rawPath, (path) {
      final int type = typeOf(path, true);
      if (!_isFileLike(type)) {
        return _typeError(type);
      }
      return _bosWithString(newPath, (target) => _bosRename(path, target) == 0 ? true : _bosOSError());
    });
  }

  /// File_RenameLink
  static Object renameLink(Uint8List rawPath, String newPath) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(rawPath, (path) {
      final int type = typeOf(path, false);
      if (type != _bosTypeLink) {
        return _typeError(type);
      }
      return _bosWithString(newPath, (target) => _bosRename(path, target) == 0 ? true : _bosOSError());
    });
  }

  /// File_Copy（read(2)・write(2) で写す。VM は先に FICLONE・sendfile を試すが、結果は同じ）
  static Object copy(Uint8List rawPath, String newPath) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(rawPath, (path) {
      final int type = typeOf(path, true);
      if (!_isFileLike(type)) {
        return _typeError(type);
      }
      final _BosStat? stat = _BosStat.ofPath(path);
      if (stat == null) {
        return _bosOSError();
      }
      final int from = _open(path, _bosORdonly | _bosOCloexec, 0);
      if (from < 0) {
        return _bosOSError();
      }
      return _bosWithString(newPath, (target) {
        final int to = _open(target, _bosOWronly | _bosOTrunc | _bosOCreat | _bosOCloexec, stat.mode & 0xfff);
        if (to < 0) {
          final OSError error = _bosOSError();
          _bosClose(from);
          return error;
        }
        const int chunkSize = 64 * 1024;
        final ffi.Pointer<ffi.Uint8> buffer = _bosAllocate(chunkSize);
        int error = 0;
        try {
          while (true) {
            final int count = _bosRead(from, buffer, chunkSize);
            if (count < 0) {
              if (_bosErrno() == _bosEINTR) continue;
              error = _bosErrno();
              break;
            }
            if (count == 0) {
              break;
            }
            int written = 0;
            while (written < count) {
              final int result = _bosWrite(to, buffer + written, count - written);
              if (result < 0) {
                if (_bosErrno() == _bosEINTR) continue;
                error = _bosErrno();
                break;
              }
              written += result;
            }
            if (error != 0) {
              break;
            }
          }
        } finally {
          _bosRelease(buffer);
        }
        _bosClose(from);
        _bosClose(to);
        if (error != 0) {
          _bosUnlink(target);
          return _bosOSError(error);
        }
        return true;
      });
    });
  }

  /// file_linux.cc の StatHelper（ディレクトリは EISDIR）
  static Object _statFile(Uint8List rawPath, Object Function(_BosStat stat) body) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(rawPath, (path) {
      final _BosStat? stat = _BosStat.ofPath(path);
      if (stat == null) {
        return _bosOSError();
      }
      if (stat.isDirectory) {
        return _bosOSError(_bosEISDIR);
      }
      return body(stat);
    });
  }

  /// File_LengthFromPath
  static Object lengthFromPath(Uint8List rawPath) => _statFile(rawPath, (stat) => stat.size);

  /// File_LastModified（マイクロ秒）
  static Object lastModified(Uint8List rawPath) => _statFile(rawPath, (stat) => stat.modified);

  /// File_LastAccessed（マイクロ秒）
  static Object lastAccessed(Uint8List rawPath) => _statFile(rawPath, (stat) => stat.accessed);

  static Object _setTimes(Uint8List rawPath, int micros, {required bool modified}) => _statFile(rawPath, (stat) {
    return _bosWithPath(rawPath, (path) {
      final ffi.Pointer<ffi.Uint8> times = _bosScratch + 128;
      _bosStoreTimespec(times, 0, modified ? stat.accessed : micros);
      _bosStoreTimespec(times, 16, modified ? micros : stat.modified);
      return _bosUtimensat(_bosAtFdcwd, path, times, 0) == 0 ? true : _bosOSError();
    });
  });

  /// File_SetLastModified（マイクロ秒）
  static Object setLastModified(Uint8List rawPath, int micros) => _setTimes(rawPath, micros, modified: true);

  /// File_SetLastAccessed（マイクロ秒）
  static Object setLastAccessed(Uint8List rawPath, int micros) => _setTimes(rawPath, micros, modified: false);

  /// File_CreateLink
  static Object createLink(Uint8List rawPath, String target) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(
      rawPath,
      (path) => _bosWithString(target, (targetPath) => _bosSymlink(targetPath, path) == 0 ? true : _bosOSError()),
    );
  }

  /// File_LinkTarget
  static Object linkTarget(Uint8List rawPath) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(rawPath, (path) {
      final _BosStat? stat = _BosStat.ofPath(path, followLinks: false);
      if (stat == null) {
        return _bosOSError();
      }
      if (!stat.isLink) {
        return _bosOSError(_bosENOENT);
      }
      return _readlink(path) ?? _bosOSError();
    });
  }

  static String? _readlink(ffi.Pointer<ffi.Uint8> path) {
    const int size = 4097;
    final ffi.Pointer<ffi.Uint8> buffer = _bosAllocate(size);
    try {
      final int length = _bosReadlink(path, buffer, size);
      if (length <= 0) {
        return null;
      }
      return utf8.decode(_bosBytes(buffer, length), allowMalformed: true);
    } finally {
      _bosRelease(buffer);
    }
  }

  /// readlink(2) で読む（`/proc/self/exe` など）。
  static String? readLink(String path) => _bosWithString(path, _readlink);

  /// File_ResolveSymbolicLinks（realpath(3)）
  static Object resolveSymbolicLinks(Uint8List rawPath) {
    if (_bosHasNul(rawPath)) return _nulError();
    return _bosWithPath(rawPath, (path) {
      final ffi.Pointer<ffi.Uint8> resolved = _bosAllocate(4097);
      try {
        return _bosRealpath(path, resolved) == ffi.nullptr ? _bosOSError() : _bosCString(resolved);
      } finally {
        _bosRelease(resolved);
      }
    });
  }

  /// File_Stat（type・changed・modified・accessed・mode・size）
  static Object stat(String path) => _bosWithString(path, (pointer) {
    final _BosStat? stat = _BosStat.ofPath(pointer);
    if (stat == null) {
      return _bosOSError();
    }
    final int type = stat.isFile
        ? _bosTypeFile
        : stat.isDirectory
        ? _bosTypeDirectory
        : stat.isLink
        ? _bosTypeLink
        : stat.isSocket
        ? _bosTypeSocket
        : stat.isPipe
        ? _bosTypePipe
        : _bosTypeNotFound;
    if (type == _bosTypeNotFound) {
      return _bosOSError(_bosENOENT);
    }
    return Int64List(6)
      ..[0] = type
      ..[1] = stat.changed
      ..[2] = stat.modified
      ..[3] = stat.accessed
      ..[4] = stat.mode
      ..[5] = stat.size;
  });

  /// File_AreIdentical
  static Object identical(String path1, String path2) {
    final _BosStat? first = _bosWithString(path1, (path) => _BosStat.ofPath(path, followLinks: false));
    if (first == null) {
      return _bosOSError();
    }
    final _BosStat? second = _bosWithString(path2, (path) => _BosStat.ofPath(path, followLinks: false));
    if (second == null) {
      return _bosOSError();
    }
    return first.ino == second.ino && first.dev == second.dev;
  }

  /// File_GetStdioHandleType
  static Object stdioHandleType(int fd) {
    final _BosStat? stat = _BosStat.ofFd(fd);
    if (stat == null) {
      return _bosOSError();
    }
    if (stat.isCharacterDevice) return _stdioHandleTypeTerminal;
    if (stat.isPipe) return _stdioHandleTypePipe;
    if (stat.isSocket) return _stdioHandleTypeSocket;
    if (stat.isFile) return _stdioHandleTypeFile;
    return _stdioHandleTypeOther;
  }

  // ---- 開いたファイルの操作（RandomAccessFile） ----

  /// File_ReadByte（終わりは -1）
  static Object readByte(_BosOpenFile file) {
    final Uint8List? bytes = file.read(1);
    if (bytes == null) {
      return _bosOSError();
    }
    return bytes.isEmpty ? -1 : bytes[0];
  }

  /// File_Read
  static Object read(_BosOpenFile file, int length) {
    if (length < 0) {
      return OSError('Invalid argument', OSError.noErrorCode);
    }
    return file.read(length) ?? _bosOSError();
  }

  /// File_ReadInto
  static Object readInto(_BosOpenFile file, List<int> buffer, int start, int end) {
    final Uint8List? bytes = file.read(end - start);
    if (bytes == null) {
      return _bosOSError();
    }
    buffer.setRange(start, start + bytes.length, bytes);
    return bytes.length;
  }

  /// File_WriteByte
  static Object writeByte(_BosOpenFile file, int value) =>
      file.writeFully(<int>[value & 0xff], 0, 1) ? 1 : _bosOSError();

  /// File_WriteFrom
  static Object? writeFrom(_BosOpenFile file, List<int> buffer, int start, int end) =>
      file.writeFully(buffer, start, end) ? null : _bosOSError();

  /// File_Position
  static Object position(_BosOpenFile file) {
    final int result = _bosLseek(file.fd, 0, _bosSeekCur);
    return result < 0 ? _bosOSError() : result;
  }

  /// File_SetPosition
  static Object setPosition(_BosOpenFile file, int position) =>
      _bosLseek(file.fd, position, _bosSeekSet) >= 0 ? true : _bosOSError();

  /// File_Truncate
  static Object truncate(_BosOpenFile file, int length) => _bosFtruncate(file.fd, length) == 0 ? true : _bosOSError();

  /// File_Length
  static Object length(_BosOpenFile file) {
    final _BosStat? stat = _BosStat.ofFd(file.fd);
    return stat == null ? _bosOSError() : stat.size;
  }

  /// File_Flush
  static Object flush(_BosOpenFile file) => _bosFsync(file.fd) != -1 ? true : _bosOSError();

  /// File_Lock（fcntl(2) の F_SETLK・F_SETLKW）
  static Object lock(_BosOpenFile file, int lock, int start, int end) {
    final int type = switch (lock) {
      0 => _bosFUnlck,
      1 || 3 => _bosFRdlck,
      2 || 4 => _bosFWrlck,
      _ => -1,
    };
    if (type < 0) {
      return _bosOSError(_bosEINVAL);
    }
    // struct flock: short l_type, short l_whence, off_t l_start, off_t l_len, pid_t l_pid
    final ffi.Pointer<ffi.Uint8> flock = _bosScratch + 128;
    (flock).cast<ffi.Int16>().value = type;
    (flock + 2).cast<ffi.Int16>().value = _bosSeekSet;
    (flock + 8).cast<ffi.Int64>().value = start;
    (flock + 16).cast<ffi.Int64>().value = end == -1 ? 0 : end - start;
    (flock + 24).cast<ffi.Int32>().value = 0;
    final ffi.Pointer<ffi.Uint32> varargs = (_bosScratch + 192).cast<ffi.Uint32>();
    final int command = lock == 3 || lock == 4 ? _bosFSetlkw : _bosFSetlk;
    int result;
    do {
      varargs.value = flock.address;
      result = _bosFcntl(file.fd, command, varargs);
    } while (result == -1 && _bosErrno() == _bosEINTR);
    return result != -1 ? true : _bosOSError();
  }
}

/// VM の runtime/bin のディレクトリの操作。
abstract final class _BosDirectories {
  static const int _exists = 1;
  static const int _doesNotExist = 0;

  /// Directory_Exists（1・0、分からなければ OSError）
  static Object exists(Uint8List rawPath) {
    if (_bosHasNul(rawPath)) return _doesNotExist;
    return _bosWithPath(rawPath, (path) {
      final _BosStat? stat = _BosStat.ofPath(path);
      if (stat != null) {
        return stat.isDirectory ? _exists : _doesNotExist;
      }
      final int error = _bosErrno();
      if (error == _bosEACCES ||
          error == _bosEBADF ||
          error == _bosEFAULT ||
          error == _bosENOMEM ||
          error == _bosEOVERFLOW) {
        return _bosOSError(error);
      }
      return _doesNotExist;
    });
  }

  /// Directory_Create（在るディレクトリは成功）
  static Object create(Uint8List rawPath) {
    if (_bosHasNul(rawPath)) return _BosFiles._nulError();
    return _bosWithPath(rawPath, (path) {
      if (_bosMkdir(path, 0x1ff) == 0) {
        return true;
      }
      final int error = _bosErrno();
      if (error == _bosEEXIST) {
        final _BosStat? stat = _BosStat.ofPath(path);
        if (stat != null && stat.isDirectory) {
          return true;
        }
        return _bosOSError(stat == null ? _bosErrno() : _bosENOTDIR);
      }
      return _bosOSError(error);
    });
  }

  /// Directory_Current（getcwd(3)）
  static Object current() {
    int size = 4096;
    while (true) {
      final ffi.Pointer<ffi.Uint8> buffer = _bosAllocate(size);
      try {
        if (_bosGetcwd(buffer, size) != ffi.nullptr) {
          return _bosCString(buffer);
        }
        if (_bosErrno() != _bosERANGE) {
          return _bosOSError();
        }
      } finally {
        _bosRelease(buffer);
      }
      size *= 2;
    }
  }

  /// Directory_SetCurrent（chdir(2)）
  static Object setCurrent(Uint8List rawPath) {
    if (_bosHasNul(rawPath)) return _BosFiles._nulError();
    return _bosWithPath(rawPath, (path) => _bosChdir(path) == 0 ? true : _bosOSError());
  }

  /// Directory_SystemTemp（$TMPDIR・$TMP・/tmp。末尾の / は取る）
  static String systemTemp() {
    String temp = _bosGetenvString('TMPDIR') ?? _bosGetenvString('TMP') ?? '/tmp';
    if (temp.length > 1 && temp.endsWith('/')) {
      temp = temp.substring(0, temp.length - 1);
    }
    return temp;
  }

  /// Directory_CreateTemp（接頭辞に A〜Z を 6 つ足して mkdir(2)。0700）
  static Object createTemp(Uint8List rawPrefix) {
    if (_bosHasNul(rawPrefix)) return _BosFiles._nulError();
    final String prefix = _bosPathString(rawPrefix);
    while (true) {
      final Uint8List random = _bosRandomBytes(6);
      final String name = prefix + String.fromCharCodes(random.map((int byte) => 0x41 + byte % 26));
      final int result = _bosWithString(name, (path) => _bosMkdir(path, 0x1c0));
      if (result == 0) {
        return name;
      }
      if (_bosErrno() != _bosEEXIST) {
        return _bosOSError();
      }
    }
  }

  /// Directory_Delete
  static Object delete(Uint8List rawPath, bool recursive) {
    if (_bosHasNul(rawPath)) return _BosFiles._nulError();
    return _bosWithPath(rawPath, (path) {
      if (!recursive) {
        if (_BosFiles.typeOf(path, false) == _bosTypeLink && _BosFiles.typeOf(path, true) == _bosTypeDirectory) {
          return _bosUnlink(path) == 0 ? true : _bosOSError();
        }
        return _bosRmdir(path) == 0 ? true : _bosOSError();
      }
      String name = _bosPathString(rawPath);
      return _deleteRecursively(name, failOnMissing: true) ? true : _bosOSError();
    });
  }

  /// directory_linux.cc の DeleteRecursively。失敗すれば false で、errno はそのまま。
  static bool _deleteRecursively(String path, {required bool failOnMissing}) {
    final ffi.Pointer<ffi.Uint8> nativePath = _bosString(path);
    try {
      final _BosStat? stat = _BosStat.ofPath(nativePath, followLinks: false);
      if (stat == null) {
        return !failOnMissing && _bosErrno() == _bosENOENT;
      }
      if (!stat.isDirectory) {
        return _bosUnlink(nativePath) == 0 || (!failOnMissing && _bosErrno() == _bosENOENT);
      }
      final ffi.Pointer<ffi.Void> directory = _bosOpendir(nativePath);
      if (directory == ffi.nullptr) {
        return !failOnMissing && _bosErrno() == _bosENOENT;
      }
      final String prefix = path.endsWith('/') ? path : '$path/';
      final List<String> names = <String>[];
      final List<int> types = <int>[];
      while (true) {
        _bosErrnoLocation().value = 0;
        final ffi.Pointer<ffi.Uint8> entry = _bosReaddir(directory);
        if (entry == ffi.nullptr) {
          final int error = _bosErrno();
          _bosClosedir(directory);
          if (error != 0) {
            _bosErrnoLocation().value = error;
            return false;
          }
          break;
        }
        final String name = _bosCString(entry + _bosDirentName);
        if (name == '.' || name == '..') {
          continue;
        }
        names.add(name);
        types.add(entry[_bosDirentType]);
      }
      for (int index = 0; index < names.length; index++) {
        final String child = '$prefix${names[index]}';
        int type = types[index];
        if (type == _bosDtUnknown) {
          final _BosStat? childStat = _bosWithString(child, (p) => _BosStat.ofPath(p, followLinks: false));
          if (childStat == null) {
            if (_bosErrno() == _bosENOENT) continue;
            return false;
          }
          type = childStat.isDirectory ? _bosDtDir : 0;
        }
        final bool ok = type == _bosDtDir
            ? _deleteRecursively(child, failOnMissing: false)
            : _bosWithString(child, (p) => _bosUnlink(p) == 0 || _bosErrno() == _bosENOENT);
        if (!ok) {
          return false;
        }
      }
      return _bosRmdir(nativePath) == 0 || (!failOnMissing && _bosErrno() == _bosENOENT);
    } finally {
      _bosRelease(nativePath);
    }
  }

  /// Directory_Rename
  static Object rename(Uint8List rawPath, String newPath) {
    final Object exists = _BosDirectories.exists(rawPath);
    if (exists is OSError) {
      return exists;
    }
    if (exists != _exists) {
      return _bosOSError();
    }
    return _bosWithPath(
      rawPath,
      (path) => _bosWithString(newPath, (target) => _bosRename(path, target) == 0 ? true : _bosOSError()),
    );
  }
}

/// ディレクトリの一覧（VM の DirectoryListing）。深さ優先で、ディレクトリを返したらすぐその中へ入る。
class _BosDirectoryListing {
  _BosDirectoryListing(Uint8List rawPath, this.recursive, this.followLinks) : id = _nextId++ {
    // dart:io は末尾に / の付いたパスを渡す
    _stack.add(_BosListingLevel(_bosPathString(rawPath), null));
    _table[id] = this;
  }

  static int _nextId = 1;
  static final Map<int, _BosDirectoryListing> _table = <int, _BosDirectoryListing>{};

  static _BosDirectoryListing? lookup(int id) => _table[id];

  final int id;
  final bool recursive;
  final bool followLinks;
  final List<_BosListingLevel> _stack = <_BosListingLevel>[];

  /// 最後に返したもののパス（エラーの文に使う）
  String currentPath = '';

  bool get isDone => _stack.isEmpty;

  /// 次の 1 つ。`(種類, パス)` か、エラーなら `(listError, OSError)`、終わりは `(listDone, null)`。
  (int, Object?) next() {
    while (_stack.isNotEmpty) {
      final _BosListingLevel level = _stack.last;
      final (int type, String? path, _BosLinkList? link) = level.next(followLinks);
      switch (type) {
        case _AsyncDirectoryLister.listDone:
          _stack.removeLast().close();
          continue;
        case _AsyncDirectoryLister.listError:
          currentPath = path ?? level.path;
          return (_AsyncDirectoryLister.listError, _bosOSError());
        case _AsyncDirectoryLister.listDirectory:
          currentPath = path!;
          if (recursive) {
            _stack.add(_BosListingLevel('$path/', link ?? level.link));
          }
          return (type, path);
        default:
          currentPath = path!;
          return (type, path);
      }
    }
    return (_AsyncDirectoryLister.listDone, null);
  }

  void close() {
    for (final _BosListingLevel level in _stack) {
      level.close();
    }
    _stack.clear();
    _table.remove(id);
  }
}

/// 辿ったシンボリックリンク（ループを見つけるため）
class _BosLinkList {
  _BosLinkList(this.dev, this.ino, this.next);

  final int dev;
  final int ino;
  final _BosLinkList? next;
}

/// 一覧の 1 段（1 つのディレクトリ）
class _BosListingLevel {
  _BosListingLevel(this.path, this.link);

  /// 末尾に / の付いたパス
  final String path;
  final _BosLinkList? link;
  ffi.Pointer<ffi.Void> _directory = ffi.nullptr;
  bool _done = false;

  /// directory_linux.cc の DirectoryListingEntry::Next
  (int, String?, _BosLinkList?) next(bool followLinks) {
    if (_done) {
      return (_AsyncDirectoryLister.listDone, null, null);
    }
    if (_directory == ffi.nullptr) {
      _directory = _bosWithString(path, _bosOpendir);
      if (_directory == ffi.nullptr) {
        _done = true;
        return (_AsyncDirectoryLister.listError, path, null);
      }
    }
    while (true) {
      _bosErrnoLocation().value = 0;
      final ffi.Pointer<ffi.Uint8> entry = _bosReaddir(_directory);
      if (entry == ffi.nullptr) {
        _done = true;
        return _bosErrno() != 0
            ? (_AsyncDirectoryLister.listError, path, null)
            : (_AsyncDirectoryLister.listDone, null, null);
      }
      final String name = _bosCString(entry + _bosDirentName);
      final int direntType = entry[_bosDirentType];
      final String child = '$path$name';
      if (direntType == _bosDtDir) {
        if (name == '.' || name == '..') continue;
        return (_AsyncDirectoryLister.listDirectory, child, null);
      }
      if (direntType == _bosDtLnk && !followLinks) {
        return (_AsyncDirectoryLister.listLink, child, null);
      }
      if (direntType != _bosDtLnk && direntType != _bosDtUnknown) {
        return (_AsyncDirectoryLister.listFile, child, null);
      }
      // 種類の分からないものとリンクは stat で見る
      final ffi.Pointer<ffi.Uint8> childPath = _bosString(child);
      try {
        _BosStat? stat = _BosStat.ofPath(childPath, followLinks: false);
        if (stat == null) {
          return (_AsyncDirectoryLister.listError, child, null);
        }
        if (followLinks && stat.isLink) {
          for (_BosLinkList? previous = link; previous != null; previous = previous.next) {
            if (previous.dev == stat.dev && previous.ino == stat.ino) {
              return (_AsyncDirectoryLister.listLink, child, null);
            }
          }
          final _BosLinkList current = _BosLinkList(stat.dev, stat.ino, link);
          stat = _BosStat.ofPath(childPath);
          if (stat == null || stat.format == 0) {
            return (_AsyncDirectoryLister.listLink, child, null);
          }
          if (stat.isDirectory) {
            if (name == '.' || name == '..') continue;
            return (_AsyncDirectoryLister.listDirectory, child, current);
          }
        }
        if (stat.isDirectory) {
          if (name == '.' || name == '..') continue;
          return (_AsyncDirectoryLister.listDirectory, child, null);
        }
        if (stat.isLink) {
          return (_AsyncDirectoryLister.listLink, child, null);
        }
        return (_AsyncDirectoryLister.listFile, child, null);
      } finally {
        _bosRelease(childPath);
      }
    }
  }

  void close() {
    if (_directory != ffi.nullptr) {
      _bosClosedir(_directory);
      _directory = ffi.nullptr;
    }
    _done = true;
  }
}

/// getrandom(2) の [count] バイト。
Uint8List _bosRandomBytes(int count) {
  final ffi.Pointer<ffi.Uint8> buffer = _bosAllocate(count);
  try {
    int filled = 0;
    while (filled < count) {
      final int result = _bosGetrandom(buffer + filled, count - filled, 0);
      if (result < 0) {
        if (_bosErrno() == _bosEINTR) continue;
        throw _bosOSError();
      }
      filled += result;
    }
    return _bosBytes(buffer, count);
  } finally {
    _bosRelease(buffer);
  }
}
