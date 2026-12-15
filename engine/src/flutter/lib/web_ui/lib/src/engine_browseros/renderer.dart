// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// 上流の engine/renderer.dart を元に、BrowserOS 向けにしたもの。
//
// 描くのは skwasm（libskwasm.so）だけ。シーンは LayerTree.flatten で 1 枚の
// Picture にして、ビューごとの [Surface] に同期に描き、そのピクセル列を
// [framePresenter] に渡す。HTML の要素や OffscreenCanvas は使わない。

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/src/engine/skwasm/skwasm_impl.dart';
import 'package:ui/ui.dart' as ui;

final Renderer _renderer = SkwasmRenderer();
Renderer get renderer => _renderer;

abstract class Renderer {
  Renderer();

  String get rendererTag;
  FlutterFontCollection get fontCollection;

  /// 新しい描画先を作る。
  Surface createSurface();

  /// `ui.Image.toByteData` などで画像を書き出すための描画先。
  Surface get pictureToImageSurface;

  final Map<int, Surface> _viewSurfaces = <int, Surface>{};
  int? _resourceCacheMaxBytes;

  set resourceCacheMaxBytes(int bytes) {
    _resourceCacheMaxBytes = bytes;
    for (final Surface surface in _viewSurfaces.values) {
      surface.setSkiaResourceCacheMaxBytes(bytes);
    }
  }

  Surface _surfaceFor(EngineFlutterView view) {
    return _viewSurfaces.putIfAbsent(view.viewId, () {
      final Surface surface = createSurface();
      if (_resourceCacheMaxBytes != null) {
        surface.setSkiaResourceCacheMaxBytes(_resourceCacheMaxBytes!);
      }
      return surface;
    });
  }

  /// [view] の描画先を手放す。
  void disposeViewSurface(int viewId) {
    _viewSurfaces.remove(viewId)?.dispose();
  }

  ui.Paint createPaint();

  ui.Vertices createVertices(
    ui.VertexMode mode,
    List<ui.Offset> positions, {
    List<ui.Offset>? textureCoordinates,
    List<ui.Color>? colors,
    List<int>? indices,
  });
  ui.Vertices createVerticesRaw(
    ui.VertexMode mode,
    Float32List positions, {
    Float32List? textureCoordinates,
    Int32List? colors,
    Uint16List? indices,
  });

  ui.PictureRecorder createPictureRecorder();
  ui.Canvas createCanvas(ui.PictureRecorder recorder, [ui.Rect? cullRect]);
  ui.SceneBuilder createSceneBuilder();

  ui.Gradient createLinearGradient(
    ui.Offset from,
    ui.Offset to,
    List<ui.Color> colors, [
    List<double>? colorStops,
    ui.TileMode tileMode = ui.TileMode.clamp,
    Float32List? matrix4,
  ]);
  ui.Gradient createRadialGradient(
    ui.Offset center,
    double radius,
    List<ui.Color> colors, [
    List<double>? colorStops,
    ui.TileMode tileMode = ui.TileMode.clamp,
    Float32List? matrix4,
  ]);
  ui.Gradient createConicalGradient(
    ui.Offset focal,
    double focalRadius,
    ui.Offset center,
    double radius,
    List<ui.Color> colors, [
    List<double>? colorStops,
    ui.TileMode tileMode = ui.TileMode.clamp,
    Float32List? matrix,
  ]);
  ui.Gradient createSweepGradient(
    ui.Offset center,
    List<ui.Color> colors, [
    List<double>? colorStops,
    ui.TileMode tileMode = ui.TileMode.clamp,
    double startAngle = 0.0,
    double endAngle = math.pi * 2,
    Float32List? matrix4,
  ]);

  ui.ImageFilter createBlurImageFilter({
    double sigmaX = 0.0,
    double sigmaY = 0.0,
    ui.TileMode? tileMode,
    ui.Rect? bounds,
  });
  ui.ImageFilter createDilateImageFilter({double radiusX = 0.0, double radiusY = 0.0});
  ui.ImageFilter createErodeImageFilter({double radiusX = 0.0, double radiusY = 0.0});
  ui.ImageFilter createMatrixImageFilter(
    Float64List matrix4, {
    ui.FilterQuality filterQuality = ui.FilterQuality.low,
  });
  ui.ImageFilter composeImageFilters({
    required ui.ImageFilter outer,
    required ui.ImageFilter inner,
  });

