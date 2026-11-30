import 'course_repository.dart';
import 'enrollment_repository.dart';
import '../../attendance/data/attendance_repository.dart';
import 'attendance_calculator.dart';
import '../../justifications/data/justification_data.dart';

enum CourseTone { excellent, normal, risk, optimal }

enum RosterStatus {
  perfect,
  excellent,
  ok,
  regular,
  attention,
  risk,
  lost,
  none,
}

enum RosterGroup { ok, regular, risk, none }

class RosterStudent {
  const RosterStudent({
    required this.id,
    required this.name,
    required this.code,
    required this.absences,
    required this.attendance,
    this.starred = false,
    this.noData = false,
    this.justifiedAbsences = 0,
    this.pendingRecords = 0,
    this.heldSessions = 0,
    this.attendedSessions = 0,
  });

  final String id;
  final String name;
  final String code;
  final int absences;

  /// Sesiones computables desde la matriculación.
  final int heldSessions;

  /// Asistencias confirmadas.
  final int attendedSessions;

  /// Inasistencias justificadas y aprobadas.
  final int justifiedAbsences;

  /// Registros pendientes de validación.
  final int pendingRecords;
  final bool noData;

  /// Porcentaje de asistencia.
  final int attendance;
  final bool starred;

  String get initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  RosterStatus status(int maxAbsences) {
    if (noData) return RosterStatus.none;

    if (absences > maxAbsences) {
      return RosterStatus.lost;
    }

    if (absences == 0) {
      if (attendance == 100) {
        return RosterStatus.perfect;
      }

      return RosterStatus.excellent;
    }

    final remaining = maxAbsences - absences;

    if (remaining == 0) return RosterStatus.risk;
    if (remaining == 1) return RosterStatus.attention;
    if (remaining == 2) return RosterStatus.attention;
    if (remaining == 3) return RosterStatus.regular;

    return RosterStatus.ok;
  }

  RosterGroup group(int maxAbsences) {
    if (noData) return RosterGroup.none;

    final currentStatus = status(maxAbsences);

    return switch (currentStatus) {
      RosterStatus.lost || RosterStatus.risk => RosterGroup.risk,

      RosterStatus.attention || RosterStatus.regular => RosterGroup.regular,

      RosterStatus.none => RosterGroup.none,

      _ => RosterGroup.ok,
    };
  }

  String faultsText(int maxAbsences) {
    if (noData) return 'Sin registros aún';

    final parts = <String>['$absences ${absences == 1 ? 'falta' : 'faltas'}'];

    if (justifiedAbsences > 0) {
      parts.add(
        '$justifiedAbsences '
        '${justifiedAbsences == 1 ? 'justificada' : 'justificadas'}',
      );
    }

    if (pendingRecords > 0) {
      parts.add(
        '$pendingRecords '
        '${pendingRecords == 1 ? 'pendiente' : 'pendientes'}',
      );
    }

    final base = parts.join(' • ');

    if (absences > maxAbsences) {
      return '$base (Límite excedido)';
    }

    if (absences > 0 && absences == maxAbsences) {
      return '$base (Al límite)';
    }

    return base;
  }
}

class CourseDetailVm {
  const CourseDetailVm({
    required this.id,
    required this.name,
    required this.code,
    required this.cycle,
    required this.heldSessions,
    required this.totalSessions,
    required this.maxAbsences,
    required this.hasClassToday,
    required this.students,
    required this.isSample,
    this.section,
    this.scheduleLabel,
    this.room,
    this.attendance,
    this.facultyDelta,
    this.tone,
  });

  final String id;
  final String name;
  final String code;
  final String? section;
  final String cycle;
  final String? scheduleLabel;
  final String? room;
  final int heldSessions;
  final int totalSessions;

  /// Promedio de asistencia del curso; null si aún no hay sesiones.
  final double? attendance;

  /// Diferencia con el promedio de la facultad, en puntos porcentuales.
  final double? facultyDelta;
  final CourseTone? tone;
  final int maxAbsences;
  final bool hasClassToday;
  final List<RosterStudent> students;
  final bool isSample;

  double get progress => totalSessions == 0 ? 0 : heldSessions / totalSessions;
  int get progressPercent => (progress * 100).round();

  int countOf(RosterGroup g) =>
      students.where((s) => s.group(maxAbsences) == g).length;
}

/// Detalle de un curso real creado por el docente (aún sin matrícula).

RosterStudent rosterFromEnrolled(
  EnrolledStudent e, {
  String courseId = '',
  List<SessionAttendance> sessions = const [],
  List<JustificationInfo> justifications = const [],
  StudentAttendanceSummary? summary,
}) {
  final result =
      summary ??
      calculateStudentAttendance(
        courseId: courseId,
        studentId: e.id,
        sessions: sessions,
        justifications: justifications,
        enrolledAt: e.enrolledAt,
      );

  return RosterStudent(
    id: e.id,
    name: e.name,
    code: e.code,
    absences: result.unjustified,
    heldSessions: result.held,
    attendedSessions: result.attended,
    justifiedAbsences: result.justified,
    pendingRecords: result.pending,
    attendance: result.attendancePercent.round(),
    noData: !result.hasData,
  );
}

CourseDetailVm courseDetailFromCreated(
  CreatedCourse c, {
  List<EnrolledStudent> enrolled = const [],
  List<SessionAttendance> sessions = const [],
  List<JustificationInfo> justifications = const [],
}) {
  final summary = calculateCourseAttendance(
    courseId: c.id,
    studentIds: enrolled.map((e) => e.id),
    sessions: sessions,
    justifications: justifications,
    enrollmentDates: {
      for (final student in enrolled) student.id: student.enrolledAt,
    },
  );

  final summariesByStudent = {
    for (final student in summary.students) student.studentId: student,
  };

  final now = DateTime.now();

  // Si el curso finalizó, se utiliza el número
  // real de sesiones realizadas.
  final isFinished = c.status == 'finished';

  final effectiveTotal = isFinished ? summary.held : c.totalSessions;

  // Máximo permitido: 20% del total de sesiones.
  final maxAbsences = effectiveTotal * CourseRepository.tolerancePercent ~/ 100;

  return CourseDetailVm(
    id: c.id,
    name: c.name,
    code: c.code,
    cycle: c.period,
    heldSessions: summary.held,
    totalSessions: effectiveTotal,
    maxAbsences: maxAbsences,
    hasClassToday: sessions.any(
      (s) =>
          s.startsAt.year == now.year &&
          s.startsAt.month == now.month &&
          s.startsAt.day == now.day,
    ),
    attendance: summary.attendancePercent,
    students: enrolled.map((e) {
      return rosterFromEnrolled(
        e,
        courseId: c.id,
        sessions: sessions,
        justifications: justifications,
        summary: summariesByStudent[e.id],
      );
    }).toList(),
    isSample: false,
  );
}
