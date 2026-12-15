import '../../core/widgets/brand.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../services/auth_service.dart';
import '../pasajero/inicio_pasajero_screen.dart';

class SplashPasajeroScreen extends StatefulWidget {
  const SplashPasajeroScreen({super.key});

  @override
  State<SplashPasajeroScreen> createState() => _SplashPasajeroScreenState();
}

class _SplashPasajeroScreenState extends State<SplashPasajeroScreen> {
  @override
  void initState() {
    super.initState();
    // Transición automática a la pantalla de Login de Pasajero en 2.5 segundos
    Timer(const Duration(milliseconds: 2500), _resolveSession);
  }

  Future<void> _resolveSession() async {
    Map<String, dynamic>? profile;
    try {
      profile = await AuthService().currentProfile();
    } catch (_) {
      if (AuthService().hasSession && mounted) {
        context.go('/pasajero-home');
        return;
      }
    }
    if (!mounted) return;
    if (profile?['role'] == 'passenger') {
      if (AuthService.suspensionMessage(profile) != null) {
        await AuthService().logout();
        if (mounted) context.go('/login-pasajero');
        return;
      }
      InicioPasajeroScreen.passengerName =
          profile!['full_name']?.toString() ?? 'Pasajero';
      InicioPasajeroScreen.passengerPhone = profile['phone']?.toString() ?? '';
      context.go('/pasajero-home');
    } else if (AuthService().hasSession) {
      context.go('/pasajero-home');
    } else {
      context.go('/login-pasajero');
    }
  }

  @override
  Widget build(BuildContext context) => const BrandSplash(role: 'Pasajero');
}
