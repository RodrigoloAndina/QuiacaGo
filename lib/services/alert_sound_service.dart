import 'package:flutter/services.dart';

class AlertSoundService {
  static const _channel = MethodChannel('com.quiacago/alert_sound');

  static Future<void> play() async {
    try {
      final played = await _channel.invokeMethod<bool>('play') ?? false;
      if (!played) await SystemSound.play(SystemSoundType.alert);
    } on MissingPluginException {
      await SystemSound.play(SystemSoundType.alert);
    } on PlatformException {
      await SystemSound.play(SystemSoundType.alert);
    }
  }
}
