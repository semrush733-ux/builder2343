import '../api.dart';
import '../config.dart';
import '../store.dart';
import 'json.dart';

/// A signed-in app: talks to the website with the saved token.
class RoyalAppSession {
  RoyalAppSession({required this.config, required this.token, this.name = ''})
      : api = RoyalApi(config),
        store = RoyalStore(config.appParam);

  final RoyalConfig config;
  final String token;
  final RoyalApi api;
  final RoyalStore store;

  /// Name of the signed-in person.
  String name;

  /// Called when the website says the login has ended.
  void Function()? onExpired;

  Json? _options;

  Future<Json> _guard(Future<Json> Function() call) async {
    try {
      return await call();
    } on RoyalApiException catch (e) {
      if (e.isExpired) onExpired?.call();
      rethrow;
    }
  }

  /// GET request.
  Future<Json> get(String path, {Map<String, String>? query}) =>
      _guard(() => api.request(path, query: query, token: token));

  /// POST request with a JSON body.
  Future<Json> post(String path, [Map<String, dynamic> body = const {}]) =>
      _guard(() => api.request(path, body: body, token: token));

  /// POST with a file.
  Future<Json> upload(String path, Map<String, String> fields, String fileField, String? filePath) =>
      _guard(() => api.upload(path, fields: fields, fileField: fileField, filePath: filePath, token: token));

  /// Admin lists used by forms (packages, areas, payment ways). Cached.
  Future<Json> adminOptions({bool refresh = false}) async {
    if (_options != null && !refresh) return _options!;
    return _options = await get('admin/options');
  }

  void clearOptions() => _options = null;

  /// Log out on the website and forget the token on the phone.
  Future<void> logout() async {
    await api.logout(token);
    await store.clear();
  }

  /// Image URL of a payment screenshot (send [headers] with it).
  String proofUrl(int paymentId) => config.api('admin/payments/$paymentId/proof').toString();

  Map<String, String> get headers => {'X-Royal-Token': token};
}
