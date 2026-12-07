import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimens.dart';
import '../../../../core/widgets/saku_buttons.dart';
import '../widgets/onboarding_illustration.dart';

/// Warna latar belakang yang disampling persis dari tepi aset `welcome_clay_hero.png`
/// agar ilustrasi 3D clay menyatu tanpa garis batas kotak.
const Color _kWelcomeCanvas = Color(0xFFDFEEEB);

/// Figma "1 · Awalan SakuSkill" — header gelombang emerald dengan banner tulisan
/// merek terpadu (tanpa ikon mengambang), ilustrasi clay stabil tanpa scroll
/// melayang, serta dock tombol Masuk/Daftar.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;

    Widget buildBrandBanner() => Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'sakuskill.',
                style: TextStyle(
                  fontSize: 32,
                  height: 36 / 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                  color: Colors.white,
                  shadows: [
                    Shadow(
                      color: Color(0x38004D36),
                      offset: Offset(0, 2),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.45),
                        width: 1,
                      ),
                    ),
                    child: const Text(
                      'Marketplace Jasa & Smart Barter di Sekitarmu',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.1,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

    Widget buildActionDock() => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xE6FFFFFF),
                      Color(0xCCF3FBF8),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.92),
                    width: 1.5,
                  ),
                  boxShadow: AppShadows.floatingDock,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    SakuButton(
                      key: const Key('welcome-login'),
                      label: 'Masuk ke Akun Anda',
                      onPressed: () =>
                          Navigator.of(context).pushNamed(AppRoutes.login),
                    ),
                    SakuButton(
                      key: const Key('welcome-register'),
                      label: 'Daftar Akun Baru',
                      variant: SakuButtonVariant.outline,
                      onPressed: () =>
                          Navigator.of(context).pushNamed(AppRoutes.register),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    return Scaffold(
      backgroundColor: _kWelcomeCanvas,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SizedBox(
              height: topInset + 168,
              width: double.infinity,
              child: const CustomPaint(
                painter: _WelcomeWavePainter(),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompactHeight = constraints.maxHeight < 580;
                if (isCompactHeight) {
                  return SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: Column(
                      children: [
                        buildBrandBanner(),
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: OnboardingIllustration(
                            backgroundColor: _kWelcomeCanvas,
                          ),
                        ),
                        buildActionDock(),
                      ],
                    ),
                  );
                }

                return Column(
                  children: [
                    buildBrandBanner(),
                    const Expanded(
                      child: Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: OnboardingIllustration(
                            backgroundColor: _kWelcomeCanvas,
                          ),
                        ),
                      ),
                    ),
                    buildActionDock(),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomeWavePainter extends CustomPainter {
  const _WelcomeWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final backPath = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.78)
      ..cubicTo(
        w * 0.72,
        h * 0.56,
        w * 0.34,
        h * 1.04,
        0,
        h * 0.80,
      )
      ..close();

    final backPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0x4500A870),
          Color(0x3852D6AC),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(backPath, backPaint);

    final frontPath = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.62)
      ..cubicTo(
        w * 0.72,
        h * 0.96,
        w * 0.30,
        h * 0.54,
        0,
        h * 0.74,
      )
      ..close();

    final frontPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          AppColors.primaryPressed,
          AppColors.primary,
          Color(0xFF5AD8AF),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(frontPath, frontPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
