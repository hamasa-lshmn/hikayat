import 'package:flutter/services.dart';

/// The hand-off from Android: an album file that arrived on WhatsApp and was
/// tapped. The native side has already copied it to a readable path.
class Incoming {
  static const MethodChannel _ch = MethodChannel('hikayat/intent');

  static Future<String?> takeInitial() async {
    try {
      return await _ch.invokeMethod<String>('getIncomingFile');
    } catch (_) {
      return null;
    }
  }

  static void listen(void Function(String path) onFile) {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'incomingFile') {
        final path = call.arguments as String?;
        if (path != null && path.isNotEmpty) onFile(path);
      }
      return null;
    });
  }
}
