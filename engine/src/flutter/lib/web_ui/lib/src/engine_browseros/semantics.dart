// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// 上流の engine/semantics/semantics.dart のうち、dart:ui が使う型（アクセシビリティの
// 設定と、セマンティクスの更新の入れ物）だけを写したもの。BrowserOS では今は
// セマンティクスの木を作らない（更新は受け取って捨てる）。

import 'dart:typed_data';

import 'package:ui/src/engine.dart';
import 'package:ui/ui.dart' as ui;

class EngineAccessibilityFeatures implements ui.AccessibilityFeatures {
  const EngineAccessibilityFeatures._(this._index);

  static const EngineAccessibilityFeatures defaultFeatures = EngineAccessibilityFeatures._(
    _kDefaultIndex,
  );

  static const int _kAccessibleNavigation = 1 << 0;
  static const int _kInvertColorsIndex = 1 << 1;
  static const int _kDisableAnimationsIndex = 1 << 2;
  static const int _kBoldTextIndex = 1 << 3;
  static const int _kReduceMotionIndex = 1 << 4;
  static const int _kHighContrastIndex = 1 << 5;
  static const int _kOnOffSwitchLabelsIndex = 1 << 6;
  static const int _kSupportsAnnounceIndex = 1 << 7;
  static const int _kAutoPlayAnimatedImagesIndex = 1 << 8;
  static const int _kAutoPlayVideosIndex = 1 << 9;
  static const int _kDeterministicCursorIndex = 1 << 10;

  static const int _kDefaultIndex =
      _kSupportsAnnounceIndex | _kAutoPlayAnimatedImagesIndex | _kAutoPlayVideosIndex;

  // A bitfield which represents each enabled feature.
  final int _index;

  @override
  bool get accessibleNavigation => _kAccessibleNavigation & _index != 0;
  @override
  bool get invertColors => _kInvertColorsIndex & _index != 0;
  @override
  bool get disableAnimations => _kDisableAnimationsIndex & _index != 0;
  @override
  bool get boldText => _kBoldTextIndex & _index != 0;
  @override
  bool get reduceMotion => _kReduceMotionIndex & _index != 0;
  @override
  bool get highContrast => _kHighContrastIndex & _index != 0;
  @override
  bool get onOffSwitchLabels => _kOnOffSwitchLabelsIndex & _index != 0;
  @override
  bool get supportsAnnounce => _kSupportsAnnounceIndex & _index != 0;
  @override
  bool get autoPlayAnimatedImages => _kAutoPlayAnimatedImagesIndex & _index != 0;
  @override
  bool get autoPlayVideos => _kAutoPlayVideosIndex & _index != 0;
  @override
  bool get deterministicCursor => _kDeterministicCursorIndex & _index != 0;

  @override
  String toString() {
    final features = <String>[];
    if (accessibleNavigation) {
      features.add('accessibleNavigation');
    }
    if (invertColors) {
      features.add('invertColors');
    }
    if (disableAnimations) {
      features.add('disableAnimations');
    }
    if (boldText) {
      features.add('boldText');
    }
    if (reduceMotion) {
      features.add('reduceMotion');
    }
    if (highContrast) {
      features.add('highContrast');
    }
    if (onOffSwitchLabels) {
      features.add('onOffSwitchLabels');
    }
    if (supportsAnnounce) {
      features.add('supportsAnnounce');
    }
    if (autoPlayAnimatedImages) {
      features.add('autoPlayAnimatedImages');
    }
    if (autoPlayVideos) {
      features.add('autoPlayVideos');
    }
    if (deterministicCursor) {
      features.add('deterministicCursor');
    }
    return 'AccessibilityFeatures$features';
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is EngineAccessibilityFeatures && other._index == _index;
  }

  @override
  int get hashCode => _index.hashCode;

