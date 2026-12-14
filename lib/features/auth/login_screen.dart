import 'package:flutter/material.dart';
import '../../core/widgets/responsive_form_body.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/theme/app_colors.dart';
import '../../services/auth_service.dart';
import '../../services/driver_session_service.dart';
import '../../services/pending_driver_registration_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;

  String? _errorMessage;
  bool _emailNotConfirmed = false;

  Future<void> _handleLogin() async {
    final phone = _phoneController.text.trim();
    final password = _passwordController.text;

    if (phone.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Ingresá tu correo y contraseña.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _emailNotConfirmed = false;
    });

    try {
      final auth = AuthService();
      await auth.signIn(identifier: phone, password: password);
      var data = await auth.currentProfile();

      if (data?['role'] == 'driver') {
        try {
          await auth.refreshDriverCompliance();
          data = await auth.currentProfile();
        } catch (_) {
          // El servidor volverá a validar obligatoriamente al conectarse.
        }
      }

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (data == null) {
        // Usuario NO registrado
        setState(() => _errorMessage =
            'No encontramos tu perfil. Contactá a soporte para revisar tu registro.');
        return;
      }

      if (data['role'] != 'driver') {
        await auth.logout();
        setState(
            () => _errorMessage = 'Esta cuenta no pertenece a un conductor.');
        return;
      }

      final suspension = AuthService.suspensionMessage(data);
      if (suspension != null) {
        await auth.logout();
        if (mounted) setState(() => _errorMessage = suspension);
        return;
      }

      try {
        final uploaded = await PendingDriverRegistrationService()
            .uploadIfPresent(data['id'].toString());
        if (uploaded && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Legajo pendiente enviado correctamente.'),
          ));
        }
      } catch (_) {
        // El archivo queda guardado para reintentar en el próximo ingreso.
      }

      // Guardar datos reales en DriverSessionService
      DriverSessionService().setSession(
        id: data['id']?.toString() ?? 'driver_${data['phone']}',
        fullName: data['full_name'] ?? 'Conductor Habilitado',
        phone: data['phone'] ?? phone,
        vehicleInfo: data['vehicle_info'] ?? 'Taxi Habilitado',
        plate: data['plate'] ?? '',
        taxiNumber: data['taxi_number'] ?? '',
        approvedUntil: data['approved_until']?.toString(),
      );

      // Verificar si fue APROBADO y si NINGUNO de sus documentos o habilitación venció
      final bool isApproved = data['is_approved'] == true;
      String? motivoVencimiento;
      final now = DateTime.now();

      if (data['approved_until'] != null) {
        final d = DateTime.tryParse(data['approved_until'].toString());
        if (d != null && d.isBefore(now)) {
          motivoVencimiento = 'Permiso Municipal vencido';
        }
      }
      if (data['licencia_expiration'] != null) {
        final d = DateTime.tryParse(data['licencia_expiration'].toString());
        if (d != null && d.isBefore(now)) {
          motivoVencimiento = 'Licencia vencida';
        }
      }
      if (data['vtv_expiration'] != null) {
        final d = DateTime.tryParse(data['vtv_expiration'].toString());
        if (d != null && d.isBefore(now)) {
          motivoVencimiento = 'Revisión RTO/VTV vencida';
        }
      }
      if (data['seguro_expiration'] != null) {
        final d = DateTime.tryParse(data['seguro_expiration'].toString());
        if (d != null && d.isBefore(now)) {
          motivoVencimiento = 'Póliza de Seguro vencida';
        }
      }

      if (isApproved && motivoVencimiento == null) {
        context.go('/home');
      } else {
        context.go('/cuenta-pendiente');
      }
    } on AuthException catch (e) {
      if (mounted) {
        final unconfirmed = e.code == 'email_not_confirmed' ||
            e.message.toLowerCase().contains('not confirmed');
        setState(() {
          _isLoading = false;
          _emailNotConfirmed = unconfirmed;
          _errorMessage = unconfirmed
              ? 'Confirmá tu correo desde el enlace que te enviamos.'
              : 'Correo o contraseña incorrectos.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Correo o contraseña incorrectos, o no hay conexión.';
        });
      }
    }
  }

  Future<void> _resendConfirmation() async {
    try {
      await AuthService().resendSignupConfirmation(_phoneController.text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Correo reenviado. Revisá también la carpeta Spam.'),
        ));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo reenviar: $error')),
        );
      }
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _passwordController.dispose();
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
                    Container(
                      width: 72,
                      height: 72,
                      decoration: const BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.local_taxi,
                          size: 40, color: Colors.white),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'QuiacaGo Conductor',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
                      ),
                    ),
                    const Text(
                      'Aplicación Exclusiva para Taxis Habilitados',
                      style: TextStyle(fontSize: 13, color: AppColors.outline),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 36),
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 20,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ACCESO CONDUCTORES',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                        letterSpacing: 1,
                      ),
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline,
                                color: Color(0xFFEF4444), size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFFEF4444),
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_emailNotConfirmed)
                      TextButton.icon(
                        onPressed: _resendConfirmation,
                        icon: const Icon(Icons.mark_email_unread_outlined),
                        label: const Text('REENVIAR CORREO DE CONFIRMACIÓN'),
                      ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _phoneController,
                      keyboardType: TextInputType.emailAddress,
                      textCapitalization: TextCapitalization.none,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: 'Correo electrónico',
                        prefixIcon: const Icon(Icons.email_outlined,
                            color: AppColors.primary),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'Contraseña de Conductor',
                        prefixIcon: const Icon(Icons.lock_outline,
                            color: AppColors.primary),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _handleLogin,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(40)),
                        ),
                        child: _isLoading
                            ? const CircularProgressIndicator(
                                color: Colors.white)
                            : const Text(
                                'INGRESAR COMO CONDUCTOR',
                                style: TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.bold),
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
                        onPressed: () => context.push('/registro-conductor'),
                        icon: const Icon(Icons.person_add_alt_1,
                            color: AppColors.primary),
                        label: const Text(
                          '¿Nuevo Conductor? Registrate aquí',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.primary),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(
                              color: AppColors.primary, width: 1.5),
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
