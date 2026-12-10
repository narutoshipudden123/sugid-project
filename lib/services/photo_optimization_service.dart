import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../config/constants.dart';

class PhotoOptimizationService {
  const PhotoOptimizationService._();

  static const List<(int, int, int)> _attempts = [
    (1920, 1080, 85),
    (1920, 1080, 75),
    (1920, 1080, 60),
    (1600, 900, 60),
    (1280, 720, 55),
    (1024, 576, 45),
  ];

  static Future<Uint8List> optimizeBytes(Uint8List sourceBytes) async {
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) {
      throw const PhotoOptimizationException(
        'The selected file is not a readable image.',
      );
    }

    for (final attempt in _attempts) {
      final resized = img.copyResize(
        decoded,
        width: math.min(decoded.width, attempt.$1),
        height: math.min(decoded.height, attempt.$2),
        maintainAspect: true,
      );
      final bytes = Uint8List.fromList(
        img.encodeJpg(resized, quality: attempt.$3),
      );
      if (bytes.length < AppConstants.maxPhotoEvidenceSizeBytes) {
        return bytes;
      }
    }

    throw const PhotoOptimizationException(
      'This image could not be reduced below the 5 MB upload limit.',
    );
  }
}

class PhotoOptimizationException implements Exception {
  const PhotoOptimizationException(this.message);

  final String message;

  @override
  String toString() => message;
}
