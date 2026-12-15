import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../widgets/chat_attachment.dart';

/// Handler untuk mengunduh, membuka, dan menyalin lampiran chat.
class AttachmentHandler {
  AttachmentHandler._();

  static const MethodChannel _channel =
      MethodChannel('com.example.sakuskill/attachments');

  @visibleForTesting
  static Future<String?> Function(ChatAttachment attachment)? debugSaveOverride;

  @visibleForTesting
  static Future<bool> Function(ChatAttachment attachment)? debugOpenOverride;

  static Future<String> saveToDownloads(ChatAttachment attachment) async {
    final override = debugSaveOverride;
    if (override != null) {
      final res = await override(attachment);
      return res ?? 'Download/SakuSkill/${attachment.name}';
    }
    final bytes = attachment.bytes;
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Isi lampiran tidak tersedia untuk diunduh.');
    }
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'saveToDownloads',
      <String, Object?>{
        'fileName': attachment.name,
        'mimeType': attachment.mime,
        'bytes': Uint8List.fromList(bytes),
      },
    );
    return res?['location']?.toString() ?? 'Download/SakuSkill/${attachment.name}';
  }

  static Future<bool> openFile(ChatAttachment attachment) async {
    final override = debugOpenOverride;
    if (override != null) {
      return override(attachment);
    }
    final bytes = attachment.bytes;
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Isi lampiran tidak tersedia untuk dibuka.');
    }
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'openFile',
      <String, Object?>{
        'fileName': attachment.name,
        'mimeType': attachment.mime,
        'bytes': Uint8List.fromList(bytes),
      },
    );
    return res?['opened'] == true;
  }
}