  EngineAccessibilityFeatures copyWith({
    bool? accessibleNavigation,
    bool? invertColors,
    bool? disableAnimations,
    bool? boldText,
    bool? reduceMotion,
    bool? highContrast,
    bool? onOffSwitchLabels,
    bool? supportsAnnounce,
    bool? autoPlayAnimatedImages,
    bool? autoPlayVideos,
    bool? deterministicCursor,
  }) {
    final builder = EngineAccessibilityFeaturesBuilder(_index);

    if (accessibleNavigation != null) {
      builder.accessibleNavigation = accessibleNavigation;
    }
    if (invertColors != null) {
      builder.invertColors = invertColors;
    }
    if (disableAnimations != null) {
      builder.disableAnimations = disableAnimations;
    }
    if (boldText != null) {
      builder.boldText = boldText;
    }
    if (reduceMotion != null) {
      builder.reduceMotion = reduceMotion;
    }
    if (highContrast != null) {
      builder.highContrast = highContrast;
    }
    if (onOffSwitchLabels != null) {
      builder.onOffSwitchLabels = onOffSwitchLabels;
    }
    if (supportsAnnounce != null) {
      builder.supportsAnnounce = supportsAnnounce;
    }
    if (autoPlayAnimatedImages != null) {
      builder.autoPlayAnimatedImages = autoPlayAnimatedImages;
    }
    if (autoPlayVideos != null) {
      builder.autoPlayVideos = autoPlayVideos;
    }
    if (deterministicCursor != null) {
      builder.deterministicCursor = deterministicCursor;
    }

    return builder.build();
  }
}

class EngineAccessibilityFeaturesBuilder {
  EngineAccessibilityFeaturesBuilder([this._index = EngineAccessibilityFeatures._kDefaultIndex]);

  int _index;

  bool get accessibleNavigation => EngineAccessibilityFeatures._kAccessibleNavigation & _index != 0;
  bool get invertColors => EngineAccessibilityFeatures._kInvertColorsIndex & _index != 0;
  bool get disableAnimations => EngineAccessibilityFeatures._kDisableAnimationsIndex & _index != 0;
  bool get boldText => EngineAccessibilityFeatures._kBoldTextIndex & _index != 0;
  bool get reduceMotion => EngineAccessibilityFeatures._kReduceMotionIndex & _index != 0;
  bool get highContrast => EngineAccessibilityFeatures._kHighContrastIndex & _index != 0;
  bool get onOffSwitchLabels => EngineAccessibilityFeatures._kOnOffSwitchLabelsIndex & _index != 0;
  bool get supportsAnnounce => EngineAccessibilityFeatures._kSupportsAnnounceIndex & _index != 0;
  bool get autoPlayAnimatedImages =>
      EngineAccessibilityFeatures._kAutoPlayAnimatedImagesIndex & _index != 0;
  bool get autoPlayVideos => EngineAccessibilityFeatures._kAutoPlayVideosIndex & _index != 0;
  bool get deterministicCursor =>
      EngineAccessibilityFeatures._kDeterministicCursorIndex & _index != 0;

  set accessibleNavigation(bool value) {
    const int accessibleNavigation = EngineAccessibilityFeatures._kAccessibleNavigation;
    _index = value ? _index | accessibleNavigation : _index & ~accessibleNavigation;
  }

  set invertColors(bool value) {
    const int invertColors = EngineAccessibilityFeatures._kInvertColorsIndex;
    _index = value ? _index | invertColors : _index & ~invertColors;
  }

  set disableAnimations(bool value) {
    const int disableAnimations = EngineAccessibilityFeatures._kDisableAnimationsIndex;
    _index = value ? _index | disableAnimations : _index & ~disableAnimations;
  }

  set boldText(bool value) {
    const int boldText = EngineAccessibilityFeatures._kBoldTextIndex;
    _index = value ? _index | boldText : _index & ~boldText;
  }

  set reduceMotion(bool value) {
    const int reduceMotion = EngineAccessibilityFeatures._kReduceMotionIndex;
    _index = value ? _index | reduceMotion : _index & ~reduceMotion;
  }

  set highContrast(bool value) {
    const int highContrast = EngineAccessibilityFeatures._kHighContrastIndex;
    _index = value ? _index | highContrast : _index & ~highContrast;
  }

  set onOffSwitchLabels(bool value) {
    const int onOffSwitchLabels = EngineAccessibilityFeatures._kOnOffSwitchLabelsIndex;
    _index = value ? _index | onOffSwitchLabels : _index & ~onOffSwitchLabels;
  }

  set supportsAnnounce(bool value) {
    const int supportsAnnounce = EngineAccessibilityFeatures._kSupportsAnnounceIndex;
    _index = value ? _index | supportsAnnounce : _index & ~supportsAnnounce;
  }

