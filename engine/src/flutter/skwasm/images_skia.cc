// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#include "flutter/skwasm/images.h"

#include "flutter/display_list/geometry/dl_geometry_conversions.h"
#include "flutter/display_list/image/dl_image_skia.h"
#include "flutter/display_list/skia/dl_sk_conversions.h"
#include "flutter/display_list/skia/dl_sk_dispatcher.h"
#include "third_party/skia/include/codec/SkBmpDecoder.h"
#include "third_party/skia/include/codec/SkCodec.h"
#include "third_party/skia/include/codec/SkGifDecoder.h"
#include "third_party/skia/include/codec/SkIcoDecoder.h"
#include "third_party/skia/include/codec/SkJpegDecoder.h"
#include "third_party/skia/include/codec/SkPngDecoder.h"
#include "third_party/skia/include/codec/SkWbmpDecoder.h"
#include "third_party/skia/include/codec/SkWebpDecoder.h"
#include "third_party/skia/include/core/SkColorSpace.h"
#include "third_party/skia/include/core/SkData.h"
#include "third_party/skia/include/core/SkImage.h"
#include "third_party/skia/include/core/SkImageInfo.h"
#include "third_party/skia/include/core/SkPicture.h"
#include "third_party/skia/include/core/SkPictureRecorder.h"

namespace {

SkColorType ColorTypeForPixelFormat(Skwasm::PixelFormat format) {
  switch (format) {
    case Skwasm::PixelFormat::rgba8888:
      return SkColorType::kRGBA_8888_SkColorType;
    case Skwasm::PixelFormat::bgra8888:
      return SkColorType::kBGRA_8888_SkColorType;
    case Skwasm::PixelFormat::rgbaFloat32:
      return SkColorType::kRGBA_F32_SkColorType;
  }
}

SkAlphaType AlphaTypeForPixelFormat(Skwasm::PixelFormat format) {
  switch (format) {
    case Skwasm::PixelFormat::rgba8888:
    case Skwasm::PixelFormat::bgra8888:
      return SkAlphaType::kPremul_SkAlphaType;
    case Skwasm::PixelFormat::rgbaFloat32:
      return SkAlphaType::kUnpremul_SkAlphaType;
  }
}

// Flutter の Skia は SK_DISABLE_LEGACY_INIT_DECODERS で組むので、
// デコーダーを自分で選ぶ。
std::unique_ptr<SkCodec> CodecForEncodedData(sk_sp<SkData> data) {
  const void* bytes = data->data();
  size_t size = data->size();
  if (SkPngDecoder::IsPng(bytes, size)) {
    return SkPngDecoder::Decode(std::move(data), nullptr);
  }
  if (SkJpegDecoder::IsJpeg(bytes, size)) {
    return SkJpegDecoder::Decode(std::move(data), nullptr);
  }
  if (SkWebpDecoder::IsWebp(bytes, size)) {
    return SkWebpDecoder::Decode(std::move(data), nullptr);
  }
  if (SkGifDecoder::IsGif(bytes, size)) {
    return SkGifDecoder::Decode(std::move(data), nullptr);
  }
  if (SkBmpDecoder::IsBmp(bytes, size)) {
    return SkBmpDecoder::Decode(std::move(data), nullptr);
  }
  if (SkIcoDecoder::IsIco(bytes, size)) {
    return SkIcoDecoder::Decode(std::move(data), nullptr);
  }
  if (SkWbmpDecoder::IsWbmp(bytes, size)) {
    return SkWbmpDecoder::Decode(std::move(data), nullptr);
  }
  return nullptr;
}

}  // namespace

namespace Skwasm {

sk_sp<flutter::DlImage> MakeImageFromPicture(flutter::DisplayList* display_list,
                                             int32_t width,
                                             int32_t height) {
  SkPictureRecorder recorder;
  SkCanvas* canvas =
      recorder.beginRecording(flutter::ToSkRect(display_list->GetBounds()));
  flutter::DlSkCanvasDispatcher dispatcher(canvas);
  dispatcher.drawDisplayList(sk_ref_sp(display_list), 1.0f);

  return flutter::DlImageSkia::Make(SkImages::DeferredFromPicture(
      recorder.finishRecordingAsPicture(), {width, height}, nullptr, nullptr,
      SkImages::BitDepth::kU8, SkColorSpace::MakeSRGB()));
}

sk_sp<flutter::DlImage> MakeImageFromPixels(SkData* data,
                                            int width,
                                            int height,
                                            Skwasm::PixelFormat pixel_format,
                                            size_t row_byte_count) {
  return flutter::DlImageSkia::Make(SkImages::RasterFromData(
      SkImageInfo::Make(width, height, ColorTypeForPixelFormat(pixel_format),
                        AlphaTypeForPixelFormat(pixel_format),
                        SkColorSpace::MakeSRGB()),
      sk_ref_sp(data), row_byte_count));
}

sk_sp<flutter::DlImage> MakeImageFromEncoded(SkData* data) {
  std::unique_ptr<SkCodec> codec = CodecForEncodedData(sk_ref_sp(data));
  if (!codec) {
    return nullptr;
  }
  // EXIF の向きを当てたうえで、ラスターの画像にまでデコードしておく。
  sk_sp<SkImage> image = std::get<0>(codec->getImage());
  if (!image) {
    return nullptr;
  }
  return flutter::DlImageSkia::Make(std::move(image));
}
}  // namespace Skwasm
