import 'package:image_picker/image_picker.dart';

import 'vision_line_extractor.dart';

/// Production [VisionImagePicker] backed by `image_picker: 1.2.4`.
///
/// Android supports both camera and gallery (Photo Picker). Windows opens the
/// native file dialog when `gallery` or `file` is requested; camera is rejected
/// with a clear Persian error on unsupported platforms.
class PlatformVisionImagePicker implements VisionImagePicker {
  PlatformVisionImagePicker({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<PickedVisionImage?> pick(VisionImagePickSource source) async {
    final imageSource = switch (source) {
      VisionImagePickSource.camera => ImageSource.camera,
      VisionImagePickSource.gallery => ImageSource.gallery,
      VisionImagePickSource.file => ImageSource.gallery,
    };
    try {
      final file = await _picker.pickImage(source: imageSource);
      if (file == null) return null;
      final bytes = await file.readAsBytes();
      return PickedVisionImage(name: file.name, bytes: bytes);
    } on VisionLineException {
      rethrow;
    } catch (e) {
      throw VisionLineException(
        source == VisionImagePickSource.camera
            ? 'دسترسی به دوربین ناموفق بود.'
            : 'انتخاب فایل تصویر ناموفق بود.',
        detail: e.toString(),
      );
    }
  }
}
