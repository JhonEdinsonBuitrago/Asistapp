import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AuthRepository {
  AuthRepository(this._auth, this._db);

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  User? get currentUser => _auth.currentUser;

  bool get isEmailVerified => _auth.currentUser?.emailVerified ?? false;

  Future<void> register({
    required String name,
    required String email,
    required String password,
    required String role,
    String? studentCode,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();

    final cred = await _auth.createUserWithEmailAndPassword(
      email: normalizedEmail,
      password: password,
    );

    final user = cred.user!;

    try {
      await user.updateDisplayName(name.trim());

      await _db.collection('users').doc(user.uid).set({
        'name': name.trim(),
        'email': normalizedEmail,
        'role': role,
        if (studentCode != null && studentCode.trim().isNotEmpty)
          'studentCode': studentCode.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      await user.delete();
      rethrow;
    }
  }

  /// Envía o reenvía el correo de verificación.
  Future<void> sendEmailVerification() async {
    final user = _auth.currentUser;

    if (user == null) {
      throw FirebaseAuthException(code: 'no-current-user');
    }

    await user.reload();

    final refreshedUser = _auth.currentUser;

    if (refreshedUser == null) {
      throw FirebaseAuthException(code: 'no-current-user');
    }

    if (!refreshedUser.emailVerified) {
      await refreshedUser.sendEmailVerification();
    }
  }

  /// Consulta nuevamente el estado de verificación en Firebase.
  Future<bool> checkEmailVerification() async {
    final user = _auth.currentUser;

    if (user == null) return false;

    await user.reload();

    final refreshedUser = _auth.currentUser;

    if (refreshedUser == null || !refreshedUser.emailVerified) {
      return false;
    }

    // Actualiza el token para que Firestore reconozca
    // que el correo electrónico ya fue verificado.
    await refreshedUser.getIdToken(true);

    return true;
  }

  /// Inicia sesión y devuelve el rol del usuario.
  Future<String> signIn({
    required String email,
    required String password,
    bool remember = true,
  }) async {
    if (kIsWeb) {
      await _auth.setPersistence(
        remember ? Persistence.LOCAL : Persistence.SESSION,
      );
    }

    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final role = await fetchRole(cred.user!.uid);

    if (role == null) {
      await _auth.signOut();

      throw FirebaseAuthException(code: 'profile-not-found');
    }

    return role;
  }

  Future<String?> fetchRole(String uid) async {
    final doc = await _db.collection('users').doc(uid).get();

    return doc.data()?['role'] as String?;
  }

  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email.trim());

  Future<void> signOut() => _auth.signOut();
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(FirebaseAuth.instance, FirebaseFirestore.instance),
);
