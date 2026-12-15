// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#ifndef FLUTTER_SKWASM_SURFACE_H_
#define FLUTTER_SKWASM_SURFACE_H_

#include <cstddef>
#include <cstdint>
#include <memory>

#include "flutter/skwasm/export.h"
#include "flutter/skwasm/helpers.h"
#include "flutter/skwasm/render_context.h"
#include "third_party/skia/include/core/SkData.h"

namespace flutter {
class DisplayList;
class DlImage;
}  // namespace flutter

namespace Skwasm {

// 描画先。呼ばれたスレッドでそのまま処理する（ワーカーへの受け渡しは無い）。
// 描いた結果は RenderContext の持つピクセル列（RGBA 8888・premul）に残り、
// 先頭のポインター・幅・高さ・行のバイト数で外から読める。
class Surface {
 public:
  Surface();

  // Resizing
  bool SetSize(int width, int height);

  // Rendering
  bool RenderPictures(flutter::DisplayList** pictures, int count);

  // Image Rasterization
  sk_sp<SkData> RasterizeImage(flutter::DlImage* image, ImageByteFormat format);

  // Pixels
  void* GetPixels() { return render_context_->GetPixels(); }
  int GetWidth() { return width_; }
  int GetHeight() { return height_; }
  size_t GetRowBytes() { return render_context_->GetRowBytes(); }

  // Other
  void SetResourceCacheLimit(int bytes);

 private:
  int width_ = 0;
  int height_ = 0;
  std::unique_ptr<RenderContext> render_context_;
};
}  // namespace Skwasm

#endif  // FLUTTER_SKWASM_SURFACE_H_
