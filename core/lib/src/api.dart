import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'config.dart';

/// A problem the app shows to the user.
class RoyalApiException implements Exception {
  RoyalApiException(this.code, this.message, {this.errors = const {}, this.extra = const {}});

  /// Short code from the website, e.g. `wrong`, `unverified`, `offline`.
  final String code;

  /// Message ready to show.
  final String message;

  /// Field errors from sign up (`name`, `phone`, ...).
  final Map<String, String> errors;

  /// Other fields of the answer.
  final Map<String, dynamic> extra;

  bool get isExpired => code == 'expired';
  bool get isOffline => code == 'offline';

  @override
  String toString() => message;
}

/// A package customers can pick at sign up.
class RoyalPackage {
  RoyalPackage({
    required this.id,
    required this.name,
    required this.speed,
    required this.priceLabel,
    required this.popular,
    required this.features,
  });

  factory RoyalPackage.fromJson(Map<String, dynamic> j) => RoyalPackage(
        id: (j['id'] as num).toInt(),
        name: '${j['name'] ?? ''}',
        speed: (j['speed'] as num? ?? 0).toInt(),
        priceLabel: '${j['price_label'] ?? ''}',
        popular: j['popular'] == true,
        features: [for (final f in (j['features'] as List? ?? const [])) '$f'],
      );

  /// From the app API's package format (price as {value, label}).
  factory RoyalPackage.fromApp(Map<String, dynamic> j) => RoyalPackage(
        id: (j['id'] as num).toInt(),
        name: '${j['name'] ?? ''}',
        speed: (j['speed'] as num? ?? 0).toInt(),
        priceLabel: j['price'] is Map ? '${(j['price'] as Map)['label'] ?? ''}' : '${j['price_label'] ?? ''}',
        popular: j['popular'] == true,
        features: [for (final f in (j['features'] as List? ?? const [])) '$f'],
      );

  final int id;
  final String name;
  final int speed;
  final String priceLabel;
  final bool popular;
  final List<String> features;
}

/// Website settings the login and sign up screens need.
class RoyalSiteInfo {
  RoyalSiteInfo({
    required this.areas,
    required this.packages,
    required this.verifyEmail,
    required this.forgotUrl,
    required this.phone,
    required this.whatsapp,
  });

  factory RoyalSiteInfo.fromJson(Map<String, dynamic> j) => RoyalSiteInfo(
        areas: [for (final a in (j['areas'] as List? ?? const [])) '$a'],
        packages: [
          for (final p in (j['packages'] as List? ?? const []))
            RoyalPackage.fromJson(Map<String, dynamic>.from(p as Map)),
        ],
        verifyEmail: j['verify_email'] == true,
        forgotUrl: '${j['forgot_url'] ?? ''}',
        phone: '${j['phone'] ?? ''}',
        whatsapp: '${j['whatsapp'] ?? ''}',
      );

  final List<String> areas;
  final List<RoyalPackage> packages;
  final bool verifyEmail;
  final String forgotUrl;
  final String phone;
  final String whatsapp;
}

/// Answer of login, sign up and session.
class RoyalSession {
  RoyalSession({this.token, required this.openUrl, required this.name, this.status = 'ok', this.email = ''});

  /// New app token (login and sign up only).
  final String? token;

  /// One-time link that signs the web view in.
  final String openUrl;

  final String name;

  /// `ok`, or `verify` when the email must be confirmed first.
  final String status;

  /// Masked email for the "check your email" screen.
  final String email;
}

/// Talks to /wp-json/royal-net/v1/ on the website.
class RoyalApi {
  RoyalApi(this.config, {http.Client? client}) : _http = client ?? http.Client();

  final RoyalConfig config;
  final http.Client _http;

  static const _timeout = Duration(seconds: 25);

  Future<Map<String, dynamic>> _send(String path, {Map<String, dynamic>? body}) =>
      request(path, body: body, withApp: true);

