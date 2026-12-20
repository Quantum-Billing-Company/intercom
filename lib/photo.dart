import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'strings.dart';

/// A square JPEG of at most [size] pixels from any picture, or null when it
/// can't be read.
Uint8List? squareJpeg(Uint8List bytes, {int size = 320}) {
  final src = img.decodeImage(bytes);
  if (src == null) return null;
  final o = img.bakeOrientation(src);
  final side = o.width < o.height ? o.width : o.height;
  final crop = img.copyCrop(o, x: (o.width - side) ~/ 2, y: (o.height - side) ~/ 2, width: side, height: side);
  final out =
      side > size ? img.copyResize(crop, width: size, height: size, interpolation: img.Interpolation.average) : crop;
  return Uint8List.fromList(img.encodeJpg(out, quality: 82));
}

bool get canTakePhoto => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Asks where the picture comes from and returns it ready to use. Returns
/// an empty list when the user chose to remove the picture, and null when
/// nothing changed.
Future<Uint8List?> pickPhoto(BuildContext context, {bool hasPhoto = false}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (canTakePhoto)
          ListTile(
            leading: const Icon(Icons.photo_camera_rounded),
            title: Text(tr('take_photo')),
            onTap: () => Navigator.pop(c, 'camera'),
          ),
        ListTile(
          leading: const Icon(Icons.photo_library_rounded),
          title: Text(tr('choose_photo')),
          onTap: () => Navigator.pop(c, 'gallery'),
        ),
        if (hasPhoto)
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded),
            title: Text(tr('remove_photo')),
            onTap: () => Navigator.pop(c, 'remove'),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (choice == null) return null;
  if (choice == 'remove') return Uint8List(0);
  try {
    final f = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 1200,
      maxHeight: 1200,
    );
    if (f == null) return null;
    final bytes = await f.readAsBytes();
    return await compute(squareJpeg, bytes);
  } catch (e) {
    debugPrint('photo: $e');
    return null;
  }
}
