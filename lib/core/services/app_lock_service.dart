import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

class AppLockService {
  static const _storage = FlutterSecureStorage();
  static final _auth = LocalAuthentication();
  static const _pinKey = 'kawlani_app_pin';
  static const _enabledKey = 'kawlani_lock_enabled';

  static Future<bool> isLockEnabled() async {
    try {
      return (await _storage.read(key: _enabledKey)) == 'true';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setPin(String pin) async {
    await _storage.write(key: _pinKey, value: pin);
    await _storage.write(key: _enabledKey, value: 'true');
  }

  static Future<void> disableLock() async {
    await _storage.write(key: _enabledKey, value: 'false');
  }

  static Future<bool> verifyPin(String inputPin) async {
    final savedPin = await _storage.read(key: _pinKey);
    return savedPin != null && savedPin == inputPin;
  }

  static Future<bool> authenticateBiometric() async {
    try {
      final canCheck = await _auth.canCheckBiometrics;
      final isSupported = await _auth.isDeviceSupported();
      if (!canCheck && !isSupported) return false;
      return await _auth.authenticate(
        localizedReason: 'Authenticate to unlock KAWLANI Player',
      );
    } catch (_) {
      return false;
    }
  }
}
