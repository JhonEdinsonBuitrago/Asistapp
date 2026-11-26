import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/gradient_button.dart';
import '../data/auth_repository.dart';

class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  bool _checking = false;
  bool _sending = false;
  bool _signingOut = false;

  int _seconds = 0;
  Timer? _timer;

  bool get _busy => _checking || _sending || _signingOut;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _sendVerification();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _snack(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _errorMessage(String code) {
    return switch (code) {
      'too-many-requests' => 'Demasiados intentos. Espera unos minutos.',
      'network-request-failed' => 'Sin conexión a internet.',
      'no-current-user' => 'No hay una sesión activa.',
      'user-disabled' => 'Esta cuenta está deshabilitada.',
      'user-token-expired' =>
        'Tu sesión ha expirado. Inicia sesión nuevamente.',
      _ => 'No se pudo completar la operación ($code).',
    };
  }

  void _startCooldown() {
    _timer?.cancel();

    setState(() => _seconds = 60);

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      setState(() {
        if (_seconds > 0) {
          _seconds--;
        }
      });

      if (_seconds == 0) {
        timer.cancel();
      }
    });
  }

  Future<void> _sendVerification() async {
    if (_busy || _seconds > 0) return;

    setState(() => _sending = true);

    try {
      final repo = ref.read(authRepositoryProvider);

      final verified = await repo.checkEmailVerification();

      if (!mounted) return;

      if (verified) {
        await _continueToApp();
        return;
      }

      await repo.sendEmailVerification();

      if (!mounted) return;

      _startCooldown();

      _snack('Correo de verificación enviado correctamente.');
    } on FirebaseAuthException catch (e) {
      _snack(_errorMessage(e.code));
    } catch (_) {
      _snack('No se pudo enviar el correo. Intenta nuevamente.');
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  Future<void> _continueToApp() async {
    final repo = ref.read(authRepositoryProvider);
    final user = repo.currentUser;

    if (user == null) {
      if (mounted) context.go('/login');
      return;
    }

    final role = await repo.fetchRole(user.uid);

    if (!mounted) return;

    if (role != 'student' && role != 'teacher') {
      _snack('No se encontró un perfil válido.');
      return;
    }

    _snack('Correo verificado correctamente.');

    context.go(role == 'teacher' ? '/teacher' : '/student');
  }

  Future<void> _checkVerification() async {
    if (_busy) return;

    setState(() => _checking = true);

    try {
      final verified = await ref
          .read(authRepositoryProvider)
          .checkEmailVerification();

      if (!mounted) return;

      if (!verified) {
        _snack(
          'Tu correo todavía no ha sido verificado. '
          'Revisa el enlace que recibiste.',
        );

        return;
      }

      await _continueToApp();
    } on FirebaseAuthException catch (e) {
      _snack(_errorMessage(e.code));
    } catch (_) {
      _snack('No se pudo comprobar la verificación.');
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;

    setState(() => _signingOut = true);

    try {
      await ref.read(authRepositoryProvider).signOut();

      if (mounted) {
        context.go('/login');
      }
    } catch (_) {
      _snack('No se pudo cerrar la sesión.');
    } finally {
      if (mounted) {
        setState(() => _signingOut = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final email =
        ref.read(authRepositoryProvider).currentUser?.email ??
        'Correo no disponible';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  _topBar(),
                  const SizedBox(height: 28),

                  Container(
                    width: 86,
                    height: 86,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x140B3A5E),
                          blurRadius: 24,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.mark_email_read_outlined,
                      size: 44,
                      color: AppColors.green,
                    ),
                  ),

                  const SizedBox(height: 16),

                  const Text(
                    'ASISTAPP',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                      color: AppColors.green,
                    ),
                  ),

                  const SizedBox(height: 6),

                  const Text(
                    'Verifica tu correo',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),

                  const SizedBox(height: 10),

                  const Text(
                    'Confirma tu dirección de correo '
                    'electrónico para continuar.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: AppColors.textMuted,
                    ),
                  ),

                  const SizedBox(height: 24),

                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x140B3A5E),
                          blurRadius: 24,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _emailCard(email),

                        const SizedBox(height: 22),

                        const Text(
                          'Sigue estos pasos:',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),

                        const SizedBox(height: 16),

                        _step(1, 'Abre tu correo electrónico.'),
                        _step(2, 'Busca el mensaje de verificación.'),
                        _step(3, 'Presiona el enlace recibido.'),
                        _step(4, 'Regresa a AsistApp.'),

                        const SizedBox(height: 20),

                        GradientButton(
                          label: 'Ya verifiqué mi correo',
                          loading: _checking,
                          onPressed: _checkVerification,
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0E7A5F), Color(0xFF0B6B54)],
                          ),
                        ),

                        const SizedBox(height: 12),

                        OutlinedButton.icon(
                          onPressed: _busy || _seconds > 0
                              ? null
                              : _sendVerification,
                          icon: _sending
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh),
                          label: Text(
                            _sending
                                ? 'Enviando correo...'
                                : _seconds > 0
                                ? 'Reenviar en ${_seconds}s'
                                : 'Reenviar correo',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.navy,
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),

                        const SizedBox(height: 14),

                        const Text(
                          'Revisa también la carpeta '
                          'de correo no deseado o spam.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  TextButton.icon(
                    onPressed: _busy ? null : _signOut,
                    icon: const Icon(Icons.logout),
                    label: const Text('Cerrar sesión'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.navy,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Row(
      children: [
        const Icon(
          Icons.verified_user_outlined,
          color: AppColors.navy,
          size: 26,
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.chipBackground,
            borderRadius: BorderRadius.circular(24),
          ),
          child: const Text(
            'VERIFICACIÓN DE CUENTA',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
            ),
          ),
        ),
      ],
    );
  }

  Widget _emailCard(String email) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.chipBackground,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.email_outlined, color: AppColors.navy),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              email,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _step(int number, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFE3EBFA),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