  Future<ui.Codec> instantiateImageCodec(
    Uint8List list, {
    int? targetWidth,
    int? targetHeight,
    bool allowUpscaling = true,
  });

  void decodeImageFromPixels(
    Uint8List pixels,
    int width,
    int height,
    ui.PixelFormat format,
    ui.ImageDecoderCallback callback, {
    int? rowBytes,
    int? targetWidth,
    int? targetHeight,
    bool allowUpscaling = true,
  });

  ui.ImageShader createImageShader(
    ui.Image image,
    ui.TileMode tmx,
    ui.TileMode tmy,
    Float64List matrix4,
    ui.FilterQuality? filterQuality,
  );

  void clearFragmentProgramCache();
  Future<ui.FragmentProgram> createFragmentProgram(String assetKey);

  BackendPathConstructors get pathConstructors;

  ui.LineMetrics createLineMetrics({
    required bool hardBreak,
    required double ascent,
    required double descent,
    required double unscaledAscent,
    required double height,
    required double width,
    required double left,
    required double baseline,
    required int lineNumber,
  });

  ui.TextStyle createTextStyle({
    required ui.Color? color,
    required ui.TextDecoration? decoration,
    required ui.Color? decorationColor,
    required ui.TextDecorationStyle? decorationStyle,
    required double? decorationThickness,
    required ui.FontWeight? fontWeight,
    required ui.FontStyle? fontStyle,
    required ui.TextBaseline? textBaseline,
    required String? fontFamily,
    required List<String>? fontFamilyFallback,
    required double? fontSize,
    required double? letterSpacing,
    required double? wordSpacing,
    required double? height,
    required ui.TextLeadingDistribution? leadingDistribution,
    required ui.Locale? locale,
    required ui.Paint? background,
    required ui.Paint? foreground,
    required List<ui.Shadow>? shadows,
    required List<ui.FontFeature>? fontFeatures,
    required List<ui.FontVariation>? fontVariations,
  });

  ui.ParagraphStyle createParagraphStyle({
    ui.TextAlign? textAlign,
    ui.TextDirection? textDirection,
    int? maxLines,
    String? fontFamily,
    double? fontSize,
    double? height,
    ui.TextHeightBehavior? textHeightBehavior,
    ui.FontWeight? fontWeight,
    ui.FontStyle? fontStyle,
    ui.StrutStyle? strutStyle,
    String? ellipsis,
    ui.Locale? locale,
  });

  ui.StrutStyle createStrutStyle({
    String? fontFamily,
    List<String>? fontFamilyFallback,
    double? fontSize,
    double? height,
    ui.TextLeadingDistribution? leadingDistribution,
    double? leading,
    ui.FontWeight? fontWeight,
    ui.FontStyle? fontStyle,
    bool? forceStrutHeight,
  });

  ui.ParagraphBuilder createParagraphBuilder(ui.ParagraphStyle style);

  /// [scene] を [view] の描画先に描き、結果を [framePresenter] に渡す。
  ///
  /// BrowserOS の skwasm は同期に描くので、返す Future は描き終えた後に完了する。
  Future<void> renderScene(ui.Scene scene, EngineFlutterView view) async {
    final FrameTimingRecorder? recorder = FrameTimingRecorder.frameTimingsEnabled
        ? FrameTimingRecorder()
        : null;
    final LayerTree layerTree = (scene as LayerScene).layerTree;
    final ui.Size physicalSize = view.physicalSize;
    final bitmapSize = BitmapSize.fromSize(physicalSize);
    if (bitmapSize.isEmpty) {
      return;
    }
    final ui.Picture picture = timeAction<ui.Picture>(
      kProfilePrerollFrame,
      () => layerTree.flatten(physicalSize),
    );
    recorder?.recordBuildFinish();
    recorder?.recordRasterStart();
    final RenderedPixels? pixels = timeAction<RenderedPixels?>(
      kProfileApplyFrame,
      () => _surfaceFor(view).renderPictures(<ui.Picture>[picture], bitmapSize),
    );
    picture.dispose();
    recorder?.recordRasterFinish();
    if (pixels != null) {
      framePresenter.present(view, pixels);
    }
    recorder?.submitTimings();
  }

  void dumpDebugInfo();

  void dispose() {
    for (final Surface surface in _viewSurfaces.values) {
      surface.dispose();
    }
    _viewSurfaces.clear();
    pictureToImageSurface.dispose();
  }
}
