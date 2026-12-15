// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// libskwasm.so の export を直接呼ぶ試し。Surface を作り、DisplayList で矩形と
// 文字を描き、ピクセルを PNG にしてファイルに書く。
//
//   skwasm_smoke <出力の PNG> [<フォント（TTF/OTF）>]
//
// フォントを渡さなければ文字は描かない。

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

extern "C" {
void* surface_create();
void surface_destroy(void* surface);
bool surface_setSize(void* surface, int width, int height);
bool surface_renderPictures(void* surface, void** pictures, int count);
void* surface_rasterizeImage(void* surface, void* image, int format);
void* surface_getPixels(void* surface);
int surface_getWidth(void* surface);
int surface_getHeight(void* surface);
size_t surface_getRowBytes(void* surface);

void* pictureRecorder_create();
void pictureRecorder_dispose(void* recorder);
void* pictureRecorder_beginRecording(void* recorder, const float* cull_rect);
void* pictureRecorder_endRecording(void* recorder);
void picture_dispose(void* picture);

void canvas_clear(void* canvas, uint32_t color);
void canvas_drawRect(void* canvas, const float* rect, void* paint);
void canvas_drawParagraph(void* canvas, void* paragraph, float x, float y);

void* paint_create(bool anti_alias,
                   int blend_mode,
                   uint32_t color,
                   int style,
                   float stroke_width,
                   int stroke_cap,
                   int stroke_join,
                   float stroke_miter_limit,
                   bool invert_colors);
void paint_dispose(void* paint);

void* skData_create(size_t size);
void* skData_getPointer(void* data);
const void* skData_getConstPointer(void* data);
size_t skData_getSize(void* data);
void skData_dispose(void* data);

void* image_createFromPixels(void* data,
                             int width,
                             int height,
                             int pixel_format,
                             size_t row_bytes);
void* image_createFromEncoded(void* data);
int image_getWidth(void* image);
int image_getHeight(void* image);
void image_dispose(void* image);

void* skString_allocate(size_t length);
char* skString_getData(void* string);
void skString_free(void* string);
char16_t* skString16_getData(void* string);
void* skString16_allocate(size_t length);
void skString16_free(void* string);

void* typeface_create(void* data);
void typeface_dispose(void* typeface);
void* fontCollection_create();
void fontCollection_registerTypeface(void* collection,
                                     void* typeface,
                                     void* name);
void fontCollection_dispose(void* collection);

void* paragraphStyle_create();
void paragraphStyle_setTextStyle(void* style, void* text_style);
void paragraphStyle_dispose(void* style);
void* textStyle_create();
void textStyle_setFontSize(void* style, float size);
void textStyle_setColor(void* style, uint32_t color);
void textStyle_addFontFamilies(void* style, void** families, int count);
void textStyle_dispose(void* style);
void* paragraphBuilder_create(void* style, void* collection);
void paragraphBuilder_addText(void* builder, void* text);
void* paragraphBuilder_build(void* builder);
void paragraphBuilder_dispose(void* builder);
void paragraph_layout(void* paragraph, float width);
float paragraph_getHeight(void* paragraph);
void paragraph_dispose(void* paragraph);

void* skwasm_stackSave();
void skwasm_stackRestore(void* pointer);
void* skwasm_stackAlloc(size_t size);
size_t skwasm_stackGetFree();
void* skwasm_malloc(size_t size);
void skwasm_free(void* pointer);
}

namespace {
constexpr int kWidth = 320;
constexpr int kHeight = 160;
constexpr int kBlendSrcOver = 3;
constexpr int kStyleFill = 0;
constexpr int kPixelFormatRgba8888 = 0;
constexpr int kImageByteFormatPng = 3;

bool ReadFile(const char* path, std::vector<uint8_t>* out) {
  FILE* file = fopen(path, "rb");
  if (!file) {
    return false;
  }
  uint8_t buffer[65536];
  size_t n;
  while ((n = fread(buffer, 1, sizeof(buffer), file)) > 0) {
    out->insert(out->end(), buffer, buffer + n);
  }
  fclose(file);
  return true;
}

void* MakeData(const void* bytes, size_t size) {
  void* data = skData_create(size);
  memcpy(skData_getPointer(data), bytes, size);
  return data;
}

// 文字を描く段落を作る。フォントが読めなければ nullptr。
void* MakeParagraph(const char* font_path, const char* text) {
  std::vector<uint8_t> font;
  if (!font_path || !ReadFile(font_path, &font)) {
    return nullptr;
  }
  void* font_data = MakeData(font.data(), font.size());
  void* typeface = typeface_create(font_data);
  skData_dispose(font_data);
  if (!typeface) {
    fprintf(stderr, "typeface_create failed\n");
    return nullptr;
  }
  void* collection = fontCollection_create();
  const char family[] = "Smoke";
  void* name = skString_allocate(strlen(family));
  memcpy(skString_getData(name), family, strlen(family));
  fontCollection_registerTypeface(collection, typeface, name);

  void* text_style = textStyle_create();
  textStyle_setFontSize(text_style, 28);
  textStyle_setColor(text_style, 0xFF202020);
  textStyle_addFontFamilies(text_style, &name, 1);
  void* paragraph_style = paragraphStyle_create();
  paragraphStyle_setTextStyle(paragraph_style, text_style);
  void* builder = paragraphBuilder_create(paragraph_style, collection);
  size_t length = strlen(text);
  void* text16 = skString16_allocate(length);
  char16_t* units = skString16_getData(text16);
  for (size_t i = 0; i < length; i++) {
    units[i] = static_cast<char16_t>(text[i]);
  }
  paragraphBuilder_addText(builder, text16);
  void* paragraph = paragraphBuilder_build(builder);
  paragraph_layout(paragraph, kWidth - 32);

  skString16_free(text16);
  paragraphBuilder_dispose(builder);
  paragraphStyle_dispose(paragraph_style);
  textStyle_dispose(text_style);
  skString_free(name);
  typeface_dispose(typeface);
  // 段落が FontCollection を参照で持つので、collection はここでは手放さない
  return paragraph;
}
}  // namespace

