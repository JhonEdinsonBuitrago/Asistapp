import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:async';

import '../../attendance/data/attendance_models.dart';
import '../../justifications/data/justification_data.dart';

enum CourseStatus { safe, warning, risk }

/// Curso en el que el estudiante está matriculado.
class EnrolledCourse {
  const EnrolledCourse({
    required this.id,
    required this.name,
    required this.code,
    required this.period,
    required this.totalSessions,
    required this.maxAbsences,
    required this.teacherName,
    required this.modality,
    required this.notes,
    required this.limited,
    this.enrolledAt,
  });

  final String id;
  final String name;
  final String code;
  final String period;
  final int totalSessions;
  final int maxAbsences;
  final String teacherName;
  final String modality;
  final String notes;

  /// true si no se pudo leer el documento completo del curso (solo hay
  /// nombre y código, tomados de la matrícula).
  final bool limited;
  final DateTime? enrolledAt;

  String get teacherLabel =>
      teacherName.trim().isEmpty ? 'Docente del curso' : teacherName.trim();
}

enum EntryKind { present, justified, absent, processing, review, ongoing }

/// Una sesión del curso y lo que pasó con el estudiante en ella.
class ClassEntry {
  const ClassEntry({
    required this.number,
    required this.session,
    required this.kind,
    this.claim,
    this.note,
  });

  final int number;
  final SessionInfo session;
  final EntryKind kind;
  final ClaimInfo? claim;
  final String? note;
}

class CourseAttendance {
  const CourseAttendance({
    required this.course,
    required this.entries,
    this.previousSessions = 0,
  });

  final EnrolledCourse course;

  /// De la sesión más antigua a la más reciente.
  final List<ClassEntry> entries;

  /// Sesiones realizadas antes de la matriculación.
  final int previousSessions;

  /// Sesiones finalizadas desde la matriculación.
  int get computableSessions => entries.where((e) => e.session.hasEnded).length;

  /// Total de sesiones finalizadas del curso.
  int get courseHeld => computableSessions + previousSessions;

  int _count(EntryKind k) => entries.where((e) => e.kind == k).length;

  int get present => _count(EntryKind.present);

  int get justified => _count(EntryKind.justified);

  int get absent => _count(EntryKind.absent);

  int get inProcess => _count(EntryKind.processing) + _count(EntryKind.review);

  /// Sesiones finalizadas computables desde la matriculación,
  /// incluyendo aquellas pendientes de validación o revisión.
  int get held => computableSessions;

  /// Total de inasistencias, justificadas e injustificadas.
  int get totalAbsences => absent + justified;
  double? get percent => held == 0 ? null : present * 100 / held;
  int get remaining => course.maxAbsences - absent;

  /// Mismas reglas que ve el docente: a 2 faltas del límite es alerta, y en o
  /// sobre el límite es riesgo.
  CourseStatus get status {
    if (course.limited || absent == 0) return CourseStatus.safe;
    final r = remaining;
    if (r <= 0) return CourseStatus.risk;
    if (r <= 2) return CourseStatus.warning;
    return CourseStatus.safe;
  }
}

class StudentOverview {
  const StudentOverview(this.courses);

  final List<CourseAttendance> courses;

  /// Total de cursos matriculados.
  int get totalCourses => courses.length;

  /// Total de asistencias efectivas.
  int get present => courses.fold<int>(0, (s, c) => s + c.present);

  /// Total de faltas injustificadas.
  int get absent => courses.fold<int>(0, (s, c) => s + c.absent);

  /// Total de faltas justificadas.
  int get justified => courses.fold<int>(0, (s, c) => s + c.justified);

  /// Total de registros pendientes.
  int get pending => courses.fold<int>(0, (s, c) => s + c.inProcess);

  /// Total de inasistencias.
  int get totalAbsences => absent + justified;

  /// Total de clases contabilizadas.
  int get held => courses.fold<int>(0, (s, c) => s + c.held);

  /// Porcentaje global de asistencia.
  double? get attendance => held == 0 ? null : present * 100 / held;

  /// Cursos con alerta preventiva.
  int get warningCount =>
      courses.where((c) => c.status == CourseStatus.warning).length;

  /// Cursos en riesgo académico.
  int get criticalCount =>
      courses.where((c) => c.status == CourseStatus.risk).length;

  /// Total de cursos con alerta o riesgo.
  int get riskCount => warningCount + criticalCount;
}

class StudentCoursesRepository {
  StudentCoursesRepository(this._db, this._auth);

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  static const _wait = Duration(seconds: 15);

