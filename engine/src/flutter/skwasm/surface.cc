// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#include "flutter/skwasm/surface.h"

#include "flutter/display_list/display_list.h"
#include "flutter/display_list/image/dl_image.h"
#include "flutter/skwasm/live_objects.h"
#include "third_party/skia/include/core/SkColorSpace.h"
#include "third_party/skia/include/core/SkPixmap.h"
#include "third_party/skia/include/core/SkStream.h"
#include "third_party/skia/include/encode/SkPngEncoder.h"

// This file implements the C++ side of the Skwasm Surface API.
//
// すべての処理は呼ばれたスレッドで同期に行う。描いた結果は Surface の持つ
// ピクセル列に残り、surface_getPixels などで読める。完了は戻り値で返す。

Skwasm::Surface::Surface() : render_context_(RenderContext::Make()) {}

// Resizing

bool Skwasm::Surface::SetSize(int width, int height) {
  if (width < 0 || height < 0) {
    return false;
  }
  width_ = width;
  height_ = height;
  render_context_->Resize(width, height);
  return true;
}

// Rendering

bool Skwasm::Surface::RenderPictures(flutter::DisplayList** pictures,
                                     int count) {
  if (!render_context_->GetPixels()) {
    return false;
  }
  // 1 枚の描画先に、透明で塗ってから順に重ねて描く。
  render_context_->Clear();
  for (int i = 0; i < count; i++) {
    render_context_->RenderPicture(sk_ref_sp(pictures[i]));
  }
  return true;
}

// Image Rasterization

sk_sp<SkData> Skwasm::Surface::RasterizeImage(flutter::DlImage* image,
                                              Skwasm::ImageByteFormat format) {
  if (!image) {
    return nullptr;
  }
  bool png = format == Skwasm::ImageByteFormat::png;
  // PNG はまっすぐなアルファで書き出す。
  Skwasm::ImageByteFormat raw_format =
      png ? Skwasm::ImageByteFormat::rawStraightRgba : format;
  size_t bytes_per_row = 4 * image->width();
  sk_sp<SkData> data =
      SkData::MakeUninitialized(bytes_per_row * image->height());
  if (!render_context_->RasterizeImage(image, raw_format,
                                       data->writable_data())) {
    return nullptr;
  }
  if (!png) {
    return data;
  }
  SkPixmap pixmap(SkImageInfo::Make(image->width(), image->height(),
                                    SkColorType::kRGBA_8888_SkColorType,
                                    SkAlphaType::kUnpremul_SkAlphaType,
                                    SkColorSpace::MakeSRGB()),
                  data->data(), bytes_per_row);
  SkDynamicMemoryWStream stream;
  if (!SkPngEncoder::Encode(&stream, pixmap, {})) {
    return nullptr;
  }
  return stream.detachAsData();
}

// Other

void Skwasm::Surface::SetResourceCacheLimit(int bytes) {
  render_context_->SetResourceCacheLimit(bytes);
}

// C-style API

SKWASM_EXPORT Skwasm::Surface* surface_create() {
  Skwasm::live_surface_count++;
  return new Skwasm::Surface();
}

SKWASM_EXPORT void surface_destroy(Skwasm::Surface* surface) {
  Skwasm::live_surface_count--;
  delete surface;
}

// 大きさを変える。成功すれば true。
SKWASM_EXPORT bool surface_setSize(Skwasm::Surface* surface,
                                   int width,
                                   int height) {
  return surface->SetSize(width, height);
}

SKWASM_EXPORT void surface_setResourceCacheLimitBytes(Skwasm::Surface* surface,
                                                      int bytes) {
  surface->SetResourceCacheLimit(bytes);
}

// pictures を順に重ねて描き、結果をピクセル列に残す。描けたら true
// （大きさが 0 のときは false）。
SKWASM_EXPORT bool surface_renderPictures(Skwasm::Surface* surface,
                                          flutter::DisplayList** pictures,
                                          int count) {
  return surface->RenderPictures(pictures, count);
}

// image を format で書き出した SkData を返す（失敗すれば nullptr）。
// 受け取った側が skData_dispose で手放す。
SKWASM_EXPORT SkData* surface_rasterizeImage(Skwasm::Surface* surface,
                                             flutter::DlImage* image,
                                             Skwasm::ImageByteFormat format) {
  sk_sp<SkData> data = surface->RasterizeImage(image, format);
  if (!data) {
    return nullptr;
  }
  Skwasm::live_data_count++;
  return data.release();
}

// 描画先のピクセル列（RGBA 8888・premul・sRGB）の先頭。大きさが 0 なら nullptr。
SKWASM_EXPORT void* surface_getPixels(Skwasm::Surface* surface) {
  return surface->GetPixels();
}

SKWASM_EXPORT int surface_getWidth(Skwasm::Surface* surface) {
  return surface->GetWidth();
}

SKWASM_EXPORT int surface_getHeight(Skwasm::Surface* surface) {
  return surface->GetHeight();
}

SKWASM_EXPORT size_t surface_getRowBytes(Skwasm::Surface* surface) {
  return surface->GetRowBytes();
}

SKWASM_EXPORT bool skwasm_isMultiThreaded() {
  return false;
}
