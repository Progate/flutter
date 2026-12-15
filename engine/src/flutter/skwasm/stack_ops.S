# Copyright 2013 The Flutter Authors. All rights reserved.
# Use of this source code is governed by a BSD-style license that can be
# found in the LICENSE file.
#
# Dart の raw_memory.dart が一時の構造体を置くための、C のスタック
# （__stack_pointer）の操作。C から __stack_pointer を書き換える手段が
# 無いので、ここだけ wasm のアセンブリで書く。

.globaltype __stack_pointer, i32

# 今のスタックポインターを返す。
.globl skwasm_stackSave
.type skwasm_stackSave,@function
skwasm_stackSave:
  .functype skwasm_stackSave () -> (i32)
  global.get __stack_pointer
  end_function

# skwasm_stackSave で取った値にスタックポインターを戻す。
.globl skwasm_stackRestore
.type skwasm_stackRestore,@function
skwasm_stackRestore:
  .functype skwasm_stackRestore (i32) -> ()
  local.get 0
  global.set __stack_pointer
  end_function

# スタックから size バイトを 16 バイト境界で取り、その先頭を返す。
.globl skwasm_stackAlloc
.type skwasm_stackAlloc,@function
skwasm_stackAlloc:
  .functype skwasm_stackAlloc (i32) -> (i32)
  .local i32
  global.get __stack_pointer
  local.get 0
  i32.sub
  i32.const -16
  i32.and
  local.tee 1
  global.set __stack_pointer
  local.get 1
  end_function