  EnrolledCourse _build(
    String id,
    Map<String, dynamic> enrollment,
    Map<String, dynamic>? course,
  ) {
    final enrolledAt = (enrollment['enrolledAt'] as Timestamp?)?.toDate();
    final fallbackName = enrollment['courseName'] as String? ?? 'Curso';
    final fallbackCode = enrollment['courseCode'] as String? ?? '';

    if (course == null) {
      return EnrolledCourse(
        id: id,
        name: fallbackName,
        code: fallbackCode,
        period: '',
        totalSessions: 0,
        maxAbsences: 0,
        teacherName: '',
        modality: 'presencial',
        notes: '',
        limited: true,
        enrolledAt: enrolledAt,
      );
    }
    return EnrolledCourse(
      id: id,
      name: course['name'] as String? ?? fallbackName,
      code: course['code'] as String? ?? fallbackCode,
      period: course['period'] as String? ?? '',
      totalSessions: (course['totalSessions'] as num?)?.toInt() ?? 0,
      maxAbsences: (course['maxAbsences'] as num?)?.toInt() ?? 0,
      teacherName: course['teacherName'] as String? ?? '',
      modality: course['modality'] as String? ?? 'presencial',
      notes: course['notes'] as String? ?? '',
      limited: false,
      enrolledAt: enrolledAt,
    );
  }

  /// Cursos en los que el estudiante está matriculado (en tiempo real).
  Stream<List<EnrolledCourse>> watchMyCourses() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return Stream.value(const <EnrolledCourse>[]);

