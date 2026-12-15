import '../../core/widgets/brand.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter/material.dart';
import '../../core/widgets/responsive_form_body.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/theme/app_colors.dart';
import '../../services/auth_service.dart';
import 'inicio_pasajero_screen.dart';
import '../legal/legal_screen.dart';

class LoginPasajeroScreen extends StatefulWidget {
  const LoginPasajeroScreen({super.key});

  @override
  State<LoginPasajeroScreen> createState() => _LoginPasajeroScreenState();
}

class _LoginPasajeroScreenState extends State<LoginPasajeroScreen> {
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _isLoading = false;
  String? _errorMsg;
  bool _emailNotConfirmed = false;

  Future<void> _ingresarPasajero() async {
    final input = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (input.isEmpty || !input.contains('@') || password.isEmpty) {
      setState(() => _errorMsg = 'Ingrese correo y contraseña');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMsg = null;
      _emailNotConfirmed = false;
    });

    try {
      final auth = AuthService();
      await auth.signIn(identifier: input, password: password);
      final data = await auth.currentProfile();

      if (data != null) {
        if (data['role'] != 'passenger') {
          await auth.logout();
          if (mounted) {
            setState(() {
              _isLoading = false;
              _errorMsg = 'Esta cuenta no pertenece a un pasajero';
            });
          }
          return;
        }
        final suspension = AuthService.suspensionMessage(data);
        if (suspension != null) {
          await auth.logout();
          if (mounted) {
            setState(() {
              _isLoading = false;
              _errorMsg = suspension;
            });
          }
          return;
        }
        InicioPasajeroScreen.passengerName =
            data['full_name']?.toString() ?? 'Pasajero';
        InicioPasajeroScreen.passengerPhone =
            data['phone']?.toString() ?? input;
      } else {
        throw StateError('Perfil de pasajero inexistente');
      }

      if (mounted) {
        setState(() => _isLoading = false);
        context.go('/pasajero-home');
      }
    } on AuthException catch (e) {
      if (mounted) {
        final unconfirmed = e.code == 'email_not_confirmed' ||
            e.message.toLowerCase().contains('not confirmed');
        setState(() {
          _isLoading = false;
          _emailNotConfirmed = unconfirmed;
          _errorMsg = unconfirmed
              ? 'Primero verificá tu correo desde el enlace que te enviamos.'
              : 'Correo o contraseña incorrectos.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMsg = 'No se pudo conectar. Intentá nuevamente.';
        });
      }
    }
  }

  Future<void> _reenviarConfirmacion() async {
    try {
      await AuthService().resendSignupConfirmation(_emailCtrl.text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('Correo de verificación reenviado. Revisá también Spam.'),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo reenviar: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: ResponsiveFormBody(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 30),
              Center(
                child: Column(
                  children: [
                    const CardonLogo(size: 64),
                    const SizedBox(height: BrandSpace.sm),
                    const LaQuiacaGoWordmark(size: 24),
                    const SizedBox(height: BrandSpace.sm),
                    Text('Pasajero', style: BrandType.heading(16)),
                    const Text(
                      'Solicita Taxis Habilitados en La Quiaca',
                      style: TextStyle(fontSize: 14, color: AppColors.outline),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 36),
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: BrandColors.card,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: const [
                    BrandShadow.card,
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Acceso pasajeros',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: BrandColors.success,
                        letterSpacing: 1,
                      ),
                    ),
                    if (_errorMsg != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: BrandColors.danger.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(LucideIcons.alertCircle,
                                color: BrandColors.danger, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(_errorMsg!,
                                    style: const TextStyle(
                                        fontSize: 12,
                                        color: BrandColors.danger,
                                        fontWeight: FontWeight.w600))),
                          ],
                        ),
                      ),
                      if (_emailNotConfirmed)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _reenviarConfirmacion,
                            child: const Text('REENVIAR VERIFICACIÓN'),
                          ),
                        ),
                    ],
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      textCapitalization: TextCapitalization.none,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: 'Correo electrónico',
                        prefixIcon: const Icon(LucideIcons.mail,
                            color: BrandColors.success),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _passwordCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'Contraseña de Pasajero',
                        prefixIcon: const Icon(LucideIcons.lock,
                            color: BrandColors.success),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                            onPressed: () =>
                                context.push('/recuperar-password'),
                            child: const Text('Olvidé mi contraseña'))),
                    TextButton.icon(
                        onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                                builder: (_) => const LegalScreen())),
                        icon: const Icon(LucideIcons.shield),
                        label: const Text('Condiciones y privacidad')),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _ingresarPasajero,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: BrandColors.success,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(40)),
                        ),
                        child: _isLoading
                            ? const CircularProgressIndicator(
                                color: BrandColors.card)
                            : const Text(
                                'Ingresar a QuiacaGo pasajero',
                                style: TextStyle(
                                    fontSize: 14, fontWeight: FontWeight.bold),
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: () => context.push('/registro-pasajero'),
                        icon: const Icon(LucideIcons.userPlus,
                            color: BrandColors.success),
                        label: const Text(
                          '¿Nuevo Pasajero? Registrate aquí',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: BrandColors.success),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(
                              color: BrandColors.success, width: 1.5),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(40)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
