import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../models/app_settings.dart';

/// Processed image output ready for preview or PDF embedding.
class ProcessedPageImage {
  const ProcessedPageImage({
    required this.bytes,
    required this.isLandscape,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final bool isLandscape;
  final int width;
  final int height;
}

/// Enhances cropped document scans (shadow removal, paper whitening, stamp preservation,
/// crisp text sharpening, and 90° rotation) in a background isolate.
class ImageEnhancementService {
  const ImageEnhancementService();

  /// Renders a fast preview image (`maxDim: 1200`) for interactive zoom/filter inspection.
  Future<Uint8List> renderPreviewBytes({
    required String imagePath,
    required ScanColorMode colorMode,
    int quarterTurns = 0,
  }) async {
    final raw = await File(imagePath).readAsBytes();
    final result = await Isolate.run(
      () => _processBytes(
        rawBytes: raw,
        colorMode: colorMode,
        quarterTurns: quarterTurns,
        maxDimension: 1200,
        jpegQuality: 84,
      ),
    );
    return result.bytes;
  }

  /// Renders high-resolution enhanced image bytes (`maxDim: 2400`) for PDF generation.
  Future<ProcessedPageImage> processForPdf({
    required String imagePath,
    required ScanColorMode colorMode,
    int quarterTurns = 0,
  }) async {
    final raw = await File(imagePath).readAsBytes();
    return Isolate.run(
      () => _processBytes(
        rawBytes: raw,
        colorMode: colorMode,
        quarterTurns: quarterTurns,
        maxDimension: 2400,
        jpegQuality: colorMode == ScanColorMode.blackAndWhite ? 82 : 90,
      ),
    );
  }

  static ProcessedPageImage _processBytes({
    required Uint8List rawBytes,
    required ScanColorMode colorMode,
    required int quarterTurns,
    required int maxDimension,
    required int jpegQuality,
  }) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      return ProcessedPageImage(
        bytes: rawBytes,
        isLandscape: false,
        width: 0,
        height: 0,
      );
    }

    var working = img.bakeOrientation(decoded);

    final turns = ((quarterTurns % 4) + 4) % 4;
    if (turns != 0) {
      working = img.copyRotate(working, angle: turns * 90);
    }

    if (working.width > maxDimension || working.height > maxDimension) {
      if (working.width >= working.height) {
        working = img.copyResize(
          working,
          width: maxDimension,
          interpolation: img.Interpolation.cubic,
        );
      } else {
        working = img.copyResize(
          working,
          height: maxDimension,
          interpolation: img.Interpolation.cubic,
        );
      }
    }

    switch (colorMode) {
      case ScanColorMode.original:
        break;
      case ScanColorMode.enhancedColor:
        working = _applyMagicColor(working);
      case ScanColorMode.grayscale:
        working = _applyEnhancedGrayscale(working);
      case ScanColorMode.blackAndWhite:
        working = _applyAdaptiveBlackAndWhite(working);
    }

    final encoded = Uint8List.fromList(
      img.encodeJpg(working, quality: jpegQuality),
    );
    return ProcessedPageImage(
      bytes: encoded,
      isLandscape: working.width > working.height,
      width: working.width,
      height: working.height,
    );
  }

  /// CamScanner-style Magic Color: flattens paper shadows, whitens background,
  /// sharpens ink, and keeps official blue/red stamps vibrant.
  static img.Image _applyMagicColor(img.Image src) {
    final bg = _estimateBackgroundIllumination(src);
    final out = img.Image(width: src.width, height: src.height);

    for (var y = 0; y < src.height; y++) {
      for (var x = 0; x < src.width; x++) {
        final px = src.getPixel(x, y);
        final bgPx = bg.getPixel(x, y);

        final bgR = math.max(90.0, bgPx.r.toDouble());
        final bgG = math.max(90.0, bgPx.g.toDouble());
        final bgB = math.max(90.0, bgPx.b.toDouble());

        // Divide by local illumination so paper shadows turn evenly crisp white.
        var r = (px.r / bgR) * 255.0;
        var g = (px.g / bgG) * 255.0;
        var b = (px.b / bgB) * 255.0;

        // Apply gentle S-curve contrast boost while protecting ink and stamps.
        r = _magicCurve(r);
        g = _magicCurve(g);
        b = _magicCurve(b);

        // Mild saturation lift so blue ink signatures and red stamps pop.
        final avg = (r + g + b) / 3.0;
        final spread = math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
        if (spread > 18) {
          r = avg + (r - avg) * 1.18;
          g = avg + (g - avg) * 1.18;
          b = avg + (b - avg) * 1.18;
        }

        out.setPixelRgb(
          x,
          y,
          r.clamp(0, 255).round(),
          g.clamp(0, 255).round(),
          b.clamp(0, 255).round(),
        );
      }
    }

    return _lightSharpen(out);
  }

