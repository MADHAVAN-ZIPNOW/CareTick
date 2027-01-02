import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Cuts away the table or floor around a page. [box] is left, top, right and
/// bottom of the paper as parts of the photo. A doubtful box changes nothing,
/// so that writing is never cut off.
Uint8List trimToPage((Uint8List, List<double>) input) {
  final (bytes, box) = input;
  if (box.length != 4) return bytes;
  // A little margin, in case the box is tight.
  double at(double v, double by) => (v + by).clamp(0.0, 1.0);
  final left = at(box[0], -0.02), top = at(box[1], -0.02);
  final right = at(box[2], 0.02), bottom = at(box[3], 0.02);
  if (right - left < 0.4 || bottom - top < 0.4) return bytes;
  final picture = img.decodeImage(bytes);
  if (picture == null) return bytes;
  return img.encodeJpg(
    img.copyCrop(
      picture,
      x: (left * picture.width).round(),
      y: (top * picture.height).round(),
      width: ((right - left) * picture.width).round(),
      height: ((bottom - top) * picture.height).round(),
    ),
    quality: 88,
  );
}
