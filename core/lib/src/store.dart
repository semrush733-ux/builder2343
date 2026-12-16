import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the app token in the phone's secure storage (Keychain / Keystore).
class RoyalStore {
  RoyalStore(String appParam) : _key = 'royal_net_${appParam}_token';

  final String _key;
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<String?> readToken() async {
    try {
      final t = await _storage.read(key: _key);
      return (t == null || t.isEmpty) ? null : t;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveToken(String token) => _storage.write(key: _key, value: token);

  Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
  }
}
