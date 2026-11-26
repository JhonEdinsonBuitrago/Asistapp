import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';

class AutoEnrollmentRepository {
  AutoEnrollmentRepository(this._db, this._auth);

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  bool _syncing = false;

  /// Busca las matrículas pendientes del estudiante.
  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  findPendingEnrollments() async {
    final user = _auth.currentUser;

    if (user == null) return [];

    await user.reload();

    final refreshedUser = _auth.currentUser;

    if (refreshedUser == null ||
        refreshedUser.uid != user.uid ||
        !refreshedUser.emailVerified) {
      return [];
    }

    await refreshedUser.getIdToken(true);

    final email = refreshedUser.email?.trim().toLowerCase() ?? '';

    if (email.isEmpty) return [];

    final profile = await _db
        .collection('users')
        .doc(refreshedUser.uid)
        .get(const GetOptions(source: Source.server));

    final data = profile.data();

    if (data == null || data['role'] != 'student') {
      return [];
    }

    final code = (data['studentCode'] as String? ?? '').trim();

    if (code.isEmpty) return [];

    final snapshot = await _db
        .collectionGroup('pendingEnrollments')
        .where('email', isEqualTo: email)
        .where('code', isEqualTo: code)
        .where('status', isEqualTo: 'pending')
        .limit(100)
        .get(const GetOptions(source: Source.server));

    return snapshot.docs;
  }

  /// Activa una matrícula pendiente mediante una
  /// transacción atómica.
  Future<bool> _activatePending(
    QueryDocumentSnapshot<Map<String, dynamic>> pending,
    String uid,
  ) async {
    final user = _auth.currentUser;

    if (user == null || user.uid != uid || !user.emailVerified) {
      return false;
    }

    final courseRef = pending.reference.parent.parent;

    if (courseRef == null || courseRef.parent.path != 'courses') {
      return false;
    }

    final courseId = courseRef.id;

    final profileRef = _db.collection('users').doc(uid);

    final enrollmentRef = courseRef.collection('enrollments').doc(uid);

    final studentEnrollmentRef = profileRef
        .collection('enrollments')
        .doc(courseId);

    return _db.runTransaction<bool>((transaction) async {
      // Todas las lecturas deben realizarse antes
      // de las escrituras.

      debugPrint('[AutoEnrollment] Paso 1: Leyendo perfil');

      final profileSnapshot = await transaction.get(profileRef);

      debugPrint('[AutoEnrollment] Paso 2: Leyendo matrícula activa');

      final existingEnrollment = await transaction.get(enrollmentRef);

      debugPrint('[AutoEnrollment] Paso 3: Leyendo matrícula del usuario');

      final existingStudentEnrollment = await transaction.get(
        studentEnrollmentRef,
      );

      if (existingEnrollment.exists || existingStudentEnrollment.exists) {
        debugPrint('[AutoEnrollment] Ya existe una matrícula');
        return false;
      }

      debugPrint('[AutoEnrollment] Paso 4: Leyendo matrícula pendiente');

      final pendingSnapshot = await transaction.get(pending.reference);

      if (!pendingSnapshot.exists) {
        debugPrint('[AutoEnrollment] La matrícula pendiente no existe');
        return false;
      }

      debugPrint('[AutoEnrollment] Paso 5: Leyendo curso');

      final courseSnapshot = await transaction.get(courseRef);

      debugPrint('[AutoEnrollment] Lecturas completadas correctamente');

      final profileData = profileSnapshot.data();
      final pendingData = pendingSnapshot.data();
      final courseData = courseSnapshot.data();

      if (profileData == null || pendingData == null || courseData == null) {
        return false;
      }

      final email = user.email?.trim().toLowerCase() ?? '';

      final code = (profileData['studentCode'] as String? ?? '').trim();

      if (email.isEmpty || code.isEmpty) {
        return false;
      }

      // Validar nuevamente los datos dentro
      // de la transacción.
      if (profileData['role'] != 'student' ||
          pendingData['status'] != 'pending' ||
          pendingData['email'] != email ||
          pendingData['code'] != code ||
          pendingData['courseId'] != courseId ||
          pendingData['teacherId'] != courseData['teacherId'] ||
          courseData['status'] != 'active') {
        return false;
      }

      if (_auth.currentUser?.uid != uid) {
        return false;
      }

      // 1. Crear matrícula activa en el curso.
      transaction.set(enrollmentRef, {
        'studentId': uid,
        'name': pendingData['name'],
        'code': code,
        'email': email,
        'addedBy': courseData['teacherId'],
        'enrolledAt': FieldValue.serverTimestamp(),
      });

      // 2. Vincular el curso al estudiante.
      transaction.set(studentEnrollmentRef, {
        'courseId': courseId,
        'courseName': courseData['name'],
        'courseCode': courseData['code'],
        'teacherId': courseData['teacherId'],
        'enrolledAt': FieldValue.serverTimestamp(),
      });

      // 3. Actualizar el contador.
      transaction.update(courseRef, {
        'studentCount': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // 4. Eliminar la matrícula pendiente.
      transaction.delete(pending.reference);

      debugPrint(
        '[AutoEnrollment] Paso 6: Escrituras preparadas. '
        'Esperando confirmación de Firestore',
      );

      return true;
    });
  }

  /// Busca y activa las matrículas correspondientes
  /// al estudiante autenticado.
  Future<int> syncPendingEnrollments() async {
    if (_syncing) return 0;

    final uid = _auth.currentUser?.uid;

    if (uid == null) return 0;

    _syncing = true;

    try {
      final pending = await findPendingEnrollments();

      var activated = 0;

      for (final doc in pending) {
        if (_auth.currentUser?.uid != uid) {
          break;
        }

        final success = await _activatePending(doc, uid);

        if (success) {
          activated++;
        }
      }

      return activated;
    } finally {
      _syncing = false;
    }
  }
}

final autoEnrollmentRepositoryProvider = Provider<AutoEnrollmentRepository>(
  (ref) => AutoEnrollmentRepository(
    FirebaseFirestore.instance,
    FirebaseAuth.instance,
  ),
);
