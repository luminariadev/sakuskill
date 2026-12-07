import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/domain/status.dart';
import '../../../core/storage/session_store.dart' as secure;

/// Menyimpan token JWT dan identitas pengguna aktif di memori sesi aplikasi,
/// serta mensinkronkan ke [secure.SessionStore] jika diaktifkan di [bind]/[restore].
class AuthSession {
  AuthSession._();

  static final AuthSession instance = AuthSession._();

  final StreamController<void> _unauthorizedController =
      StreamController<void>.broadcast();
  Stream<void> get onUnauthorized => _unauthorizedController.stream;

  secure.SessionStore? _store;
  VoidCallback? _storeListener;
  String? accessToken;
  String? userId;
  String? get id => userId;
  String? fullName;
  String? email;
  String? role;
  String? photoUrl;
  String? verificationStatus;
  String userCategory = 'Mahasiswa';
  String? nim;
  String? major;
  String? campus;
  final ValueNotifier<String?> photoUrlNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<String?> verificationNotifier =
      ValueNotifier<String?>(null);

  String? get userName => fullName;
  String? get userEmail => email;
  String? get userRole => role;

  bool get isLoggedIn => accessToken != null && accessToken!.isNotEmpty;
  bool get isProvider => role == 'Penyedia Jasa';

  void _setPhoto(String? value) {
    final clean = (value != null && value.trim().isNotEmpty) ? value.trim() : null;
    photoUrl = clean;
    photoUrlNotifier.value = clean;
  }

  void _applySecure(secure.AuthSession? saved) {
    if (saved == null) {
      accessToken = null;
      userId = null;
      fullName = null;
      email = null;
      role = null;
      verificationStatus = null;
      verificationNotifier.value = null;
      userCategory = 'Mahasiswa';
      nim = null;
      major = null;
      campus = null;
      _setPhoto(null);
      return;
    }
    accessToken = saved.token;
    userId = saved.user.id.isNotEmpty ? saved.user.id : null;
    fullName = saved.user.name.isNotEmpty ? saved.user.name : null;
    email = saved.user.email.isNotEmpty ? saved.user.email : null;
    role ??= 'Mahasiswa Dual-Mode';
    verificationStatus = saved.user.verification.apiValue;
    verificationNotifier.value = verificationStatus;
    userCategory = saved.user.userCategory;
    nim = saved.user.nim;
    major = saved.user.major;
    campus = saved.user.campus;
    _setPhoto(saved.user.photoUrl);
  }

  void updateAcademicIdentity({
    String? category,
    String? userNim,
    String? userMajor,
    String? userCampus,
  }) {
    if (category != null && category.trim().isNotEmpty) {
      userCategory = category.trim();
    }
    if (userNim != null) nim = userNim.trim().isEmpty ? null : userNim.trim();
    if (userMajor != null) {
      major = userMajor.trim().isEmpty ? null : userMajor.trim();
    }
    if (userCampus != null) {
      campus = userCampus.trim().isEmpty ? null : userCampus.trim();
    }
  }

  void updateVerificationStatus(String? status) {
    final clean =
        (status != null && status.trim().isNotEmpty) ? status.trim() : null;
    if (clean == null || clean == verificationStatus) return;
    verificationStatus = clean;
    verificationNotifier.value = clean;
    final store = _store;
    final token = accessToken;
    if (store == null || token == null || token.isEmpty) return;
    final current = store.session.value;
    final parsed = VerificationStatus.tryParse(clean) ??
        current?.user.verification ??
        VerificationStatus.unverified;
    final updatedSession = secure.AuthSession(
      token: current?.token ?? token,
      user: secure.SessionUser(
        id: userId ?? current?.user.id ?? '',
        name: fullName ?? current?.user.name ?? '',
        email: email ?? current?.user.email ?? '',
        verification: parsed,
        photoUrl: photoUrl,
      ),
    );
    unawaited(store.save(updatedSession).catchError((_) {}));
  }

  void updatePhotoUrl(String? url) {
    _setPhoto(url);
    final store = _store;
    final token = accessToken;
    if (store == null || token == null || token.isEmpty) return;
    final current = store.session.value;
    final updatedSession = secure.AuthSession(
      token: current?.token ?? token,
      user: secure.SessionUser(
        id: userId ?? current?.user.id ?? '',
        name: fullName ?? current?.user.name ?? '',
        email: email ?? current?.user.email ?? '',
        verification: current?.user.verification ??
            const secure.SessionUser(id: '', name: '', email: '').verification,
        photoUrl: photoUrl,
      ),
    );
    unawaited(store.save(updatedSession).catchError((_) {}));
  }

  /// Mengikat [store] agar setiap perubahan dari repository auth/API
  /// langsung tercermin di [AuthSession.instance].
  void bind(secure.SessionStore store) {
    if (identical(_store, store)) {
      _applySecure(store.session.value);
      return;
    }
    if (_storeListener != null) {
      _store?.session.removeListener(_storeListener!);
    }
    _store = store;
    _applySecure(store.session.value);
    _storeListener = () => _applySecure(store.session.value);
    store.session.addListener(_storeListener!);
  }

  /// Memulihkan sesi tersimpan dari penyimpanan terenkripsi saat app dibuka.
  Future<void> restore(secure.SessionStore store) async {
    bind(store);
    final saved = await store.load();
    _applySecure(saved);
  }

  /// Menghapus sesi aktif dan memicu navigasi ke Login saat menerima 401.
  void notifyUnauthorized() {
    if (!isLoggedIn) return;
    clear();
    _unauthorizedController.add(null);
  }

  void save({
    required String token,
    String? id,
    String? name,
    String? userEmail,
    String? userRole,
    String? userPhotoUrl,
    String? userVerificationStatus,
  }) {
    accessToken = token;
    userId = id;
    fullName = name;
    email = userEmail;
    role = userRole;
    verificationStatus = userVerificationStatus;
    verificationNotifier.value = userVerificationStatus;
    _setPhoto(userPhotoUrl);
    if (_store != null) {
      final parsedVerif =
          VerificationStatus.tryParse(userVerificationStatus) ??
              VerificationStatus.unverified;
      unawaited(
        _store!
            .save(
              secure.AuthSession(
                token: token,
                user: secure.SessionUser(
                  id: id ?? '',
                  name: name ?? '',
                  email: userEmail ?? '',
                  verification: parsedVerif,
                  photoUrl: photoUrl,
                ),
              ),
            )
            .catchError((_) {}),
      );
    }
  }

  void clear() {
    accessToken = null;
    userId = null;
    fullName = null;
    email = null;
    role = null;
    verificationStatus = null;
    verificationNotifier.value = null;
    userCategory = 'Mahasiswa';
    nim = null;
    major = null;
    campus = null;
    _setPhoto(null);
    if (_store != null) {
      unawaited(_store!.clear().catchError((_) {}));
    }
  }
}
