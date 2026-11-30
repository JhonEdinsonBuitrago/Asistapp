import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/student_courses_data.dart';

class EnrollmentInfoCard extends StatelessWidget {
  const EnrollmentInfoCard({super.key, required this.a});

  final CourseAttendance a;

  @override
  Widget build(BuildContext context) {
    if (a.previousSessions == 0) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFE8EFF9),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFD3E2F7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.info_outline, size: 19, color: AppColors.navy),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Matriculación posterior al inicio del curso',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _infoRow('Total de sesiones dictadas', a.courseHeld),
          const SizedBox(height: 8),
          _infoRow('Anteriores a tu matrícula', a.previousSessions),
          const SizedBox(height: 8),
          _infoRow('Sesiones computables', a.computableSessions),
          const Divider(height: 22, color: Color(0xFFD3E2F7)),
          const Text(
            'Las sesiones anteriores a tu matriculación '
            'no afectan tus asistencias, inasistencias '
            'ni tu nivel de riesgo académico.',
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, int value) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '$value',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.navy,
          ),
        ),
      ],
    );
  }
}
