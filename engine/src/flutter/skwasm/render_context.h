// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#ifndef FLUTTER_SKWASM_RENDER_CONTEXT_H_
#define FLUTTER_SKWASM_RENDER_CONTEXT_H_

#include <cstddef>
#include <memory>

#include "flutter/display_list/display_list.h"
#include "flutter/display_list/image/dl_image.h"
#include "flutter/skwasm/helpers.h"

namespace Skwasm {
class RenderContext {
 public:
  static std::unique_ptr<RenderContext> Make();

  virtual ~RenderContext() = default;

  // 描画先を透明で塗りつぶす。
  virtual void Clear() = 0;
  // 描画先に display_list を重ねて描く（塗りつぶさない）。
  virtual void RenderPicture(
      const sk_sp<flutter::DisplayList> display_list) = 0;
  // image を RGBA 8888 で out_pixels（行のバイト数は幅 * 4）に書き出す。
  virtual bool RasterizeImage(flutter::DlImage* image,
                              ImageByteFormat format,
                              void* out_pixels) = 0;
  virtual void Resize(int width, int height) = 0;
  virtual void SetResourceCacheLimit(int bytes) = 0;

  // 描画先のピクセル列。大きさが 0 のときは nullptr。
  virtual void* GetPixels() = 0;
  virtual size_t GetRowBytes() = 0;
};
}  // namespace Skwasm

#endif  // FLUTTER_SKWASM_RENDER_CONTEXT_H_
