import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// [textContrastGuideline] measured on a picture as sharp as a phone's.
///
/// Flutter measures at one pixel per point. There the strokes of small text
/// are thinner than a pixel, so what it takes for the text colour is a blend
/// from their edges, and that differs between macOS and the Linux of the CI.
class SharpTextContrastGuideline extends MinimumTextContrastGuideline {
  const SharpTextContrastGuideline();

  static const _sharpness = 3.0;

  @override
  Future<Evaluation> evaluate(WidgetTester tester) async {
    var result = const Evaluation.pass();
    for (final view in tester.binding.renderViews) {
      final layer = view.debugLayer! as OffsetLayer;
      final picture = await tester.binding.runAsync(() async {
        final image = await layer.toImage(
          view.paintBounds,
          pixelRatio: _sharpness / view.flutterView.devicePixelRatio,
        );
        final bytes = await image.toByteData();
        final size = (width: image.width, height: image.height);
        image.dispose();
        return (bytes: bytes!, width: size.width, height: size.height);
      });
      final root = view.owner!.semanticsOwner!.rootSemanticsNode!;
      result += _node(root, tester, picture!, view);
    }
    return result;
  }

  Evaluation _node(
    SemanticsNode node,
    WidgetTester tester,
    ({ByteData bytes, int width, int height}) picture,
    RenderView view,
  ) {
    var result = const Evaluation.pass();
    final flags = node.flagsCollection;
    if (node.isInvisible ||
        node.isMergedIntoParent ||
        flags.isHidden ||
        flags.isEnabled == ui.Tristate.isFalse) {
      return result;
    }
    node.visitChildren((child) {
      result += _node(child, tester, picture, view);
      return true;
    });
    final data = node.getSemanticsData();
    if (shouldSkipNode(data)) return result;

    var bounds = node.rect;
    for (SemanticsNode? at = node; at != null; at = at.parent) {
      if (at.transform case final transform?) {
        bounds = MatrixUtils.transformRect(transform, bounds);
      }
    }
    final toScreen = Matrix4.identity();
    view.applyPaintTransform(view.child!, toScreen);
    final text = data.label.isEmpty ? data.value : data.label;
    for (final element in find.text(text).hitTestable().evaluate()) {
      final box = element.renderObject! as RenderBox;
      final global = box.getTransformTo(null);
      final onScreen = MatrixUtils.transformRect(
        toScreen.multiplied(global),
        box.paintBounds,
      );
      final shared = bounds.intersect(onScreen);
      // The same text elsewhere, not the one of this node.
      if (shared.width <= 0 || shared.height <= 0) continue;
      final area = MatrixUtils.transformRect(
        global,
        box.paintBounds.inflate(4),
      );
      if (isNodeOffScreen(area, view.flutterView)) continue;
      final colors = _colors(picture, area);
      if (colors == null) continue;

      final style = switch (element.widget) {
        Text(:final style) when style == null || style.inherit =>
          DefaultTextStyle.of(element).style.merge(style),
        Text(:final style) => style!,
        EditableText(:final style) => style,
        final other => throw StateError('Unexpected ${other.runtimeType}'),
      };
      final target = targetContrastRatio(
        style.fontSize,
        bold: style.fontWeight == FontWeight.bold,
      );
      final light = colors.light.computeLuminance();
      final dark = colors.dark.computeLuminance();
      final ratio = (light + .05) / (dark + .05);
      if (ratio < target - .01) {
        result += Evaluation.fail(
          '„$text“ at $area: contrast ${ratio.toStringAsFixed(2)} instead of '
          '$target (${colors.light} and ${colors.dark})\n',
        );
      }
    }
    return result;
  }

  /// The most common light and the most common dark colour in [area], split at
  /// the average lightness; the same one twice if there is only one.
  static ({Color light, Color dark})? _colors(
    ({ByteData bytes, int width, int height}) picture,
    Rect area,
  ) {
    final left = (area.left * _sharpness).floor().clamp(0, picture.width);
    final right = (area.right * _sharpness).ceil().clamp(0, picture.width);
    final top = (area.top * _sharpness).floor().clamp(0, picture.height);
    final bottom = (area.bottom * _sharpness).ceil().clamp(0, picture.height);
    final counts = <int, int>{};
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        final rgba = picture.bytes.getUint32((y * picture.width + x) * 4);
        counts.update(rgba, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    if (counts.isEmpty) return null;
    Color color(int rgba) => Color((rgba >> 8) | ((rgba & 0xff) << 24));
    var total = 0.0, pixels = 0;
    final lightness = {
      for (final rgba in counts.keys)
        rgba: HSLColor.fromColor(color(rgba)).lightness,
    };
    counts.forEach((rgba, count) {
      total += lightness[rgba]! * count;
      pixels += count;
    });
    final average = total / pixels;
    int? light, dark;
    counts.forEach((rgba, count) {
      if (lightness[rgba]! > average) {
        if (light == null || count > counts[light]!) light = rgba;
      } else {
        if (dark == null || count > counts[dark]!) dark = rgba;
      }
    });
    return (light: color(light ?? dark!), dark: color(dark ?? light!));
  }
}
