import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'window_file.dart';

Future<PickAnswer> pickFilesIn(
  BuildContext context, {
  required bool multiple,
  required List<String> accept,
}) async => const PickRefused();

Future<bool> openLinkIn(BuildContext context, Uri address) async => false;

Future<bool> openLinkWhenIn(BuildContext context, Future<Uri> address) async =>
    false;

Future<SaveAnswer> saveFileIn(
  BuildContext context, {
  required String name,
  required Uint8List bytes,
  required String? mimeType,
  required String? folder,
}) async => const SaveRefused();