  set autoPlayAnimatedImages(bool value) {
    const int autoPlayAnimatedImages = EngineAccessibilityFeatures._kAutoPlayAnimatedImagesIndex;
    _index = value ? _index | autoPlayAnimatedImages : _index & ~autoPlayAnimatedImages;
  }

  set autoPlayVideos(bool value) {
    const int autoPlayVideos = EngineAccessibilityFeatures._kAutoPlayVideosIndex;
    _index = value ? _index | autoPlayVideos : _index & ~autoPlayVideos;
  }

  set deterministicCursor(bool value) {
    const int deterministicCursor = EngineAccessibilityFeatures._kDeterministicCursorIndex;
    _index = value ? _index | deterministicCursor : _index & ~deterministicCursor;
  }

  /// Creates and returns an instance of EngineAccessibilityFeatures based on the value of _index
  EngineAccessibilityFeatures build() {
    return EngineAccessibilityFeatures._(_index);
  }
}

/// Contains updates for the semantics tree.
///
/// This class provides private engine-side API that's not available in the
/// `dart:ui` [ui.SemanticsUpdate].
class SemanticsUpdate implements ui.SemanticsUpdate {
  SemanticsUpdate({List<SemanticsNodeUpdate>? nodeUpdates}) : _nodeUpdates = nodeUpdates;

  /// Updates for individual nodes.
  final List<SemanticsNodeUpdate>? _nodeUpdates;

  @override
  void dispose() {
    // Intentionally left blank. This method exists for API compatibility with
    // Flutter, but it is not required as memory resource management is handled
    // by JavaScript's garbage collector.
  }
}

/// Updates the properties of a particular semantics node.
class SemanticsNodeUpdate {
  SemanticsNodeUpdate({
    required this.id,
    required this.flags,
    required this.actions,
    required this.maxValueLength,
    required this.currentValueLength,
    required this.textSelectionBase,
    required this.textSelectionExtent,
    required this.platformViewId,
    required this.scrollChildren,
    required this.scrollIndex,
    required this.traversalParent,
    required this.scrollPosition,
    required this.scrollExtentMax,
    required this.scrollExtentMin,
    required this.rect,
    required this.identifier,
    required this.label,
    required this.labelAttributes,
    required this.hint,
    required this.hintAttributes,
    required this.value,
    required this.valueAttributes,
    required this.increasedValue,
    required this.increasedValueAttributes,
    required this.decreasedValue,
    required this.decreasedValueAttributes,
    required this.tooltip,
    this.textDirection,
    required this.transform,
    required this.hitTestTransform,
    required this.childrenInTraversalOrder,
    required this.childrenInHitTestOrder,
    required this.additionalActions,
    required this.headingLevel,
    this.linkUrl,
    required this.role,
    required this.controlsNodes,
    required this.validationResult,
    this.hitTestBehavior = ui.SemanticsHitTestBehavior.defer,
    required this.inputType,
    required this.locale,
    required this.minValue,
    required this.maxValue,
  });

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int id;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final ui.SemanticsFlags flags;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int actions;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int maxValueLength;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int currentValueLength;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int textSelectionBase;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int textSelectionExtent;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int platformViewId;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int scrollChildren;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int scrollIndex;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int traversalParent;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final double scrollPosition;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final double scrollExtentMax;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final double scrollExtentMin;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final ui.Rect rect;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final String identifier;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final String label;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final List<ui.StringAttribute> labelAttributes;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final String hint;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final List<ui.StringAttribute> hintAttributes;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final String value;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final List<ui.StringAttribute> valueAttributes;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final String increasedValue;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final List<ui.StringAttribute> increasedValueAttributes;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final String decreasedValue;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final List<ui.StringAttribute> decreasedValueAttributes;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final String tooltip;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final ui.TextDirection? textDirection;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final Float32List transform;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final Float32List hitTestTransform;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final Int32List childrenInTraversalOrder;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final Int32List childrenInHitTestOrder;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final Int32List additionalActions;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final int headingLevel;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final String? linkUrl;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final ui.SemanticsRole role;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final List<String>? controlsNodes;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final ui.SemanticsValidationResult validationResult;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final ui.SemanticsHitTestBehavior hitTestBehavior;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final ui.SemanticsInputType inputType;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final ui.Locale? locale;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final String minValue;

  /// See [ui.SemanticsUpdateBuilder.updateNode].
  final String maxValue;
}
