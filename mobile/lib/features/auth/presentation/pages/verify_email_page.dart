import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/di/app_dependencies.dart';
import '../../../../core/motion/saku_motion.dart';
import '../../../../core/navigation/app_router.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/state/account_finance_store.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/saku_buttons.dart';
import '../../../../core/widgets/saku_form.dart';
import '../../../../core/widgets/saku_screen.dart';

/// Argumen rute [AppRoutes.verifyEmail].
class VerifyEmailArgs {
  const VerifyEmailArgs({
    required this.email,
    this.fromRegister = true,
    this.resendAfterSeconds = 60,
  });

  final String email;

  /// true → setelah berhasil ke Lengkapi Profil; false (dari Login) → Beranda.
  final bool fromRegister;
  final int resendAfterSeconds;
}

/// Masukkan kode 6 digit yang dikirim ke email (docs/KONTRAK_VERIFIKASI_EMAIL.md).
class VerifyEmailPage extends StatefulWidget {
  const VerifyEmailPage({super.key, required this.args});

  final VerifyEmailArgs args;

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  final _code = TextEditingController();
  Timer? _timer;
  int _wait = 0;
  bool _busy = false;
  bool _resending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startCountdown(widget.args.resendAfterSeconds);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _startCountdown(int seconds) {
    _timer?.cancel();
    setState(() => _wait = seconds);
    if (seconds <= 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Masukkan 6 digit kode dari email.');
      return;
    }
    if (_busy) return;
    final auth = AppScope.of(context).authRepository;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await auth.verifyEmail(email: widget.args.email, code: code);
      AccountFinanceStore.instance.resetForLogout();
      SakuMotion.tick();
      navigator.pushNamedAndRemoveUntil(
        widget.args.fromRegister ? AppRoutes.profileSetup : AppRoutes.shell,
        (_) => false,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = switch (e.code) {
            'KODE_SALAH' => 'Kode salah. Periksa lagi email Anda.',
            'KODE_KEDALUWARSA' =>
              'Kode sudah tidak berlaku. Tekan "Kirim ulang kode".',
            'EMAIL_SUDAH_TERVERIFIKASI' =>
              'Email sudah terverifikasi. Silakan masuk.',
            _ => e.isConnectivity
                ? e.message
                : 'Kode belum bisa diperiksa. Coba lagi.',
          });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    if (_wait > 0 || _resending) return;
    final auth = AppScope.of(context).authRepository;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _resending = true);
    try {
      final wait = await auth.resendEmailCode(email: widget.args.email);
      if (!mounted) return;
      _startCountdown(wait);
      messenger.showSnackBar(
        SnackBar(content: Text('Kode baru dikirim ke ${widget.args.email}.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 429) {
        _startCountdown(60);
      } else {
        messenger.showSnackBar(
          SnackBar(content: Text(e.isConnectivity ? e.message : 'Kode gagal dikirim ulang.')),
        );
      }
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SakuScreen(
      showBack: true,
      gap: 14,
      children: [
        const Text('Verifikasi Email', style: AppTypography.pageTitle),
        Text.rich(
          TextSpan(
            style: AppTypography.body,
            children: [
              const TextSpan(text: 'Kami mengirim kode 6 digit ke '),
              TextSpan(
                text: widget.args.email,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const TextSpan(
                text: '. Kode berlaku 10 menit. Cek juga folder Spam.',
              ),
            ],
          ),
        ),
        SakuTextField(
          fieldKey: const Key('verify-code'),
          controller: _code,
          label: 'Kode Verifikasi',
          hint: '6 digit angka',
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          maxLength: 6,
          errorText: _error,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (v) {
            if (_error != null) setState(() => _error = null);
            if (v.length == 6) _verify();
          },
        ),
        SakuButton(
          key: const Key('verify-submit'),
          label: _busy ? 'Memeriksa…' : 'Verifikasi',
          onPressed: _busy ? null : _verify,
        ),
        Center(
          child: TextButton(
            key: const Key('verify-resend'),
            onPressed: _wait > 0 || _resending ? null : _resend,
            child: Text(
              _wait > 0
                  ? 'Kirim ulang kode dalam $_wait detik'
                  : (_resending ? 'Mengirim…' : 'Kirim ulang kode'),
            ),
          ),
        ),
      ],
    );
  }
}
