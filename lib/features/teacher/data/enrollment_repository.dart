import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'student_import_service.dart';

/// Minúsculas y sin tildes, para buscar sin distinguir acentos.
String normalizeText(String s) {
  const from = 'áàäâéèëêíìïîóòöôúùüûñ';
  const to = 'aaaaeeeeiiiioooouuuun';
  var out = s.toLowerCase();
  for (var i = 0; i < from.length; i++) {
    out = out.replaceAll(from[i], to[i]);
  }
  return out.trim();
}

List<String> _words(String name) =>
    name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

/// Estudiante registrado en la app (el "directorio" para matricular).
class DirectoryStudent {
  const DirectoryStudent({
    required this.id,
    required this.name,
    required this.code,
    required this.email,
  });

  final String id;
  final String name;
  final String code;
  final String email;

  String get initials {
    final w = _words(name);
    if (w.isEmpty) return '?';
    if (w.length == 1) return w.first[0].toUpperCase();
    return (w.first[0] + w.last[0]).toUpperCase();
  }

  /// Por ejemplo "Camila V."
  String get shortName {
    final w = _words(name);
    if (w.isEmpty) return 'Estudiante';
    if (w.length == 1) return w.first;
    return '${w.first} ${w.last[0].toUpperCase()}.';
  }

  String get searchKey => normalizeText('$name $code $email');

  factory DirectoryStudent.fromDoc(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data();
    return DirectoryStudent(
      id: doc.id,
      name: (d['name'] as String? ?? '').trim(),
      code: (d['studentCode'] as String? ?? '').trim(),
      email: (d['email'] as String? ?? '').trim(),
    );
  }
}

/// Estudiante ya matriculado en un curso.
class EnrolledStudent {
  const EnrolledStudent({
    required this.id,
    required this.name,
    required this.code,
    required this.email,
    this.enrolledAt,
  });

  final String id;
  final String name;
  final String code;
  final String email;
  final DateTime? enrolledAt;

