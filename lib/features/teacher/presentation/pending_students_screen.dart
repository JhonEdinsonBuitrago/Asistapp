import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../data/course_repository.dart';
import '../data/enrollment_repository.dart';
import '../data/pending_enrollment_repository.dart';

const _amberFg = Color(0xFFB45309);
const _amberBg = Color(0xFFFFE8CC);
const _blueBg = Color(0xFFE3EBFA);
const _red = Color(0xFFD92D20);

class PendingStudentsScreen extends ConsumerStatefulWidget {
  const PendingStudentsScreen({super.key, required this.courseId});

  final String courseId;

  @override
  ConsumerState<PendingStudentsScreen> createState() =>
      _PendingStudentsScreenState();
}

class _PendingStudentsScreenState extends ConsumerState<PendingStudentsScreen> {
  final _search = TextEditingController();

  String _query = '';
  String? _deletingId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/teacher/course/${widget.courseId}');
    }
  }

  void _snack(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();

    if (parts.isEmpty) return '?';

    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }

    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'Fecha no disponible';

    final local = date.toLocal();

    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');

    return '$day/$month/${local.year}';
  }

  Future<void> _remove(PendingEnrollment student) async {
    if (_deletingId != null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text(
          'Eliminar matrícula pendiente',
          style: TextStyle(color: AppColors.navy, fontWeight: FontWeight.w800),
        ),
        content: Text(
          '¿Deseas eliminar a ${student.name} de la lista '
          'de estudiantes pendientes?\n\n'
          'El estudiante no será vinculado mediante esta '
          'matrícula pendiente cuando se registre.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;
    if (_deletingId != null) return;

    setState(() => _deletingId = student.id);

    try {
      await ref
          .read(pendingEnrollmentRepositoryProvider)
          .removePending(courseId: widget.courseId, pendingId: student.id);

      _snack('Matrícula pendiente eliminada.');
    } catch (_) {
      _snack(
        'No se pudo eliminar el registro. '
        'Verifica tu conexión y permisos.',
      );
    } finally {
      if (mounted) {
        setState(() => _deletingId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final courses = ref.watch(myCoursesProvider);

    final course = courses.value
        ?.where((c) => c.id == widget.courseId)
        .firstOrNull;

    final pendingAsync = ref.watch(pendingEnrollmentsProvider(widget.courseId));

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                _topBar(),
                Expanded(
                  child: pendingAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, stack) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.cloud_off_outlined,
                              size: 48,
                              color: AppColors.textMuted,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'No se pudieron cargar los estudiantes pendientes.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: () => ref.invalidate(
                                pendingEnrollmentsProvider(widget.courseId),
                              ),
                              child: const Text('Reintentar'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    data: (students) {
                      final pending = students
                          .where((s) => s.status == 'pending')
                          .toList();

                      final visible = pending.where((s) {
                        if (_query.isEmpty) return true;

                        return normalizeText(s.name).contains(_query) ||
                            normalizeText(s.code).contains(_query) ||
                            normalizeText(s.email).contains(_query);
                      }).toList();

                      return ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                        children: [
                          _courseHeader(
                            course?.name ?? 'Curso',
                            course?.code ?? '',
                          ),
                          const SizedBox(height: 14),
                          _summaryCard(pending.length),
                          const SizedBox(height: 12),
                          _infoCard(),
                          const SizedBox(height: 18),
                          _searchField(),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Lista de pendientes',
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.navy,
                                  ),
                                ),
                              ),
                              Text(
                                '${visible.length} registros',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (visible.isEmpty) _emptyState(pending.isEmpty),
                          for (final student in visible)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _studentCard(student),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 16, 8),
      child: Row(
        children: [
          TextButton.icon(
            onPressed: _back,
            icon: const Icon(Icons.arrow_back, size: 20, color: AppColors.navy),
            label: const Text(
              'Volver',
              style: TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const Expanded(
            child: Text(
              'Estudiantes pendientes',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
          ),
          const SizedBox(width: 24),
        ],
      ),
    );
  }

  Widget _courseHeader(String name, String code) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _blueBg,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.navy,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.school_outlined,
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'CURSO',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
                if (code.isNotEmpty)
                  Text(
                    code,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(int count) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x120B3A5E),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'PENDIENTES DE REGISTRO',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textMuted,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '$count',
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w800,
                    color: _amberFg,
                  ),
                ),
                const Text(
                  'Estudiantes por vincular',
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: _amberBg,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(Icons.groups_outlined, size: 32, color: _amberFg),
          ),
        ],
      ),
    );
  }

  Widget _infoCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _amberBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 21, color: _amberFg),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Estos estudiantes todavía no tienen una '
              'matrícula activa y no afectan las estadísticas '
              'de asistencia del curso.',
              style: TextStyle(fontSize: 12.5, height: 1.4, color: _amberFg),
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      controller: _search,
      onChanged: (value) {
        setState(() => _query = normalizeText(value));
      },
      decoration: InputDecoration(
        hintText: 'Buscar nombre, código o correo...',
        hintStyle: const TextStyle(color: Color(0xFF8A97A6), fontSize: 13),
        prefixIcon: const Icon(Icons.search, color: AppColors.textMuted),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                onPressed: () {
                  _search.clear();
                  setState(() => _query = '');
                },
                icon: const Icon(Icons.close),
              ),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFE1E8F4)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFE1E8F4)),
        ),
      ),
    );
  }

  Widget _studentCard(PendingEnrollment student) {
    final deleting = _deletingId == student.id;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x120B3A5E),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 23,
                backgroundColor: _amberBg,
                child: Text(
                  _initials(student.name),
                  style: const TextStyle(
                    color: _amberFg,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      student.name,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      student.code,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      student.email,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (deleting)
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton(
                  tooltip: 'Eliminar matrícula pendiente',
                  onPressed: _deletingId != null
                      ? null
                      : () => _remove(student),
                  icon: const Icon(Icons.delete_outline, color: _red),
                ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(color: Color(0xFFEFF3FA)),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Importado: ${_formatDate(student.createdAt)}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: _amberBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Pendiente',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _amberFg,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _emptyState(bool noStudents) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      child: Column(
        children: [
          Icon(
            noStudents ? Icons.group_add_outlined : Icons.search_off,
            size: 52,
            color: AppColors.textMuted,
          ),
          const SizedBox(height: 14),
          Text(
            noStudents
                ? 'No hay estudiantes pendientes'
                : 'No se encontraron estudiantes',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            noStudents
                ? 'Los estudiantes sin cuenta que importes '
                      'desde Excel o CSV aparecerán aquí.'
                : 'Intenta buscar con otro nombre, código o correo.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppColors.textMuted,
            ),
          ),
          if (noStudents) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () =>
                  context.push('/teacher/course/${widget.courseId}/students'),
              icon: const Icon(Icons.upload_file),
              label: const Text('Importar estudiantes'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.navy,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
