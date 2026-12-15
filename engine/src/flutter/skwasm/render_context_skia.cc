// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#include "flutter/skwasm/render_context.h"

#include "flutter/display_list/image/dl_image_skia.h"
#include "flutter/display_list/skia/dl_sk_dispatcher.h"
#include "flutter/skwasm/export.h"
#include "third_party/skia/include/core/SkColorSpace.h"
#include "third_party/skia/include/core/SkImage.h"
#include "third_party/skia/include/core/SkSurface.h"

SKWASM_EXPORT bool skwasm_isWimp() {
  return false;
}

namespace {
// CPU で描く RenderContext。描画先は SkSurfaces::Raster の持つ
// RGBA 8888・premul・sRGB のピクセル列で、行のバイト数は幅 * 4。
class RasterRenderContext : public Skwasm::RenderContext {
 public:
  RasterRenderContext() = default;

  void Clear() override {
    if (!surface_) {
      return;
    }
    surface_->getCanvas()->drawColor(SK_ColorTRANSPARENT, SkBlendMode::kSrc);
  }

  void RenderPicture(const sk_sp<flutter::DisplayList> display_list) override {
    if (!surface_) {
      return;
    }
    auto canvas = surface_->getCanvas();
    auto dispatcher = flutter::DlSkCanvasDispatcher(canvas);
    dispatcher.save();
    dispatcher.drawDisplayList(display_list, 1.0f);
    dispatcher.restore();
  }

  bool RasterizeImage(flutter::DlImage* image,
                      Skwasm::ImageByteFormat format,
                      void* out_pixels) override {
    auto skia_image = image ? image->asSkiaImage() : nullptr;
    if (!skia_image || !skia_image->skia_image()) {
      return false;
    }
    SkAlphaType alpha_type =
        format == Skwasm::ImageByteFormat::rawStraightRgba
            ? SkAlphaType::kUnpremul_SkAlphaType
            : SkAlphaType::kPremul_SkAlphaType;
    SkImageInfo info = SkImageInfo::Make(
        image->width(), image->height(), SkColorType::kRGBA_8888_SkColorType,
        alpha_type, SkColorSpace::MakeSRGB());
    return skia_image->skia_image()->readPixels(nullptr, info, out_pixels,
                                                info.minRowBytes(), 0, 0);
  }

  void Resize(int width, int height) override {
    if (width_ == width && height_ == height) {
      return;
    }
    width_ = width;
    height_ = height;
    if (width <= 0 || height <= 0) {
      surface_ = nullptr;
      return;
    }
    surface_ = SkSurfaces::Raster(SkImageInfo::Make(
        width, height, SkColorType::kRGBA_8888_SkColorType,
        SkAlphaType::kPremul_SkAlphaType, SkColorSpace::MakeSRGB()));
    Clear();
  }

  // CPU で描くので GPU の資源の上限は無い。
  void SetResourceCacheLimit(int bytes) override {}

  void* GetPixels() override {
    SkPixmap pixmap;
    if (!surface_ || !surface_->peekPixels(&pixmap)) {
      return nullptr;
    }
    return pixmap.writable_addr();
  }

  size_t GetRowBytes() override {
    SkPixmap pixmap;
    if (!surface_ || !surface_->peekPixels(&pixmap)) {
      return 0;
    }
    return pixmap.rowBytes();
  }

 private:
  sk_sp<SkSurface> surface_;
  int width_ = 0;
  int height_ = 0;
};
}  // namespace

std::unique_ptr<Skwasm::RenderContext> Skwasm::RenderContext::Make() {
  return std::make_unique<RasterRenderContext>();
}
