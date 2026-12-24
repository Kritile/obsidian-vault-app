import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../core/vault/life_hub.dart';

typedef LifeLogCsvSaver = Future<String?> Function(Uint8List bytes);

Future<void> showLifeLogExport(BuildContext context, Iterable<LifeEvent> events, {
  required int visibleCount, required bool Function() isCurrent,
  LifeLogCsvSaver? save,
}) async => throw UnimplementedError();
