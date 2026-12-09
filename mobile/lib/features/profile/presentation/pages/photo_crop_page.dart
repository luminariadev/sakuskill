import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/saku_buttons.dart';

/// Layar crop foto profil: area lingkaran 1:1, bisa digeser & dicubit.
///
/// Mengembalikan PNG persegi berukuran [outputSize] px (null bila batal),
/// supaya foto tetap kecil untuk disimpan sebagai data URI.
class PhotoCropPage extends StatefulWidget {
  const PhotoCropPage({super.key, required this.image, this.outputSize = 320});

  final Uint8List image;
  final int outputSize;

  /// Buka layar crop; hasil null bila pengguna membatalkan.
  static Future<Uint8List?> open(BuildContext context, Uint8List image) =>
      Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(builder: (_) => PhotoCropPage(image: image)),
      );

  @override
  State<PhotoCropPage> createState() => _PhotoCropPageState();
}

class _PhotoCropPageState extends State<PhotoCropPage> {
  final _controller = CropController();
  bool _cropping = false;

  Future<void> _onCropped(CropResult result) async {
    switch (result) {
      case CropSuccess(:final croppedImage):
        final small = await _resize(croppedImage, widget.outputSize);
        if (mounted) Navigator.of(context).pop(small);
      case CropFailure():
        if (!mounted) return;
        setState(() => _cropping = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Foto gagal dipotong. Coba foto lain.')),
        );
    }
  }

  /// Perkecil hasil crop ke [size]×[size] lalu simpan sebagai PNG.
  static Future<Uint8List> _resize(Uint8List bytes, int size) async {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: size,
      targetHeight: size,
    );
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    return data!.buffer.asUint8List();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text(
          'Sesuaikan Foto',
          // Tema aplikasi memberi judul gelap; di latar hitam harus putih.
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Crop(
                key: const Key('photo-crop'),
                image: widget.image,
                controller: _controller,
                onCropped: _onCropped,
                aspectRatio: 1,
                withCircleUi: true,
                interactive: true,
                baseColor: Colors.black,
                maskColor: Colors.black.withValues(alpha: 0.6),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Text(
                'Geser dan cubit untuk mengatur posisi foto.',
                style: TextStyle(color: AppColors.bannerBody, fontSize: 12),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: SakuButton(
                key: const Key('photo-crop-done'),
                label: _cropping ? 'Memproses…' : 'Gunakan Foto',
                onPressed: _cropping
                    ? null
                    : () {
                        setState(() => _cropping = true);
                        _controller.crop();
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
