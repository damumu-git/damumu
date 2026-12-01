import 'package:image_picker/image_picker.dart';

Future<void> validatePickedImage(XFile file, {bool allowHeic = false}) async {
  const limit = 128 * 1024 * 1024;
  final length = await file.length();
  if (length > limit) throw const FormatException('largePhotoProcessingFailed');
  if (length < 12) throw const FormatException('invalidImage');
  final header = await file.openRead(0, 12).expand((chunk) => chunk).toList();
  bool matches(int offset, List<int> signature) =>
      header.length >= offset + signature.length &&
      List.generate(
        signature.length,
        (i) => header[offset + i] == signature[i],
      ).every((matches) => matches);
  final jpeg = matches(0, const [255, 216, 255]);
  final png = matches(0, const [137, 80, 78, 71, 13, 10, 26, 10]);
  final webp = matches(0, 'RIFF'.codeUnits) && matches(8, 'WEBP'.codeUnits);
  final heic =
      allowHeic &&
      matches(4, 'ftyp'.codeUnits) &&
      [
        'heic',
        'heix',
        'hevc',
        'hevx',
        'mif1',
        'msf1',
      ].any((brand) => matches(8, brand.codeUnits));
  if (!jpeg && !png && !webp && !heic) {
    throw const FormatException('invalidImage');
  }
}