  /// Enhanced grayscale document with shadow leveling and subtle sharpening.
  static img.Image _applyEnhancedGrayscale(img.Image src) {
    final bg = _estimateBackgroundIllumination(src);
    final out = img.Image(width: src.width, height: src.height);

    for (var y = 0; y < src.height; y++) {
      for (var x = 0; x < src.width; x++) {
        final px = src.getPixel(x, y);
        final bgPx = bg.getPixel(x, y);

        final luma = 0.299 * px.r + 0.587 * px.g + 0.114 * px.b;
        final bgLuma = math.max(
          90.0,
          0.299 * bgPx.r + 0.587 * bgPx.g + 0.114 * bgPx.b,
        );

        var v = (luma / bgLuma) * 255.0;
        v = _magicCurve(v, whiteClip: 230, blackLift: 45);
        final c = v.clamp(0, 255).round();
        out.setPixelRgb(x, y, c, c, c);
      }
    }

    return _lightSharpen(out);
  }

  /// Adaptive high-contrast B&W mode that resists uneven lighting and shadows.
  static img.Image _applyAdaptiveBlackAndWhite(img.Image src) {
    final bg = _estimateBackgroundIllumination(src);
    final out = img.Image(width: src.width, height: src.height);

    for (var y = 0; y < src.height; y++) {
      for (var x = 0; x < src.width; x++) {
        final px = src.getPixel(x, y);
        final bgPx = bg.getPixel(x, y);

        final luma = 0.299 * px.r + 0.587 * px.g + 0.114 * px.b;
        final bgLuma = math.max(
          80.0,
          0.299 * bgPx.r + 0.587 * bgPx.g + 0.114 * bgPx.b,
        );

        final ratio = luma / bgLuma;
        // Soft anti-aliased transition so Arabic curves stay crisp instead of jagged.
        final int outVal;
        if (ratio >= 0.86) {
          outVal = 255;
        } else if (ratio <= 0.66) {
          outVal = 0;
        } else {
          outVal = (((ratio - 0.66) / 0.20) * 255.0).round().clamp(0, 255);
        }
        out.setPixelRgb(x, y, outVal, outVal, outVal);
      }
    }

    return out;
  }

  /// Computes a smooth background illumination field by heavily downsampling and blurring.
  static img.Image _estimateBackgroundIllumination(img.Image src) {
    const sampleSize = 64;
    final smallW = src.width >= src.height
        ? sampleSize
        : math.max(12, (sampleSize * src.width / src.height).round());
    final smallH = src.height >= src.width
        ? sampleSize
        : math.max(12, (sampleSize * src.height / src.width).round());

    var small = img.copyResize(
      src,
      width: smallW,
      height: smallH,
      interpolation: img.Interpolation.average,
    );
    // Morphological-like bright smoothing: slightly push dark text away from background estimate.
    small = img.gaussianBlur(small, radius: 5);
    for (var y = 0; y < small.height; y++) {
      for (var x = 0; x < small.width; x++) {
        final p = small.getPixel(x, y);
        // Gentle boost simulates paper white estimate when text density is high.
        small.setPixelRgb(
          x,
          y,
          math.min(255, (p.r * 1.07).round()),
          math.min(255, (p.g * 1.07).round()),
          math.min(255, (p.b * 1.07).round()),
        );
      }
    }
    return img.copyResize(
      small,
      width: src.width,
      height: src.height,
      interpolation: img.Interpolation.linear,
    );
  }

  static double _magicCurve(
    double value, {
    double whiteClip = 236,
    double blackLift = 32,
  }) {
    final normalized = (value - blackLift) / (whiteClip - blackLift);
    return normalized.clamp(0.0, 1.0) * 255.0;
  }

  static img.Image _lightSharpen(img.Image src) {
    return img.convolution(
      src,
      filter: [
        0, -0.35, 0,
        -0.35, 2.4, -0.35,
        0, -0.35, 0,
      ],
      div: 1,
      offset: 0,
    );
  }
}
