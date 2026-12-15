import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter/material.dart';
import '../../core/widgets/responsive_form_body.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_colors.dart';
import '../../services/auth_service.dart';
import '../../services/registration_validator.dart';
import 'inicio_pasajero_screen.dart';

class RegistroPasajeroScreen extends StatefulWidget {
  const RegistroPasajeroScreen({super.key});

  @override
  State<RegistroPasajeroScreen> createState() => _RegistroPasajeroScreenState();
}

class _RegistroPasajeroScreenState extends State<RegistroPasajeroScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nombreCtrl = TextEditingController();
  final _dniCtrl = TextEditingController();
  final _fechaNacCtrl = TextEditingController();
  final _telefonoCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();

  bool _isLoading = false;

  Future<void> _seleccionarFechaNacimiento() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime(2000, 1, 1),
      firstDate: DateTime(1930),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primary,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _fechaNacCtrl.text =
            '${picked.day.toString().padLeft(2, '0')}/${picked.month.toString().padLeft(2, '0')}/${picked.year}';
      });
    }
  }

  Future<void> _registrarsePasajero() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final nombre = _nombreCtrl.text.trim();
      final dni = _dniCtrl.text.trim();
      final fechaNac = _fechaNacCtrl.text.trim();
      final telefono =
          RegistrationValidator.digitsOnly(_telefonoCtrl.text.trim());
      final email = _emailCtrl.text.trim();
      final password = _passwordCtrl.text.trim();

      // La contraseña queda exclusivamente en Supabase Auth (hash seguro).
      final response = await AuthService().signUp(
        email: email,
        password: password,
        fullName: nombre,
        phone: telefono,
        role: 'passenger',
        extraData: {
          'dni': RegistrationValidator.digitsOnly(dni),
          'birth_date': _dateToIso(fechaNac),
        },
      );
      final isConfirmed = response.user?.emailConfirmedAt != null;
      if (!isConfirmed) {
        await AuthService().logout();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Revisá tu correo para confirmar la cuenta y luego ingresá.'),
          ));
          context.go('/login-pasajero');
        }
        return;
      }

      // Guardar localmente los datos para inicio de sesión inmediato
      InicioPasajeroScreen.passengerName = nombre;
      InicioPasajeroScreen.passengerPhone = telefono;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text('✅ Bienvenido a QuiacaGo, $nombre. Registro completado.'),
            backgroundColor: AppColors.statusAvailable,
          ),
        );
        context.go('/pasajero-home');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error al registrar: $e'),
              backgroundColor: BrandColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _dateToIso(String value) {
    final parts = value.split('/');
    return '${parts[2]}-${parts[1]}-${parts[0]}';
  }

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _dniCtrl.dispose();
    _fechaNacCtrl.dispose();
    _telefonoCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: BrandColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, color: AppColors.primary),
          onPressed: () => context.go('/login-pasajero'),
        ),
        title: const Text(
          'Registro de Pasajero',
          style: TextStyle(
              color: BrandColors.primaryPressed,
              fontWeight: FontWeight.bold,
              fontSize: 18),
        ),
      ),
      body: ResponsiveFormBody(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Crea tu cuenta de Pasajero',
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: BrandColors.primaryPressed),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Ingresa tus datos personales para solicitar taxis habilitados en La Quiaca.',
                  style: TextStyle(fontSize: 14, color: AppColors.outline),
                ),
                const SizedBox(height: 28),
                TextFormField(
                  controller: _nombreCtrl,
                  decoration: InputDecoration(
                    labelText: 'Nombre y Apellido completo',
                    hintText: 'Ej: María Gómez',
                    prefixIcon:
                        const Icon(LucideIcons.user, color: AppColors.primary),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  validator: (v) =>
                      RegistrationValidator.requiredText(v, 'El nombre'),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _dniCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Documento Nacional de Identidad (DNI)',
                    hintText: 'Ej: 38450123',
                    prefixIcon: const Icon(LucideIcons.contact,
                        color: AppColors.primary),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  validator: RegistrationValidator.dni,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _fechaNacCtrl,
                  readOnly: true,
                  onTap: _seleccionarFechaNacimiento,
                  decoration: InputDecoration(
                    labelText: 'Fecha de Nacimiento',
                    hintText: 'Dd/mm/aaaa',
                    prefixIcon: const Icon(LucideIcons.calendar,
                        color: AppColors.primary),
                    suffixIcon: const Icon(LucideIcons.chevronDown,
                        color: AppColors.primary),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  validator: (v) => v == null || v.isEmpty
                      ? 'Selecciona tu fecha de nacimiento'
                      : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _telefonoCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ()-]')),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Número de Teléfono Celular',
                    hintText: '+54 3885 401234',
                    prefixIcon: const Icon(LucideIcons.smartphone,
                        color: AppColors.primary),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  validator: RegistrationValidator.phone,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: 'Correo electrónico',
                    prefixIcon:
                        const Icon(LucideIcons.mail, color: AppColors.primary),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  validator: RegistrationValidator.email,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _passwordCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Contraseña de acceso',
                    prefixIcon:
                        const Icon(LucideIcons.lock, color: AppColors.primary),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  validator: RegistrationValidator.password,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _confirmPasswordCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Repetir contraseña',
                    prefixIcon: const Icon(LucideIcons.keyRound,
                        color: AppColors.primary),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  validator: (v) => RegistrationValidator.passwordConfirmation(
                      v, _passwordCtrl.text),
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton.icon(
                    onPressed: _isLoading ? null : _registrarsePasajero,
                    icon: _isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                color: BrandColors.card, strokeWidth: 2))
                        : const Icon(LucideIcons.arrowRight,
                            color: BrandColors.card),
                    label: Text(
                      _isLoading
                          ? 'Creando cuenta...'
                          : 'Crear mi cuenta e ingresar',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
