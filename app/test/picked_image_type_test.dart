import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:zaihandazi/picked_image_type.dart';

void main() {
  XFile file(List<int> bytes) =>
      XFile.fromData(Uint8List.fromList(bytes), name: 'test.jpg');

  test('checks the image header even when the filename says JPEG', () async {
    await validatePickedImage(file([255, 216, 255, ...List.filled(9, 0)]));
    await expectLater(
      validatePickedImage(file('not an image file'.codeUnits)),
      throwsFormatException,
    );
    await expectLater(validatePickedImage(file([255, 216])), throwsFormatException);
  });

  test('HEIC requires a native crop path that can decode it', () async {
    final heic = file([0, 0, 0, 20, ...'ftypheic'.codeUnits]);
    await validatePickedImage(heic, allowHeic: true);
    await expectLater(validatePickedImage(heic), throwsFormatException);
  });
}
