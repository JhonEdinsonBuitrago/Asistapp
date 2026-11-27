import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

class JustificationEvidence {
  const JustificationEvidence({required this.bytes, required this.fileName});

  final Uint8List bytes;
  final String fileName;

  int get sizeBytes => bytes.lengthInBytes;

  String get mimeType => 'image/jpeg';

  String get formattedSize => '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
}

class JustificationEvidenceService {
  final ImagePicker _picker = ImagePicker();

  static const int maxOriginalBytes = 5 * 1024 * 1024;
  static const int maxCompressedBytes = 300 * 1024;

  /// Selecciona una imagen desde la galería o cámara.
  Future<JustificationEvidence?> pick({required ImageSource source}) async {
    final file = await _picker.pickImage(source: source);

    if (file == null) return null;

    final extension = file.name.split('.').last.toLowerCase();

    if (!['jpg', 'jpeg', 'png'].contains(extension)) {
      throw FormatException('Solo se permiten imágenes JPG, JPEG o PNG.');
    }

    final originalSize = await file.length();

    if (originalSize > maxOriginalBytes) {
      throw FormatException('La imagen no puede superar los 5 MB.');
    }

    final originalBytes = await file.readAsBytes();

    if (originalBytes.isEmpty ||
        originalBytes.lengthInBytes > maxOriginalBytes) {
      throw FormatException('La imagen está vacía o supera los 5 MB.');
    }

    final compressed = await compute(compressJustificationImage, originalBytes);

    final baseName = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '');

    return JustificationEvidence(bytes: compressed, fileName: '$baseName.jpg');
  }
}

/// Comprime la imagen sin alterar sus proporciones.
Uint8List compressJustificationImage(Uint8List bytes) {
  final isJpeg =
      bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF;

  final isPng =
      bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A;

  if (!isJpeg && !isPng) {
    throw FormatException('El contenido no corresponde a una imagen válida.');
  }

  final decoded = img.decodeImage(bytes);

  if (decoded == null) {
    throw FormatException('No se pudo procesar la imagen seleccionada.');
  }

  if (decoded.width * decoded.height > 40000000) {
    throw FormatException('La resolución de la imagen es demasiado alta.');
  }

  var image = img.bakeOrientation(decoded);

  const dimensions = [1800, 1600, 1400, 1200, 1000];
  const qualities = [90, 80, 70, 60, 50];

  for (final dimension in dimensions) {
    if (image.width > dimension || image.height > dimension) {
      image = image.width >= image.height
          ? img.copyResize(
              image,
              width: dimension,
              interpolation: img.Interpolation.average,
            )
          : img.copyResize(
              image,
              height: dimension,
              interpolation: img.Interpolation.average,
            );
    }

    for (final quality in qualities) {
      final result = img.encodeJpg(image, quality: quality);

      if (result.lengthInBytes <=
          JustificationEvidenceService.maxCompressedBytes) {
        return result;
      }
    }
  }

  throw FormatException(
    'No fue posible comprimir la imagen. '
    'Intenta seleccionar otra fotografía.',
  );
}
