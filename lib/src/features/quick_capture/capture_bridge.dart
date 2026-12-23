import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'capture_model.dart';

class QuickCaptureBridge {
  static const _channel = MethodChannel('dev.pavelvault/quick_capture');

  bool get available => Platform.isAndroid;

  void listen(VoidCallback? onAvailable) {
    if (!available) return;
    _channel.setMethodCallHandler(
      onAvailable == null
          ? null
          : (call) async {
              if (call.method == 'captureAvailable') onAvailable();
            },
    );
  }

  Future<CaptureRequest?> peek() async {
    if (!available) return null;
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'peekCapture',
      );
      return CaptureRequest.fromMap(result);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> acknowledge(String id) async {
    if (!available) return false;
    try {
      return await _channel.invokeMethod<bool>('ackCapture', {'id': id}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> startQrScanner() => _channel.invokeMethod<void>('scanQr');
}
