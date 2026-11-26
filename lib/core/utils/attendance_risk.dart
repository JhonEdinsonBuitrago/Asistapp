/// Clasificación académica según las faltas computables.
enum AcademicRisk { optimal, regular, early, watch, limit, exceeded }

/// Sesiones utilizadas para calcular el límite de faltas.
///
/// Curso activo: sesiones programadas.
/// Curso finalizado: sesiones realmente dictadas.
int attendanceReferenceSessions({
  required int plannedSessions,
  required int heldSessions,
  required bool isFinished,
}) {
  final total = isFinished ? heldSessions : plannedSessions;

  return total < 0 ? 0 : total;
}

/// Máximo número de faltas sin exceder el porcentaje
/// de inasistencias permitido.
int calculateMaxAbsences({
  required int referenceSessions,
  double tolerancePercent = 20,
}) {
  if (referenceSessions <= 0) return 0;

  final tolerance = tolerancePercent.clamp(0.0, 100.0).toDouble();

  return (referenceSessions * tolerance / 100).floor();
}

/// Porcentaje de asistencia efectiva.
double? calculateAttendancePercent({
  required int attended,
  required int heldSessions,
}) {
  if (heldSessions <= 0) return null;

  return (attended * 100 / heldSessions).clamp(0.0, 100.0).toDouble();
}

/// Porcentaje de faltas computables respecto al
/// total de sesiones de referencia.
double calculateAcademicFaultPercent({
  required int absences,
  required int referenceSessions,
}) {
  if (referenceSessions <= 0) return 0.0;

  return absences * 100 / referenceSessions;
}

/// Determina el riesgo según las faltas injustificadas
/// y la cantidad de faltas permitidas.
AcademicRisk calculateAcademicRisk({
  required int absences,
  required int maxAbsences,
}) {
  if (absences <= 0) return AcademicRisk.optimal;

  final remaining = maxAbsences - absences;

  if (remaining < 0) return AcademicRisk.exceeded;
  if (remaining == 0) return AcademicRisk.limit;
  if (remaining == 1) return AcademicRisk.watch;
  if (remaining == 2) return AcademicRisk.early;
  if (remaining == 3) return AcademicRisk.regular;

  return AcademicRisk.optimal;
}

/// Indica si el estudiante alcanzó o superó el límite.
bool isCriticalRisk(AcademicRisk risk) {
  return risk == AcademicRisk.limit || risk == AcademicRisk.exceeded;
}

/// Indica si el estudiante se está acercando al límite.
bool isAttentionRisk(AcademicRisk risk) {
  return risk == AcademicRisk.watch || risk == AcademicRisk.early;
}

/// Etiqueta visible para el usuario.
String academicRiskLabel(AcademicRisk risk) {
  return switch (risk) {
    AcademicRisk.optimal => 'Al día',
    AcademicRisk.regular => 'Regular',
    AcademicRisk.early => 'Alerta temprana',
    AcademicRisk.watch => 'En observación',
    AcademicRisk.limit => 'Al límite',
    AcademicRisk.exceeded => 'Límite excedido',
  };
}
