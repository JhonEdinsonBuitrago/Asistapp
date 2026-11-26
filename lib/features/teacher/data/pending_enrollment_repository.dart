import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crypto/crypto.dart';

import 'enrollment_repository.dart';

/// Matrícula de un estudiante que todavía no tiene cuenta.
class PendingEnrollment {
  const PendingEnrollment({
    required this.id,
    required this.name,
    required this.code,
    required this.email,
    required this.courseId,
    required this.teacherId,
    required this.status,
    this.createdAt,
  });

  final String id;
  final String name;
  final String code;
  final String email;
  final String courseId;
  final String teacherId;
  final String status;
  final DateTime? createdAt;

  factory PendingEnrollment.fromDoc(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();

    return PendingEnrollment(
      id: doc.id,
      name: data['name'] as String? ?? '',
      code: data['code'] as String? ?? '',
      email: data['email'] as String? ?? '',
      courseId: data['courseId'] as String? ?? '',
      teacherId: data['teacherId'] as String? ?? '',
      status: data['status'] as String? ?? 'pending',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// Resultado del almacenamiento de matrículas pendientes.
class PendingEnrollmentResult {
  const PendingEnrollmentResult({
    required this.created,
    required this.alreadyPending,
    required this.skipped,
  });

  final int created;
  final int alreadyPending;
  final int skipped;
}

class PendingEnrollmentRepository {
  PendingEnrollmentRepository(this._db, this._auth);

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  CollectionReference<Map<String, dynamic>> _pendingRef(String courseId) {
    return _db
        .collection('courses')
        .doc(courseId)
        .collection('pendingEnrollments');
  }

  /// Identificador determinista para evitar duplicados
  /// del mismo código estudiantil dentro de un curso.
  String _pendingId(String code) {
    return sha256.convert(utf8.encode(code.trim())).toString();
  }

  /// Guarda estudiantes que todavía no tienen cuenta.
  Future<PendingEnrollmentResult> createPending({
    required String courseId,
    required List<StudentImportMatch> matches,
  }) async {
    final uid = _auth.currentUser?.uid;

    if (uid == null) {
      throw StateError('Sin sesión');
    }

    final courseRef = _db.collection('courses').doc(courseId);

    var created = 0;
    var alreadyPending = 0;
    var skipped = 0;

    final processedCodes = <String>{};

    for (final match in matches) {
      // Solo se permiten estudiantes clasificados
      // como candidatos a matrícula pendiente.
      if (!match.canCreatePending) {
        skipped++;
        continue;
      }

      final student = match.imported;

      final name = student.name.trim();
      final code = student.code.trim();
      final email = student.email.trim().toLowerCase();

      if (name.isEmpty ||
          name.length > 200 ||
          code.isEmpty ||
          code.length > 50 ||
          email.isEmpty ||
          email.length > 254 ||
          !email.contains('@')) {
        skipped++;
        continue;
      }

      // Evitar códigos repetidos en la misma solicitud.
      if (!processedCodes.add(code)) {
        skipped++;
        continue;
      }

      final pendingRef = _pendingRef(courseId).doc(_pendingId(code));

      final wasCreated = await _db.runTransaction<bool>((transaction) async {
        final courseSnapshot = await transaction.get(courseRef);
        final course = courseSnapshot.data();

        if (course == null) {
          throw StateError('El curso no existe.');
        }

        if (course['teacherId'] != uid) {
          throw StateError('No tienes permiso para gestionar este curso.');
        }

        if (course['status'] != 'active') {
          throw StateError('El curso no está activo.');
        }

        final existing = await transaction.get(pendingRef);

        if (existing.exists) {
          final data = existing.data();

          if (data?['code'] != code || data?['email'] != email) {
            throw StateError(
              'Existe una matrícula pendiente con datos diferentes.',
            );
          }

          // Ya existe: conservar la información original.
          return false;
        }

        transaction.set(pendingRef, {
          'name': name,
          'code': code,
          'email': email,
          'courseId': courseId,
          'teacherId': uid,
          'status': 'pending',
          'createdAt': FieldValue.serverTimestamp(),
        });

        return true;
      });

      if (wasCreated) {
        created++;
      } else {
        alreadyPending++;
      }
    }

    return PendingEnrollmentResult(
      created: created,
      alreadyPending: alreadyPending,
      skipped: skipped,
    );
  }

  /// Consulta las matrículas pendientes en tiempo real.
  Stream<List<PendingEnrollment>> watchPending(String courseId) {
    return _pendingRef(courseId).snapshots().map((snapshot) {
      final students = snapshot.docs.map(PendingEnrollment.fromDoc).toList();

      students.sort(
        (a, b) => normalizeText(a.name).compareTo(normalizeText(b.name)),
      );

      return students;
    });
  }

  /// Elimina una matrícula pendiente.
  Future<void> removePending({
    required String courseId,
    required String pendingId,
  }) async {
    final uid = _auth.currentUser?.uid;

    if (uid == null) {
      throw StateError('Sin sesión');
    }

    await _pendingRef(courseId).doc(pendingId).delete();
  }
}

/// Proveedor del repositorio.
final pendingEnrollmentRepositoryProvider =
    Provider<PendingEnrollmentRepository>(
      (ref) => PendingEnrollmentRepository(
        FirebaseFirestore.instance,
        FirebaseAuth.instance,
      ),
    );

/// Matrículas pendientes de un curso en tiempo real.
final pendingEnrollmentsProvider = StreamProvider.autoDispose
    .family<List<PendingEnrollment>, String>(
      (ref, courseId) =>
          ref.read(pendingEnrollmentRepositoryProvider).watchPending(courseId),
    );