int main(int argc, char** argv) {
  if (argc < 2) {
    fprintf(stderr, "usage: %s <out.png> [font.ttf]\n", argv[0]);
    return 2;
  }

  // スタックの関数
  void* saved = skwasm_stackSave();
  void* block = skwasm_stackAlloc(100);
  bool stack_ok = (reinterpret_cast<uintptr_t>(block) & 15) == 0 &&
                  block < saved;
  skwasm_stackRestore(saved);
  stack_ok = stack_ok && skwasm_stackSave() == saved;
  printf("stack: save=%p alloc=%p free=%zu ok=%d\n", saved, block,
         skwasm_stackGetFree(), stack_ok);
  void* heap = skwasm_malloc(64);
  skwasm_free(heap);

  void* surface = surface_create();
  if (!surface_setSize(surface, kWidth, kHeight)) {
    fprintf(stderr, "surface_setSize failed\n");
    return 1;
  }

  void* recorder = pictureRecorder_create();
  const float cull[4] = {0, 0, kWidth, kHeight};
  void* canvas = pictureRecorder_beginRecording(recorder, cull);
  canvas_clear(canvas, 0xFFFFFFFF);
  void* blue = paint_create(true, kBlendSrcOver, 0xFF2060E0, kStyleFill, 0, 0,
                            0, 4, false);
  const float rect[4] = {16, 16, 136, 76};
  canvas_drawRect(canvas, rect, blue);
  void* orange = paint_create(true, kBlendSrcOver, 0xFFF08020, kStyleFill, 0,
                              0, 0, 4, false);
  const float rect2[4] = {176, 16, 304, 76};
  canvas_drawRect(canvas, rect2, orange);
  void* paragraph =
      MakeParagraph(argc > 2 ? argv[2] : nullptr, "Hello, skwasm!");
  if (paragraph) {
    canvas_drawParagraph(canvas, paragraph, 16, 96);
  }
  void* picture = pictureRecorder_endRecording(recorder);

  if (!surface_renderPictures(surface, &picture, 1)) {
    fprintf(stderr, "surface_renderPictures failed\n");
    return 1;
  }
  const uint8_t* pixels =
      static_cast<const uint8_t*>(surface_getPixels(surface));
  int width = surface_getWidth(surface);
  int height = surface_getHeight(surface);
  size_t row_bytes = surface_getRowBytes(surface);
  const uint8_t* p = pixels + 40 * row_bytes + 40 * 4;
  printf("surface: %dx%d rowBytes=%zu pixel(40,40)=%02x%02x%02x%02x text=%d\n",
         width, height, row_bytes, p[0], p[1], p[2], p[3],
         paragraph != nullptr);

  // ピクセル列から画像を作り、PNG に書き出す
  void* pixel_data = MakeData(pixels, row_bytes * height);
  void* image = image_createFromPixels(pixel_data, width, height,
                                       kPixelFormatRgba8888, row_bytes);
  void* png = surface_rasterizeImage(surface, image, kImageByteFormatPng);
  if (!png) {
    fprintf(stderr, "surface_rasterizeImage failed\n");
    return 1;
  }
  FILE* out = fopen(argv[1], "wb");
  if (!out) {
    perror(argv[1]);
    return 1;
  }
  fwrite(skData_getConstPointer(png), 1, skData_getSize(png), out);
  fclose(out);
  printf("wrote %s (%zu bytes)\n", argv[1], skData_getSize(png));

  // 書いた PNG をデコードし直して大きさを確かめる
  void* decoded = image_createFromEncoded(png);
  bool decoded_ok = decoded && image_getWidth(decoded) == width &&
                    image_getHeight(decoded) == height;
  printf("decode: %s\n", decoded_ok ? "ok" : "failed");

  if (decoded) {
    image_dispose(decoded);
  }
  skData_dispose(png);
  image_dispose(image);
  skData_dispose(pixel_data);
  picture_dispose(picture);
  if (paragraph) {
    paragraph_dispose(paragraph);
  }
  paint_dispose(blue);
  paint_dispose(orange);
  pictureRecorder_dispose(recorder);
  surface_destroy(surface);
  return stack_ok && decoded_ok ? 0 : 1;
}