    return _db
        .collection('users')
        .doc(uid)
        .collection('enrollments')
        .snapshots()
        .asyncMap((snap) async {
          final list = await Future.wait(
            snap.docs.map((e) async {
              Map<String, dynamic>? course;
              try {
                final c = await _db
                    .collection('courses')
                    .doc(e.id)
                    .get()
                    .timeout(const Duration(seconds: 10));
                course = c.data();
              } catch (_) {
                // Sin permiso o sin conexión: se usa lo que trae la matrícula.
              }
              return _build(e.id, e.data(), course);
            }),
          );
          list.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
          return list;
        });
  }

  Future<EnrolledCourse?> fetchCourse(String courseId) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return null;

    final enrollment = await _db
        .collection('users')
        .doc(uid)
        .collection('enrollments')
        .doc(courseId)
        .get()
        .timeout(_wait);
    if (!enrollment.exists) return null;

    Map<String, dynamic>? course;
    try {
      final c = await _db
          .collection('courses')
          .doc(courseId)
          .get()
          .timeout(const Duration(seconds: 10));
      course = c.data();
    } catch (_) {
      // Se usa lo que trae la matrícula.
    }
    return _build(courseId, enrollment.data() ?? <String, dynamic>{}, course);
  }

  /// Escucha los cambios de las sesiones de un curso
  /// y vuelve a calcular la asistencia del estudiante.

  /// Escucha en tiempo real las sesiones y los registros
  /// de asistencia del estudiante en un curso.
  Stream<CourseAttendance> watchAttendance(EnrolledCourse course) {
    final uid = _auth.currentUser?.uid;

    if (uid == null) {
      return Stream.value(CourseAttendance(course: course, entries: const []));
    }

    late final StreamController<CourseAttendance> controller;

    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
    sessionsSubscription;

    final claimSubscriptions =
        <String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>{};

    final sessions = <String, SessionInfo>{};
    final claims = <String, ClaimInfo?>{};
    final loadedClaims = <String>{};

    var initialized = false;

    void emit() {
      if (!initialized || controller.isClosed) return;

      // Evitar mostrar faltas antes de cargar los registros.
      if (!loadedClaims.containsAll(sessions.keys)) return;

      final all = sessions.values.toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

      final since = course.enrolledAt;
      final relevant = <(int, SessionInfo)>[];

      for (var i = 0; i < all.length; i++) {
        if (since == null || all[i].endsAt.isAfter(since)) {
          relevant.add((i + 1, all[i]));
        }
      }

      final now = DateTime.now();
      final entries = <ClassEntry>[];

      for (final item in relevant) {
        final number = item.$1;
        final session = item.$2;
        final claim = claims[session.id];

        final ended = session.hasEnded || !session.endsAt.isAfter(now);

        EntryKind kind;
        String? note;

        if (claim == null) {
          kind = ended ? EntryKind.absent : EntryKind.ongoing;
          note = ended
              ? 'Sin registro de asistencia'
              : 'La sesión sigue abierta';
        } else {
          switch (claim.status) {
            case ClaimStatus.validated:
              kind = EntryKind.present;

            case ClaimStatus.pending:
              kind = EntryKind.processing;
              note = 'Esperando la validación del docente';

            case ClaimStatus.review:
              kind = EntryKind.review;
              final reason = reasonText(claim.reason);
              note = reason.isEmpty
                  ? 'El docente revisará tu registro'
                  : reason;

            case ClaimStatus.rejected:
              kind = EntryKind.absent;
              final reason = reasonText(claim.reason);
              note = reason.isEmpty
                  ? 'Registro no validado'
                  : 'Registro no validado: $reason';
          }
        }

        entries.add(
          ClassEntry(
            number: number,
            session: session,
            kind: kind,
            claim: claim,
            note: note,
          ),
        );
      }

      final previousSessions = since == null
          ? 0
          : all.where((session) {
              return session.hasEnded && !session.endsAt.isAfter(since);
            }).length;

      controller.add(
        CourseAttendance(
          course: course,
          entries: entries,
          previousSessions: previousSessions,
        ),
      );
    }

    controller = StreamController<CourseAttendance>(
      onCancel: () async {
        await sessionsSubscription?.cancel();

        for (final subscription in claimSubscriptions.values) {
          await subscription.cancel();
        }

        claimSubscriptions.clear();
      },
    );

    sessionsSubscription = _db
        .collection('sessions')
        .where('courseId', isEqualTo: course.id)
        .snapshots()
        .listen((snapshot) {
          final updatedSessions = {
            for (final doc in snapshot.docs) doc.id: SessionInfo.fromDoc(doc),
          };

          final removedIds = sessions.keys
              .where((id) => !updatedSessions.containsKey(id))
              .toList();

          for (final id in removedIds) {
            final subscription = claimSubscriptions.remove(id);
            if (subscription != null) {
              unawaited(subscription.cancel());
            }

            claims.remove(id);
            loadedClaims.remove(id);
          }

          sessions
            ..clear()
            ..addAll(updatedSessions);

          for (final sessionId in sessions.keys) {
            if (claimSubscriptions.containsKey(sessionId)) {
              continue;
            }

            claimSubscriptions[sessionId] = _db
                .collection('sessions')
                .doc(sessionId)
                .collection('claims')
                .doc(uid)
                .snapshots()
                .listen((doc) {
                  if (!sessions.containsKey(sessionId)) return;

                  claims[sessionId] = doc.exists
                      ? ClaimInfo.fromDoc(doc)
                      : null;

                  loadedClaims.add(sessionId);
                  emit();
                }, onError: controller.addError);
          }

          initialized = true;
          emit();
        }, onError: controller.addError);

    return controller.stream;
  }

  /// Sesiones del curso y el registro del estudiante en cada una.
  Future<CourseAttendance> loadAttendance(EnrolledCourse course) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return CourseAttendance(course: course, entries: const []);

    final snap = await _db
        .collection('sessions')
        .where('courseId', isEqualTo: course.id)
        .get()
        .timeout(_wait);

    final all = snap.docs.map(SessionInfo.fromDoc).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

    // Solo cuentan las sesiones desde que el estudiante fue matriculado.
    final since = course.enrolledAt;
    final relevant = <(int, SessionInfo)>[];
    for (var i = 0; i < all.length; i++) {
      if (since == null || all[i].endsAt.isAfter(since)) {
        relevant.add((i + 1, all[i]));
      }
    }

    final claims = await Future.wait(
      relevant.map((p) async {
        final d = await _db
            .collection('sessions')
            .doc(p.$2.id)
            .collection('claims')
            .doc(uid)
            .get()
            .timeout(_wait);
        return d.exists ? ClaimInfo.fromDoc(d) : null;
      }),
    );

    final now = DateTime.now();
    final entries = <ClassEntry>[];

    for (var i = 0; i < relevant.length; i++) {
      final number = relevant[i].$1;
      final session = relevant[i].$2;
      final claim = claims[i];
      final ended = !session.endsAt.isAfter(now);

      EntryKind kind;
      String? note;

      if (claim == null) {
        kind = ended ? EntryKind.absent : EntryKind.ongoing;
        note = ended ? 'Sin registro de asistencia' : 'La sesión sigue abierta';
      } else {
        switch (claim.status) {
          case ClaimStatus.validated:
            kind = EntryKind.present;
          case ClaimStatus.pending:
            kind = EntryKind.processing;
            note = 'Esperando la validación del docente';
          case ClaimStatus.review:
            kind = EntryKind.review;
            final r = reasonText(claim.reason);
            note = r.isEmpty ? 'El docente revisará tu registro' : r;
          case ClaimStatus.rejected:
            kind = EntryKind.absent;
            final r = reasonText(claim.reason);
            note = r.isEmpty
                ? 'Registro no validado'
                : 'Registro no validado: $r';
        }
      }

      entries.add(
        ClassEntry(
          number: number,
          session: session,
          kind: kind,
          claim: claim,
          note: note,
        ),
      );
    }

    final previousSessions = since == null
        ? 0
        : all.where((session) {
            return session.hasEnded && !session.endsAt.isAfter(since);
          }).length;

    return CourseAttendance(
      course: course,
      entries: entries,
      previousSessions: previousSessions,
    );
  }
}

