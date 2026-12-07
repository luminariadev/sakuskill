import '../../../core/domain/status.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/storage/session_store.dart';

/// Akses autentikasi (FE-01..FE-04). Implementasi menyimpan sesi ke
/// [SessionStore] sehingga token otomatis dipakai [ApiClient].
///
/// Error dilempar sebagai [ApiException]:
/// - `INVALID_CREDENTIALS` (401) → pesan generik di Login (FR-05)
/// - `VALIDATION_ERROR` (422) → `fieldErrors` dengan kunci `nama`, `email`,
///   `kata_sandi`
/// - `EMAIL_ALREADY_EXISTS` (409) → pesan di field email
/// - `EMAIL_NOT_VERIFIED` (403, login) → buka layar verifikasi email
///
/// Verifikasi email: docs/KONTRAK_VERIFIKASI_EMAIL.md.
abstract class AuthRepository {
  Future<AuthSession> login({required String email, required String password});

  Future<AuthSession> register({
    required String name,
    required String email,
    required String password,
    String? bio,
    String? userCategory,
    String? nim,
    String? major,
    String? campus,
  });

  /// Selalu menghapus sesi lokal, walau server tidak bisa dihubungi.
  Future<void> logout();

  /// Tukar kode 6 digit dari email dengan sesi login.
  Future<AuthSession> verifyEmail({required String email, required String code});

  /// Kirim ulang kode; mengembalikan jeda (detik) sebelum boleh minta lagi.
  Future<int> resendEmailCode({required String email});
}

/// Dilempar `register()` bila server meminta verifikasi email lebih dulu
/// (respons tanpa token, `perlu_verifikasi_email: true`).
class EmailVerificationRequired implements Exception {
  const EmailVerificationRequired(this.email, {this.resendAfterSeconds = 60});

  final String email;
  final int resendAfterSeconds;

  /// Kode error login untuk email yang belum diverifikasi.
  static const String loginErrorCode = 'EMAIL_NOT_VERIFIED';
}

/// `POST /auth/login`, `/auth/register`, `/auth/logout` (API_CONTRACT §Auth).
class ApiAuthRepository implements AuthRepository {
  ApiAuthRepository(this._api, this._session);

  final ApiClient _api;
  final SessionStore _session;

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final res = await _api.post(
      '/auth/login',
      body: {'email': email.trim(), 'kata_sandi': password},
    );
    return _store(res);
  }

  @override
  Future<AuthSession> register({
    required String name,
    required String email,
    required String password,
    String? bio,
    String? userCategory,
    String? nim,
    String? major,
    String? campus,
  }) async {
    final isStudent = (userCategory ?? 'Mahasiswa') == 'Mahasiswa';
    final res = await _api.post(
      '/auth/register',
      body: {
        'nama': name.trim(),
        'email': email.trim(),
        'kata_sandi': password,
        if (userCategory != null) 'kategori_pengguna': userCategory,
        if (isStudent && nim != null && nim.trim().isNotEmpty)
          'nim': nim.trim(),
        if (isStudent && major != null && major.trim().isNotEmpty)
          'jurusan': major.trim(),
        if (isStudent && campus != null && campus.trim().isNotEmpty)
          'asal_kampus': campus.trim(),
        if (bio != null && bio.trim().isNotEmpty) 'deskripsi_profil': bio.trim(),
      },
    );
    // Server dengan verifikasi email tidak mengirim token saat daftar.
    final data = res.data;
    if (data is Map<String, dynamic> && data['perlu_verifikasi_email'] == true) {
      throw EmailVerificationRequired(
        (data['email'] ?? email).toString().trim(),
        resendAfterSeconds:
            int.tryParse('${data['kirim_ulang_dalam_detik'] ?? 60}') ?? 60,
      );
    }
    return _store(res);
  }

  @override
  Future<AuthSession> verifyEmail({
    required String email,
    required String code,
  }) async {
    final res = await _api.post(
      '/auth/email/verify',
      body: {'email': email.trim(), 'kode': code.trim()},
    );
    return _store(res);
  }

  @override
  Future<int> resendEmailCode({required String email}) async {
    final res = await _api.post(
      '/auth/email/resend',
      body: {'email': email.trim()},
    );
    final data = res.data;
    return data is Map<String, dynamic>
        ? int.tryParse('${data['kirim_ulang_dalam_detik'] ?? 60}') ?? 60
        : 60;
  }

  @override
  Future<void> logout() async {
    try {
      // Mencabut token di server (revoked_tokens). Gagal jaringan tidak
      // boleh menahan pengguna tetap login di perangkat.
      await _api.post('/auth/logout');
    } on ApiException {
      // diabaikan
    } finally {
      await _session.clear();
    }
  }

  Future<AuthSession> _store(ApiResponse res) async {
    final AuthSession session;
    try {
      session = AuthSession.fromJson(res.dataMap);
    } on TypeError {
      throw ApiException.invalidResponse(statusCode: res.statusCode);
    }
    await _session.save(session);
    return session;
  }
}

/// Mode demo/offline (`USE_MOCK_DATA`, widget test): tanpa jaringan.
/// Sandi < 8 karakter dianggap salah agar alur error Login tetap bisa
/// didemokan.
class DemoAuthRepository implements AuthRepository {
  DemoAuthRepository(this._session);

  final SessionStore _session;

  static const _minPassword = 8;

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    if (password.length < _minPassword) {
      throw const ApiException(
        code: 'INVALID_CREDENTIALS',
        message: 'Email atau kata sandi tidak sesuai.',
        statusCode: 401,
      );
    }
    return _save(name: 'Salma Nur Oktavia', email: email);
  }

  @override
  Future<AuthSession> register({
    required String name,
    required String email,
    required String password,
    String? bio,
    String? userCategory,
    String? nim,
    String? major,
    String? campus,
  }) =>
      _save(
        name: name,
        email: email,
        userCategory: userCategory ?? 'Mahasiswa',
        nim: nim,
        major: major,
        campus: campus,
      );

  @override
  Future<void> logout() => _session.clear();

  /// Kode demo: 123456.
  static const demoCode = '123456';

  @override
  Future<AuthSession> verifyEmail({
    required String email,
    required String code,
  }) async {
    if (code.trim() != demoCode) {
      throw const ApiException(
        code: 'KODE_SALAH',
        message: 'Kode verifikasi salah.',
        statusCode: 400,
      );
    }
    return _save(name: 'Pengguna SakuSkill', email: email);
  }

  @override
  Future<int> resendEmailCode({required String email}) async => 60;

  Future<AuthSession> _save({
    required String name,
    required String email,
    String userCategory = 'Mahasiswa',
    String? nim,
    String? major,
    String? campus,
  }) async {
    final session = AuthSession(
      token: 'demo-token',
      user: SessionUser(
        id: 'demo-user',
        name: name.trim(),
        email: email.trim(),
        verification: VerificationStatus.unverified,
        userCategory: userCategory,
        nim: nim?.trim(),
        major: major?.trim(),
        campus: campus?.trim(),
      ),
    );
    await _session.save(session);
    return session;
  }
}
