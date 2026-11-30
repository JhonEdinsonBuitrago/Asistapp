import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../data/student_courses_data.dart';

class StudentCalendarScreen extends ConsumerStatefulWidget {
  const StudentCalendarScreen({super.key});

  @override
  ConsumerState<StudentCalendarScreen> createState() =>
      _StudentCalendarScreenState();
}

class _StudentCalendarScreenState extends ConsumerState<StudentCalendarScreen> {
  DateTime _selectedDay = DateUtils.dateOnly(DateTime.now());

  static const _months = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];

  String _formatDate(DateTime date) {
    return '${date.day} de ${_months[date.month - 1]} de ${date.year}';
  }

  String _formatTime(DateTime date) {
    final local = date.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');

    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(studentOverviewProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.navy,
        elevation: 0,
        title: const Text(
          'Calendario académico',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: async.when(
              data: _content,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'No se pudo cargar el calendario.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () {
                          ref.invalidate(studentOverviewProvider);
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(StudentOverview overview) {
    final sessions = <_CalendarSession>[];

    for (final attendance in overview.courses) {
      for (final entry in attendance.entries) {
        if (!entry.session.hasEnded) continue;

        sessions.add(
          _CalendarSession(courseName: attendance.course.name, entry: entry),
        );
      }
    }

    sessions.sort(
      (a, b) => a.entry.session.startsAt.compareTo(b.entry.session.startsAt),
    );

    final today = DateUtils.dateOnly(DateTime.now());

    var firstDate = DateTime(today.year - 1, 1, 1);

    if (sessions.isNotEmpty) {
      final earliest = DateUtils.dateOnly(
        sessions.first.entry.session.startsAt.toLocal(),
      );

      if (earliest.isBefore(firstDate)) {
        firstDate = earliest;
      }
    }

    final selectedSessions = sessions.where((item) {
      return DateUtils.isSameDay(
        item.entry.session.startsAt.toLocal(),
        _selectedDay,
      );
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        const Text(
          'Consulta tus asistencias por fecha.',
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
        const SizedBox(height: 16),

        // Calendario
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                color: Color(0x100B3A5E),
                blurRadius: 14,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Theme(
            data: Theme.of(context).copyWith(
              colorScheme: Theme.of(context).colorScheme
                  .copyWith(primary: AppColors.navy, onPrimary: Colors.white),
            ),
            child: CalendarDatePicker(
              initialDate: _selectedDay,
              firstDate: firstDate,
              lastDate: today,
              currentDate: today,
              onDateChanged: (date) {
                setState(() {
                  _selectedDay = date;
                });
              },
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Leyenda
        const Wrap(
          spacing: 14,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            _CalendarLegend(color: Color(0xFF066A5C), label: 'Presente'),
            _CalendarLegend(color: Color(0xFFD92D20), label: 'Injustificada'),
            _CalendarLegend(color: Color(0xFFB45309), label: 'Justificada'),
            _CalendarLegend(color: Color(0xFF64748B), label: 'En proceso'),
          ],
        ),

        const SizedBox(height: 24),

        Text(
          _formatDate(_selectedDay),
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppColors.navy,
          ),
        ),

        const SizedBox(height: 4),

        Text(
          '${selectedSessions.length} '
          '${selectedSessions.length == 1 ? 'sesión registrada' : 'sesiones registradas'}',
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),

        const SizedBox(height: 14),

        if (selectedSessions.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Column(
              children: [
                Icon(
                  Icons.event_available_outlined,
                  size: 40,
                  color: AppColors.textMuted,
                ),
                SizedBox(height: 12),
                Text(
                  'No hay sesiones registradas para este día.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted, height: 1.4),
                ),
              ],
            ),
          ),

        for (final item in selectedSessions)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _sessionCard(item),
          ),
      ],
    );
  }

  Widget _sessionCard(_CalendarSession item) {
    final entry = item.entry;

    final (label, color, icon) = switch (entry.kind) {
      EntryKind.present => (
        'Presente',
        const Color(0xFF066A5C),
        Icons.check_circle_outline,
      ),
      EntryKind.absent => (
        'Falta injustificada',
        const Color(0xFFD92D20),
        Icons.cancel_outlined,
      ),
      EntryKind.justified => (
        'Falta justificada',
        const Color(0xFFB45309),
        Icons.verified_outlined,
      ),
      _ => ('En proceso', const Color(0xFF64748B), Icons.schedule),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border(left: BorderSide(color: color, width: 4)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: color.withAlpha(22),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.courseName,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_formatTime(entry.session.startsAt)}'
                  ' - '
                  '${_formatTime(entry.session.endsAt)}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CalendarSession {
  const _CalendarSession({required this.courseName, required this.entry});

  final String courseName;
  final ClassEntry entry;
}

class _CalendarLegend extends StatelessWidget {
  const _CalendarLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
        ),
      ],
    );
  }
}
