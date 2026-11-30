import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../attendance/data/attendance_repository.dart';
import 'course_repository.dart';
import 'enrollment_repository.dart';
import 'attendance_calculator.dart';
import '../../justifications/data/justification_data.dart';

//import 'teacher_course_detail_data.dart';

enum StatsRisk { exceeded, limit, watch, early, regular, optimal }

String riskLabel(StatsRisk r) => switch (r) {
  StatsRisk.exceeded => 'Límite excedido',
  StatsRisk.limit => 'Al límite',
  StatsRisk.watch => 'En observación',
  StatsRisk.early => 'Alerta temprana',
  StatsRisk.regular => 'Regular',
  StatsRisk.optimal => 'Óptimo',
};

class StatsStudent {
  const StatsStudent({
    required this.id,
    required this.name,
    required this.code,
    required this.absences,
    required this.held,
    required this.maxAbsences,
    this.pendingJustifications = 0,
    this.justifiedAbsences = 0,
    this.pendingRecords = 0,
    this.attended = 0,
    this.totalSessions = 0,
  });

  final String id;
  final String name;
  final String code;
  final int absences;

  /// Clases dictadas hasta ahora.
  final int held;
  final int maxAbsences;
  final int pendingJustifications;

  /// Inasistencias justificadas y aprobadas.
  final int justifiedAbsences;

  /// Registros pendientes de validación.
  final int pendingRecords;

  /// Asistencias confirmadas.
  final int attended;

  /// Total de sesiones utilizadas para el límite académico.
  final int totalSessions;

  /// Porcentaje de faltas respecto al total del curso.
  double get faultPercent =>
      totalSessions == 0 ? 0 : absences * 100 / totalSessions;

  /// Porcentaje real de asistencia.
  double get attendancePercent => held == 0 ? 0 : attended * 100 / held;

  /// Porcentaje de faltas sobre las clases realizadas.
  double get currentFaultPercent => held == 0 ? 0 : absences * 100 / held;

  /// Porcentaje del límite de faltas consumido.
  double get limitUsedPercent => maxAbsences == 0
      ? (absences > 0 ? 100.0 : 0.0)
      : absences * 100 / maxAbsences;

  /// Riesgo según las faltas que le quedan antes del límite.
  StatsRisk get risk {
    if (absences == 0) return StatsRisk.optimal;
    final remaining = maxAbsences - absences;
    if (remaining < 0) return StatsRisk.exceeded;
    if (remaining == 0) return StatsRisk.limit;
    if (remaining == 1) return StatsRisk.watch;
    if (remaining == 2) return StatsRisk.early;
    if (remaining == 3) return StatsRisk.regular;
    return StatsRisk.optimal;
  }

  bool get isCritical => risk == StatsRisk.exceeded || risk == StatsRisk.limit;
  bool get isAttention => risk == StatsRisk.watch || risk == StatsRisk.early;
  bool get isInOrder => !isCritical && !isAttention;

  String get firstName {
    final w = name.trim().split(RegExp(r'\s+'));
    return w.isEmpty || w.first.isEmpty ? 'estudiante' : w.first;
  }

  String get initials {
    final w = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (w.isEmpty) return '?';
    if (w.length == 1) return w.first[0].toUpperCase();
    return (w.first[0] + w.last[0]).toUpperCase();
  }
}

class CourseStatsVm {
  const CourseStatsVm({
    required this.id,
    required this.name,
    required this.code,
    required this.cycle,
    required this.faculty,
    required this.week,
    required this.weekActive,
    required this.held,
    required this.total,
    required this.maxAbsences,
    required this.marks,
    required this.attendedMarks,
    required this.justified,
    required this.unjustified,
    required this.weekly,
    required this.weeklyStart,
    required this.students,
    required this.isSample,
    this.section,
    this.rate,
    this.facultyDelta,
    this.pendingMarks = 0,
  });

  final String id;
  final String name;
  final String code;
  final String? section;
  final String cycle;
  final String faculty;
  final int week;
  final bool weekActive;
  final int held;
  final int total;
  final int maxAbsences;

  /// Total de marcas posibles: estudiantes × clases dictadas.
  final int marks;
  final int attendedMarks;
  final int justified;
  final int unjustified;

  /// Registros pendientes de validación o revisión.
  final int pendingMarks;

  /// Tasa general de asistencia (%), o null si aún no hay datos.
  final double? rate;
  final double? facultyDelta;

  /// Asistencia (%) por semana; null = semana sin clases.
  final List<double?> weekly;

  /// Número de la primera semana de [weekly] (empieza en 1).
  final int weeklyStart;
  final List<StatsStudent> students;
  final bool isSample;

  int get criticalCount => students.where((s) => s.isCritical).length;
  int get attentionCount => students.where((s) => s.isAttention).length;
  int get inOrderCount => students.where((s) => s.isInOrder).length;
  double get progress =>
      total == 0 ? 0 : (held / total).clamp(0.0, 1.0).toDouble();
}