final studentCoursesRepositoryProvider = Provider<StudentCoursesRepository>(
  (ref) => StudentCoursesRepository(
    FirebaseFirestore.instance,
    FirebaseAuth.instance,
  ),
);

final myEnrolledCoursesProvider =
    StreamProvider.autoDispose<List<EnrolledCourse>>(
      (ref) => ref.read(studentCoursesRepositoryProvider).watchMyCourses(),
    );

/// Todos los cursos del estudiante con su asistencia (inicio y perfil).

/// Resumen general del estudiante.
/// Se actualiza cuando cambian las asistencias,
/// justificaciones o matrículas.
final studentOverviewProvider =
    Provider.autoDispose<AsyncValue<StudentOverview>>((ref) {
      final coursesAsync = ref.watch(myEnrolledCoursesProvider);

      return coursesAsync.when(
        loading: () => const AsyncLoading<StudentOverview>(),
        error: (error, stackTrace) =>
            AsyncError<StudentOverview>(error, stackTrace),
        data: (courses) {
          final attendances = [
            for (final course in courses)
              ref.watch(studentCourseAttendanceProvider(course.id)),
          ];

          for (final attendance in attendances) {
            if (attendance.hasError) {
              return AsyncError<StudentOverview>(
                attendance.error!,
                attendance.stackTrace ?? StackTrace.current,
              );
            }
          }

          if (attendances.any((attendance) => attendance.isLoading)) {
            return const AsyncLoading<StudentOverview>();
          }

          final result = <CourseAttendance>[];

          for (var i = 0; i < courses.length; i++) {
            final attendance = attendances[i].asData?.value;

            if (attendance != null) {
              result.add(attendance);
            } else {
              result.add(
                CourseAttendance(course: courses[i], entries: const []),
              );
            }
          }

          return AsyncData<StudentOverview>(StudentOverview(result));
        },
      );
    });

/// Asistencia del estudiante en un curso.
/// Se actualiza automáticamente cuando Firebase
/// detecta cambios en las sesiones o registros.

/// Asistencia del estudiante en un curso.
/// Combina los registros QR con las justificaciones.
final studentCourseAttendanceProvider = StreamProvider.autoDispose
    .family<CourseAttendance?, String>((ref, courseId) async* {
      final repo = ref.read(studentCoursesRepositoryProvider);

      // Escuchar las justificaciones en tiempo real.
      final justificationsAsync = ref.watch(myJustificationsProvider);

      // Esperar a que estén disponibles las justificaciones.
      final justifications = justificationsAsync.when(
        data: (data) => data,
        loading: () => null,
        error: (error, stackTrace) => null,
      );

      if (justifications == null) {
        return;
      }

      // Verificar que el estudiante esté matriculado.
      final course = await repo.fetchCourse(courseId);

      if (course == null) {
        yield null;
        return;
      }

      final justMap = {
        for (final j in justifications)
          if (j.courseId == courseId) j.sessionId: j,
      };

      // Escuchar cambios en las sesiones y asistencias.
      yield* repo.watchAttendance(course).map((attendance) {
        final updatedEntries = attendance.entries.map((entry) {
          final justification = justMap[entry.session.id];

          // La asistencia validada tiene prioridad.
          if (entry.kind == EntryKind.present) {
            return entry;
          }

          if (justification == null) {
            return entry;
          }

          switch (justification.status) {
            case JustificationStatus.approved:
              return ClassEntry(
                number: entry.number,
                session: entry.session,
                kind: EntryKind.justified,
                claim: entry.claim,
                note: 'Falta justificada por el docente',
              );

            case JustificationStatus.pending:
              return ClassEntry(
                number: entry.number,
                session: entry.session,
                kind: EntryKind.review,
                claim: entry.claim,
                note: 'Justificación pendiente de revisión',
              );

            case JustificationStatus.rejected:
              return entry;
          }
        }).toList();

        return CourseAttendance(
          course: attendance.course,
          entries: updatedEntries,
          previousSessions: attendance.previousSessions,
        );
      });
    });
