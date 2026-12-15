// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#ifndef FLUTTER_SKWASM_EXPORT_H_
#define FLUTTER_SKWASM_EXPORT_H_

// 共有ライブラリ（libskwasm.so）から外へ出す関数の印。Dart の @Native から名前で引く
// ので、可視性を default にして、リンカーが消さないよう used を付ける。
#define SKWASM_EXPORT \
  extern "C" __attribute__((visibility("default"), used))

#endif  // FLUTTER_SKWASM_EXPORT_H_