  factory EnrolledStudent.fromDoc(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data();
    return EnrolledStudent(
      id: doc.id,
      name: d['name'] as String? ?? '',
      code: d['code'] as String? ?? '',
      email: d['email'] as String? ?? '',
      enrolledAt: (d['enrolledAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// Estado de un estudiante durante la importación.
enum StudentImportStatus {
  available,
  alreadyEnrolled,
  notRegistered,
  conflict,
  insufficientData,
}

/// Resultado de verificar un estudiante importado.
class StudentImportMatch {
  const StudentImportMatch({
    required this.imported,
    required this.status,
    this.registered,
    this.message,
  });

  final ImportedStudent imported;
  final StudentImportStatus status;
  final DirectoryStudent? registered;
  final String? message;

  bool get canEnroll => status == StudentImportStatus.available;

  bool get canCreatePending =>
      status == StudentImportStatus.notRegistered &&
      imported.code.isNotEmpty &&
      imported.email.isNotEmpty;
}

/// Resultado general de la verificación del archivo.
class StudentImportPreview {
  const StudentImportPreview({required this.matches});

  final List<StudentImportMatch> matches;

  int get total => matches.length;

  List<StudentImportMatch> get available =>
      matches.where((m) => m.status == StudentImportStatus.available).toList();

  List<StudentImportMatch> get alreadyEnrolled => matches
      .where((m) => m.status == StudentImportStatus.alreadyEnrolled)
      .toList();

  List<StudentImportMatch> get notRegistered => matches
      .where((m) => m.status == StudentImportStatus.notRegistered)
      .toList();

  List<StudentImportMatch> get conflicts =>
      matches.where((m) => m.status == StudentImportStatus.conflict).toList();

  List<StudentImportMatch> get insufficientData => matches
      .where((m) => m.status == StudentImportStatus.insufficientData)
      .toList();

  List<StudentImportMatch> get pendingCandidates =>
      matches.where((m) => m.canCreatePending).toList();

  List<DirectoryStudent> get studentsToEnroll =>
      available.map((m) => m.registered!).toList();
}

class EnrollmentRepository {
  EnrollmentRepository(this._db, this._auth);

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  /// Estudiantes registrados en la app (hasta 500), ordenados por nombre.
  Future<List<DirectoryStudent>> loadDirectory() async {
    final snap = await _db
        .collection('users')
        .where('role', isEqualTo: 'student')
        .limit(500)
        .get()
        .timeout(const Duration(seconds: 15));

    final list =
        snap.docs
            .map(DirectoryStudent.fromDoc)
            .where((s) => s.name.isNotEmpty)
            .toList()
          ..sort(
            (a, b) => normalizeText(a.name).compareTo(normalizeText(b.name)),
          );
    return list;
  }

  /// Busca estudiantes registrados utilizando identificadores
  /// específicos, sin cargar todo el directorio.
  Future<List<DirectoryStudent>> findImportedStudents(
    List<ImportedStudent> imported,
  ) async {
    final uid = _auth.currentUser?.uid;

    if (uid == null) {
      throw StateError('Sin sesión');
    }

    final codes = imported
        .map((s) => s.code.trim())
        .where((code) => code.isNotEmpty)
        .toSet()
        .toList();

    final emails = imported
        .map((s) => s.email.trim().toLowerCase())
        .where((email) => email.isNotEmpty)
        .toSet()
        .toList();

    final found = <String, DirectoryStudent>{};

    Future<void> search(String field, List<String> values) async {
      const chunkSize = 30;

      for (var i = 0; i < values.length; i += chunkSize) {
        final end = i + chunkSize > values.length
            ? values.length
            : i + chunkSize;

        final chunk = values.sublist(i, end);

        final snapshot = await _db
            .collection('users')
            .where('role', isEqualTo: 'student')
            .where(field, whereIn: chunk)
            .limit(500)
            .get(const GetOptions(source: Source.server))
            .timeout(const Duration(seconds: 20));

        for (final doc in snapshot.docs) {
          final student = DirectoryStudent.fromDoc(doc);
          found[student.id] = student;
        }
      }
    }

    await search('studentCode', codes);
    await search('email', emails);

    return found.values.toList();
  }

  /// Verifica los estudiantes del archivo antes de matricularlos.
  Future<StudentImportPreview> previewImport({
    required String courseId,
    required List<ImportedStudent> imported,
  }) async {
    final directory = await findImportedStudents(imported);

    final enrolledSnapshot = await _db
        .collection('courses')
        .doc(courseId)
        .collection('enrollments')
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 20));

    final enrolledIds = enrolledSnapshot.docs.map((doc) => doc.id).toSet();

    final byCode = <String, List<DirectoryStudent>>{};
    final byEmail = <String, List<DirectoryStudent>>{};

    for (final student in directory) {
      final code = student.code.trim();
      final email = student.email.trim().toLowerCase();

      if (code.isNotEmpty) {
        byCode.putIfAbsent(code, () => []).add(student);
      }

      if (email.isNotEmpty) {
        byEmail.putIfAbsent(email, () => []).add(student);
      }
    }

    final matches = <StudentImportMatch>[];
    final matchedIds = <String>{};

    for (final item in imported) {
      final code = item.code.trim();
      final email = item.email.trim().toLowerCase();

      final codeMatches = byCode[code] ?? const <DirectoryStudent>[];

      final emailMatches = byEmail[email] ?? const <DirectoryStudent>[];

      // 1. Identificadores asociados a varias cuentas.
      if (codeMatches.length > 1 || emailMatches.length > 1) {
        matches.add(
          StudentImportMatch(
            imported: item,
            status: StudentImportStatus.conflict,
            message: 'El identificador pertenece a varias cuentas.',
          ),
        );
        continue;
      }

      final byCodeStudent = codeMatches.isEmpty ? null : codeMatches.first;

      final byEmailStudent = emailMatches.isEmpty ? null : emailMatches.first;

      // 2. Código y correo pertenecen a personas diferentes.
      if (byCodeStudent != null &&
          byEmailStudent != null &&
          byCodeStudent.id != byEmailStudent.id) {
        matches.add(
          StudentImportMatch(
            imported: item,
            status: StudentImportStatus.conflict,
            message:
                'El código y el correo pertenecen '
                'a cuentas diferentes.',
          ),
        );
        continue;
      }

      final registered = byCodeStudent ?? byEmailStudent;

      // 3. No se encontró ninguna cuenta.
      if (registered == null) {
        final hasBothIdentifiers = code.isNotEmpty && email.isNotEmpty;

        matches.add(
          StudentImportMatch(
            imported: item,
            status: hasBothIdentifiers
                ? StudentImportStatus.notRegistered
                : StudentImportStatus.insufficientData,
            message: hasBothIdentifiers
                ? 'El estudiante aún no tiene cuenta.'
                : 'Se requiere código y correo para '
                      'crear una matrícula pendiente.',
          ),
        );
        continue;
      }

      // 4. Verificar que los identificadores proporcionados
      // coincidan con los datos de la cuenta encontrada.
      final registeredCode = registered.code.trim();
      final registeredEmail = registered.email.trim().toLowerCase();

      final codeConflict = code.isNotEmpty && code != registeredCode;

      final emailConflict = email.isNotEmpty && email != registeredEmail;

      if (codeConflict || emailConflict) {
        matches.add(
          StudentImportMatch(
            imported: item,
            registered: registered,
            status: StudentImportStatus.conflict,
            message:
                'Los datos del archivo no coinciden '
                'con los datos de la cuenta registrada.',
          ),
        );
        continue;
      }

      // 5. Evitar que varias filas apunten a la misma cuenta.
      if (!matchedIds.add(registered.id)) {
        matches.add(
          StudentImportMatch(
            imported: item,
            registered: registered,
            status: StudentImportStatus.conflict,
            message: 'La cuenta aparece repetida en el archivo.',
          ),
        );
        continue;
      }

      // 6. El estudiante ya pertenece al curso.
      if (enrolledIds.contains(registered.id)) {
        matches.add(
          StudentImportMatch(
            imported: item,
            registered: registered,
            status: StudentImportStatus.alreadyEnrolled,
            message: 'El estudiante ya está matriculado.',
          ),
        );
        continue;
      }

      // 7. Estudiante disponible para matricular.
      matches.add(
        StudentImportMatch(
          imported: item,
          registered: registered,
          status: StudentImportStatus.available,
          message: 'Disponible para matricular.',
        ),
      );
    }

    return StudentImportPreview(matches: matches);
  }

  Stream<List<EnrolledStudent>> watchEnrolled(String courseId) {
    return _db
        .collection('courses')
        .doc(courseId)
        .collection('enrollments')
        .snapshots()
        .map(
          (snap) => snap.docs.map(EnrolledStudent.fromDoc).toList()
            ..sort(
              (a, b) => normalizeText(a.name).compareTo(normalizeText(b.name)),
            ),
        );
  }

  /// Matricula a los estudiantes. Devuelve cuántos quedaron guardados.
  /// Matricula estudiantes sin duplicar matrículas existentes.
  /// Devuelve la cantidad de nuevas matrículas guardadas.
  Future<int> enroll({
    required String courseId,
    required String courseName,
    required String courseCode,
    required List<DirectoryStudent> students,
  }) async {
    final uid = _auth.currentUser?.uid;

    if (uid == null) {
      throw StateError('Sin sesión');
    }

    final course = _db.collection('courses').doc(courseId);

    // Eliminar estudiantes repetidos dentro de la solicitud.
    final uniqueStudents = {for (final student in students) student.id: student}
        .values
        .toList();

    var done = 0;

    for (final student in uniqueStudents) {
      final enrollmentRef = course.collection('enrollments').doc(student.id);

      final studentEnrollmentRef = _db
          .collection('users')
          .doc(student.id)
          .collection('enrollments')
          .doc(courseId);

      final created = await _db.runTransaction<bool>((transaction) async {
        final courseSnapshot = await transaction.get(course);

        final courseData = courseSnapshot.data();

        if (courseData == null) {
          throw StateError('El curso no existe.');
        }

        if (courseData['teacherId'] != uid) {
          throw StateError('No tienes permiso para matricular en este curso.');
        }

        if (courseData['status'] != 'active') {
          throw StateError('El curso no está activo.');
        }

        final existing = await transaction.get(enrollmentRef);

        // Si ya está matriculado, no modificar nada.
        if (existing.exists) {
          return false;
        }

        transaction.set(enrollmentRef, {
          'studentId': student.id,
          'name': student.name,
          'code': student.code,
          'email': student.email,
          'addedBy': uid,
          'enrolledAt': FieldValue.serverTimestamp(),
        });

        transaction.set(studentEnrollmentRef, {
          'courseId': courseId,
          'courseName': courseData['name'] ?? courseName,
          'courseCode': courseData['code'] ?? courseCode,
          'teacherId': uid,
          'enrolledAt': FieldValue.serverTimestamp(),
        });

        transaction.update(course, {
          'studentCount': FieldValue.increment(1),
          'updatedAt': FieldValue.serverTimestamp(),
        });

        return true;
      });

      if (created) {
        done++;
      }
    }

    return done;
  }
}

final enrollmentRepositoryProvider = Provider<EnrollmentRepository>(
  (ref) =>
      EnrollmentRepository(FirebaseFirestore.instance, FirebaseAuth.instance),
);

/// Estudiantes matriculados en un curso, en tiempo real.
final enrolledStudentsProvider = StreamProvider.autoDispose
    .family<List<EnrolledStudent>, String>(
      (ref, courseId) =>
          ref.read(enrollmentRepositoryProvider).watchEnrolled(courseId),
    );
