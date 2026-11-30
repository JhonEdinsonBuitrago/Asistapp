import '../../attendance/data/attendance_repository.dart';
import '../../justifications/data/justification_data.dart';

/// Determina si una sesión corresponde al período
/// de matriculación del estudiante.
bool isSessionComputable({
  required DateTime endsAt,
  required DateTime? enrolledAt,
}) {
  return enrolledAt == null || endsAt.isAfter(enrolledAt);
}

/// Resultado individual de asistencia de un estudiante.
class StudentAttendanceSummary {
  const StudentAttendanceSummary({
    required this.studentId,
    required this.held,
    required this.attended,
    required this.justified,
    required this.unjustified,
    required this.pending,
  });

  final String studentId;

  /// Sesiones finalizadas.
  final int held;

  /// Asistencias confirmadas.
  final int attended;

  /// Inasistencias justificadas y aprobadas.
  final int justified;

  /// Inasistencias injustificadas.
  final int unjustified;

  /// Registros pendientes de validación o revisión.
  final int pending;

  /// Faltas que afectan el límite académico.
  int get absences => unjustified;

  /// Total de sesiones sin asistencia confirmada.
  int get totalAbsences => justified + unjustified;

  bool get hasData => held > 0;

  /// Porcentaje real de asistencia.
  double get attendancePercent => held == 0 ? 0 : attended * 100 / held;

  /// Porcentaje de inasistencias injustificadas
  /// respecto a las sesiones realizadas.
  double get unjustifiedPercent => held == 0 ? 0 : unjustified * 100 / held;

  /// Porcentaje de inasistencias justificadas.
  double get justifiedPercent => held == 0 ? 0 : justified * 100 / held;

  /// Porcentaje de faltas respecto al total del curso.
  double courseFaultPercent(int totalSessions) =>
      totalSessions <= 0 ? 0 : unjustified * 100 / totalSessions;

  /// Faltas disponibles antes de exceder el límite.
  int remainingAbsences(int maxAbsences) => maxAbsences - unjustified;
}

/// Calcula la asistencia individual utilizando las
/// sesiones finalizadas y las justificaciones del curso.
StudentAttendanceSummary calculateStudentAttendance({
  required String courseId,
  required String studentId,
  required List<SessionAttendance> sessions,
  required List<JustificationInfo> justifications,
  DateTime? enrolledAt,
}) {
  final closedSessions = sessions.where((s) {
    return s.isClosed &&
        isSessionComputable(endsAt: s.endsAt, enrolledAt: enrolledAt);
  }).toList();

  // Justificaciones aprobadas de este estudiante.
  final approvedSessionIds = justifications
      .where(
        (j) =>
            j.courseId == courseId &&
            j.studentId == studentId &&
            j.status == JustificationStatus.approved,
      )
      .map((j) => j.sessionId)
      .toSet();

  // Justificaciones pendientes de revisión.
  final pendingSessionIds = justifications
      .where(
        (j) =>
            j.courseId == courseId &&
            j.studentId == studentId &&
            j.status == JustificationStatus.pending,
      )
      .map((j) => j.sessionId)
      .toSet();

  var attended = 0;
  var justified = 0;
  var unjustified = 0;
  var pending = 0;

  for (final session in closedSessions) {
    // 1. Asistencia confirmada.
    if (session.presentIds.contains(studentId)) {
      attended++;
      continue;
    }

    // 2. Inasistencia justificada y aprobada.
    if (approvedSessionIds.contains(session.sessionId)) {
      justified++;
      continue;
    }

    // 3. Registro o justificación pendiente.
    if (session.unresolvedIds.contains(studentId) ||
        pendingSessionIds.contains(session.sessionId)) {
      pending++;
      continue;
    }

    // 4. Inasistencia injustificada.
    unjustified++;
  }

  return StudentAttendanceSummary(
    studentId: studentId,
    held: closedSessions.length,
    attended: attended,
    justified: justified,
    unjustified: unjustified,
    pending: pending,
  );
}

/// Resultado general de asistencia de un curso.
class CourseAttendanceSummary {
  const CourseAttendanceSummary({required this.held, required this.students});

  final int held;
  final List<StudentAttendanceSummary> students;

  /// Total de registros computables según
  /// la matriculación de cada estudiante.
  int get marks =>
      students.fold<int>(0, (total, student) => total + student.held);

  int get attended => students.fold<int>(0, (total, s) => total + s.attended);

  int get justified => students.fold<int>(0, (total, s) => total + s.justified);

  int get unjustified =>
      students.fold<int>(0, (total, s) => total + s.unjustified);

  int get pending => students.fold<int>(0, (total, s) => total + s.pending);

  /// Promedio real de asistencia del curso.
  double? get attendancePercent => marks == 0 ? null : attended * 100 / marks;

  double get justifiedPercent => marks == 0 ? 0 : justified * 100 / marks;

  double get unjustifiedPercent => marks == 0 ? 0 : unjustified * 100 / marks;

  double get pendingPercent => marks == 0 ? 0 : pending * 100 / marks;
}

/// Calcula el resumen general a partir de los resultados
/// individuales de todos los estudiantes matriculados.
/// Calcula el resumen general a partir de los resultados
/// individuales de todos los estudiantes matriculados.
CourseAttendanceSummary calculateCourseAttendance({
  required String courseId,
  required Iterable<String> studentIds,
  required List<SessionAttendance> sessions,
  required List<JustificationInfo> justifications,
  required Map<String, DateTime?> enrollmentDates,
}) {
  final closedSessions = sessions.where((s) => s.isClosed).toList();

  final students = studentIds
      .toSet()
      .map(
        (studentId) => calculateStudentAttendance(
          courseId: courseId,
          studentId: studentId,
          sessions: closedSessions,
          justifications: justifications,
          enrolledAt: enrollmentDates[studentId],
        ),
      )
      .toList();

  return CourseAttendanceSummary(
    held: closedSessions.length,
    students: students,
  );
}
