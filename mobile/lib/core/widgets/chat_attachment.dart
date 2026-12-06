import 'dart:convert';
import 'dart:typed_data';

/// Lampiran pada pesan chat (foto atau dokumen), dikirim sebagai data URI
/// base64. Kontrak: docs/KONTRAK_CHAT_LAMPIRAN_ONLINE.md.
class ChatAttachment {
  const ChatAttachment({
    required this.name,
    required this.mime,
    required this.size,
    this.dataUri,
  });

  /// Batas ukuran file asli (body JSON server maks 2 MB; base64 ±33% lebih besar).
  static const int maxBytes = 1400000;

  /// MIME yang diterima server.
  static const Map<String, String> mimeByExtension = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'pdf': 'application/pdf',
    'doc': 'application/msword',
    'docx':
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx':
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'zip': 'application/zip',
    'txt': 'text/plain',
  };

  /// Ekstensi dokumen untuk pemilih file (gambar lewat galeri/kamera).
  static const List<String> documentExtensions = [
    'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'zip', 'txt',
  ];

  final String name;
  final String mime;
  final int size;

  /// `data:<mime>;base64,...`; null bila server tidak mengirim isinya.
  final String? dataUri;

  bool get isImage => mime.startsWith('image/');

  /// MIME dari nama file; null bila tipe tidak didukung.
  static String? mimeFor(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0) return null;
    return mimeByExtension[fileName.substring(dot + 1).toLowerCase()];
  }

  factory ChatAttachment.fromBytes({
    required String name,
    required String mime,
    required Uint8List bytes,
  }) =>
      ChatAttachment(
        name: name,
        mime: mime,
        size: bytes.length,
        dataUri: 'data:$mime;base64,${base64Encode(bytes)}',
      );

  /// Dari respons server (`lampiran: {...}`); null bila tidak ada lampiran.
  static ChatAttachment? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['nama']?.toString();
    final mime = json['tipe']?.toString();
    if (name == null || mime == null) return null;
    return ChatAttachment(
      name: name,
      mime: mime,
      size: int.tryParse('${json['ukuran'] ?? 0}') ?? 0,
      dataUri: json['data']?.toString(),
    );
  }

  Map<String, Object?> toJson() => {
        'nama': name,
        'tipe': mime,
        'ukuran': size,
        'data': dataUri,
      };

  /// Isi file hasil decode data URI; null bila tidak ada atau rusak.
  Uint8List? get bytes {
    final uri = dataUri;
    if (uri == null) return null;
    final comma = uri.indexOf(',');
    if (comma < 0) return null;
    try {
      return base64Decode(uri.substring(comma + 1));
    } on FormatException {
      return null;
    }
  }

  /// "245 KB", "1,2 MB".
  String get sizeLabel {
    if (size >= 1000000) {
      return '${(size / 1000000).toStringAsFixed(1).replaceAll('.', ',')} MB';
    }
    return '${(size / 1000).ceil()} KB';
  }
}