// ---------------------------------------------------------------------------
// DATOS REALES (cursos creados por el docente)
// ---------------------------------------------------------------------------
double? _weekRate(
  List<SessionAttendance> list,
  Map<String, DateTime?> enrollmentDates,
) {
  if (list.isEmpty || enrollmentDates.isEmpty) {
    return null;
  }

  var present = 0;
  var possible = 0;

  for (final session in list) {
    for (final entry in enrollmentDates.entries) {
      final studentId = entry.key;
      final enrolledAt = entry.value;

      if (!isSessionComputable(
        endsAt: session.endsAt,
        enrolledAt: enrolledAt,
      )) {
        continue;
      }

      possible++;

      if (session.presentIds.contains(studentId)) {
        present++;
      }
    }
  }

  return possible == 0 ? null : present * 100 / possible;
}

CourseStatsVm buildRealStats({
  required CreatedCourse course,
  required List<EnrolledStudent> enrolled,
  required List<SessionAttendance> sessions,
  required DateTime now,
  List<JustificationInfo> justifications = const [],
}) {
  // Solamente se contabilizan las sesiones finalizadas.
  final closedSessions = sessions.where((s) => s.isClosed).toList();

  // Fecha de matriculación de cada estudiante.
  final enrollmentDates = <String, DateTime?>{
    for (final student in enrolled) student.id: student.enrolledAt,
  };

  // Utilizamos la misma calculadora del detalle del curso.
  final summary = calculateCourseAttendance(
    courseId: course.id,
    studentIds: enrolled.map((e) => e.id),
    sessions: closedSessions,
    justifications: justifications,
    enrollmentDates: enrollmentDates,
  );

  final held = summary.held;

  // Total de sesiones de referencia.
  final effectiveTotal = course.referenceSessions(held);

  // Máximo de faltas permitidas.
  final maxAbsences = course.effectiveMaxAbsences(held);

  final summariesByStudent = {for (final s in summary.students) s.studentId: s};

  final students = <StatsStudent>[];

  for (final e in enrolled) {
    final result = summariesByStudent[e.id]!;

    // Solicitudes de justificación pendientes de aprobación.
    final computableSessionIds = closedSessions
        .where(
          (s) =>
              isSessionComputable(endsAt: s.endsAt, enrolledAt: e.enrolledAt),
        )
        .map((s) => s.sessionId)
        .toSet();

    final pendingJustifications = justifications
        .where(
          (j) =>
              j.courseId == course.id &&
              j.studentId == e.id &&
              j.status == JustificationStatus.pending &&
              computableSessionIds.contains(j.sessionId),
        )
        .length;

    students.add(
      StatsStudent(
        id: e.id,
        name: e.name,
        code: e.code,
        absences: result.unjustified,
        justifiedAbsences: result.justified,
        pendingRecords: result.pending,
        attended: result.attended,
        held: result.held,
        totalSessions: effectiveTotal,
        maxAbsences: maxAbsences,
        pendingJustifications: pendingJustifications,
      ),
    );
  }

  // Estadísticas semanales.
  var weekly = <double?>[];
  var week = 1;
  var weeklyStart = 1;
  var active = false;

  if (closedSessions.isNotEmpty) {
    final first = closedSessions
        .map((s) => s.startsAt)
        .reduce((a, b) => a.isBefore(b) ? a : b);

    int weekOf(DateTime d) => d.difference(first).inDays ~/ 7;

    final current = weekOf(now) < 0 ? 0 : weekOf(now);

    final startWeek = current >= 10 ? current - 9 : 0;

    week = current + 1;
    weeklyStart = startWeek + 1;

    weekly = [
      for (var w = startWeek; w <= current; w++)
        _weekRate(
          closedSessions.where((s) => weekOf(s.startsAt) == w).toList(),
          enrollmentDates,
        ),
    ];
  }

  active = sessions.any(
    (s) => !s.isClosed && !s.startsAt.isAfter(now) && s.endsAt.isAfter(now),
  );

  return CourseStatsVm(
    id: course.id,
    name: course.name,
    code: course.code,
    cycle: course.period,
    faculty: '',
    week: week,
    weekActive: active,
    held: held,
    total: effectiveTotal,
    maxAbsences: maxAbsences,
    marks: summary.marks,
    attendedMarks: summary.attended,
    justified: summary.justified,
    unjustified: summary.unjustified,
    pendingMarks: summary.pending,
    rate: summary.attendancePercent,
    weekly: weekly,
    weeklyStart: weeklyStart,
    students: students,
    isSample: false,
  );
}

/// Sesiones del curso con los estudiantes que tienen asistencia confirmada.
final courseAttendanceProvider = FutureProvider.autoDispose
    .family<List<SessionAttendance>, String>(
      (ref, courseId) =>
          ref.read(attendanceRepositoryProvider).loadCourseAttendance(courseId),
    );
