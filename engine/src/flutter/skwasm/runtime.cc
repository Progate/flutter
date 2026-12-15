// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// Dart の raw_memory.dart が使うメモリの関数。skwasm_stackSave・
// skwasm_stackRestore・skwasm_stackAlloc は stack_ops.S にある。

#include <pthread.h>

#include <cstdint>
#include <cstdlib>

#include "flutter/skwasm/export.h"

extern "C" void* skwasm_stackSave();

// 呼んだスレッドのスタックの残り（バイト）。スタックの範囲が分からないとき、
// または今のスタックポインターがその範囲に無いときは 0 を返す（呼ぶ側は
// 一時の領域をヒープに取る）。
SKWASM_EXPORT size_t skwasm_stackGetFree() {
  pthread_attr_t attr;
  if (pthread_getattr_np(pthread_self(), &attr) != 0) {
    return 0;
  }
  void* address = nullptr;
  size_t size = 0;
  int result = pthread_attr_getstack(&attr, &address, &size);
  pthread_attr_destroy(&attr);
  if (result != 0 || !address || size == 0) {
    return 0;
  }
  uintptr_t low = reinterpret_cast<uintptr_t>(address);
  uintptr_t high = low + size;
  uintptr_t current = reinterpret_cast<uintptr_t>(skwasm_stackSave());
  if (current <= low || current > high) {
    return 0;
  }
  return current - low;
}

SKWASM_EXPORT void* skwasm_malloc(size_t size) {
  return malloc(size);
}

SKWASM_EXPORT void skwasm_free(void* pointer) {
  free(pointer);
}