  /// Calls the website API. [token] signs the request in; [query] adds URL parameters.
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    String? token,
    bool withApp = false,
  }) async {
    var uri = config.api(path);
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: {...uri.queryParameters, ...query});
    }
    final headers = <String, String>{'Accept': 'application/json'};
    if (token != null) headers['X-Royal-Token'] = token;
    http.Response res;
    try {
      if (body == null) {
        res = await _http.get(uri, headers: headers).timeout(_timeout);
      } else {
        headers['Content-Type'] = 'application/json';
        res = await _http
            .post(uri, headers: headers, body: jsonEncode(withApp ? {...body, 'app': config.appParam} : body))
            .timeout(_timeout);
      }
    } on SocketException {
      throw RoyalApiException('offline', 'No internet connection. Please check your network and try again.');
    } on TimeoutException {
      throw RoyalApiException('offline', 'The server is taking too long. Please try again.');
    } on http.ClientException {
      throw RoyalApiException('offline', 'Could not reach Royal Net. Please try again.');
    }
    return _decode(res);
  }

  /// Sends a form with one file (multipart), e.g. a payment screenshot.
  Future<Map<String, dynamic>> upload(
    String path, {
    required Map<String, String> fields,
    required String fileField,
    String? filePath,
    required String token,
  }) async {
    final req = http.MultipartRequest('POST', config.api(path))
      ..headers['Accept'] = 'application/json'
      ..headers['X-Royal-Token'] = token
      ..fields.addAll(fields);
    if (filePath != null) {
      req.files.add(await http.MultipartFile.fromPath(fileField, filePath));
    }
    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(const Duration(seconds: 90)));
    } on SocketException {
      throw RoyalApiException('offline', 'No internet connection. Please check your network and try again.');
    } on TimeoutException {
      throw RoyalApiException('offline', 'The upload is taking too long. Please try again.');
    } on http.ClientException {
      throw RoyalApiException('offline', 'Could not reach Royal Net. Please try again.');
    }
    return _decode(res);
  }

  Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic> data;
    try {
      data = Map<String, dynamic>.from(jsonDecode(utf8.decode(res.bodyBytes)) as Map);
    } catch (_) {
      throw RoyalApiException('server', 'Something went wrong on the server (${res.statusCode}). Please try again.');
    }
    if (data['ok'] == true) return data;

    final errors = <String, String>{};
    final raw = data['errors'];
    if (raw is Map) {
      raw.forEach((k, v) => errors['$k'] = '$v');
    }
    if (res.statusCode == 404 && data['code'] == 'rest_no_route') {
      throw RoyalApiException('server', 'Please update the Royal Internet Manager plugin on the website (version 1.3 or newer).');
    }
    if (res.statusCode == 401) {
      throw RoyalApiException('expired', '${data['message'] ?? 'Please log in again.'}');
    }
    throw RoyalApiException(
      '${data['code'] ?? 'error'}',
      '${data['message'] ?? 'Something went wrong. Please try again.'}',
      errors: errors,
      extra: data,
    );
  }

  RoyalSession _session(Map<String, dynamic> d) {
    final user = d['user'] is Map ? Map<String, dynamic>.from(d['user'] as Map) : const <String, dynamic>{};
    return RoyalSession(
      token: d['token'] as String?,
      openUrl: '${d['open_url'] ?? ''}',
      name: '${user['name'] ?? ''}',
      status: '${d['status'] ?? 'ok'}',
      email: '${d['email'] ?? ''}',
    );
  }

  /// Areas and packages for sign up.
  Future<RoyalSiteInfo> siteInfo() async => RoyalSiteInfo.fromJson(await _send('config'));

  /// Log in with mobile number, email or username.
  Future<RoyalSession> login(String login, String password, {String device = ''}) async =>
      _session(await _send('login', body: {'login': login, 'password': password, 'device': device}));

  /// Create a customer account and connection request.
  Future<RoyalSession> signup(Map<String, dynamic> fields, {String device = ''}) async =>
      _session(await _send('signup', body: {...fields, 'device': device}));

  /// Email the activation link again.
  Future<String> resend(String login) async =>
      '${(await _send('resend', body: {'login': login}))['message'] ?? ''}';

  /// Fresh sign-in link for a saved token.
  Future<RoyalSession> session(String token, {String to = ''}) async =>
      _session(await _send('session', body: {'token': token, 'to': to}));

  /// Forget the token on the website.
  Future<void> logout(String token) async {
    try {
      await _send('logout', body: {'token': token});
    } catch (_) {
      // Logging out on the phone still works when offline.
    }
  }
}
