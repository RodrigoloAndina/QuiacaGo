import '../../core/widgets/brand.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../services/auth_service.dart';
import '../../services/driver_session_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 350), () {
      if (mounted) _resolveSession();
    });
  }

  Future<void> _resolveSession() async {
    Map<String, dynamic>? profile;
    try {
      profile = await AuthService().currentProfile();
      if (profile?['role'] == 'driver') {
        await AuthService().refreshDriverCompliance();
        profile = await AuthService().currentProfile();
      }
    } catch (_) {
      if (AuthService().hasSession && await DriverSessionService().restore()) {
        if (mounted) context.go('/home');
        return;
      }
    }
    if (!mounted) return;
    if (profile?['role'] == 'driver') {
      if (AuthService.suspensionMessage(profile) != null) {
        await AuthService().logout();
        if (mounted) context.go('/login');
        return;
      }
      DriverSessionService().setSession(
        id: profile!['id'].toString(),
        fullName: profile['full_name']?.toString() ?? 'Conductor',
        phone: profile['phone']?.toString() ?? '',
        vehicleInfo: profile['vehicle_info']?.toString() ?? '',
        plate: profile['plate']?.toString() ?? '',
        taxiNumber: profile['taxi_number']?.toString() ?? '',
        approvedUntil: profile['approved_until']?.toString(),
      );
      final approvedUntil =
          DateTime.tryParse(profile['approved_until']?.toString() ?? '');
      final enabled = profile['is_approved'] == true &&
          (approvedUntil == null || approvedUntil.isAfter(DateTime.now()));
      context.go(enabled ? '/home' : '/cuenta-pendiente');
    } else if (AuthService().hasSession &&
        await DriverSessionService().restore()) {
      if (mounted) context.go('/home');
    } else {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) => const BrandSplash(role: 'Conductor');
}
