import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads the app's font and Material Icons, so layouts are measured with the
/// real glyphs instead of the test font's wide boxes.
Future<void> loadFonts() async {
  final cairo = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo.ttf'));
  await cairo.load();
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final f = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (f.existsSync()) {
      final icons = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      await icons.load();
    }
  }
}

/// Saves what is on screen to `$SNAP_DIR/name.png` when SNAP_DIR is set
/// (for looking at layouts while working on them).
Future<void> snap(WidgetTester t, String name) async {
  final dir = Platform.environment['SNAP_DIR'];
  if (dir == null) return;
  // Pictures decode outside the fake clock.
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
  await t.pump();
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await t.pump();
  final render = t.binding.renderViews.first;
  // ignore: invalid_use_of_protected_member
  final layer = render.debugLayer! as OffsetLayer;
  await t.runAsync(() async {
    final img = await layer.toImage(render.paintBounds, pixelRatio: 1);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}
