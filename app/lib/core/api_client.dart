import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  // In production behind Caddy, Flutter Web uses same-origin '' so /api routes directly to Node.js.
  // Override via --dart-define=API_BASE_URL=http://localhost:3000 during local development.
  String baseUrl = const String.fromEnvironment('API_BASE_URL', defaultValue: 'http://localhost:3000');
  String? _accessToken;
  String? _refreshToken;
  Map<String, dynamic>? currentUser;

  bool get isAuthenticated => _accessToken != null && _accessToken!.isNotEmpty;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString('access_token');
    _refreshToken = prefs.getString('refresh_token');
    final savedBase = prefs.getString('api_base_url');
    if (savedBase != null && savedBase.isNotEmpty) {
      baseUrl = savedBase;
    }
    final userRaw = prefs.getString('user_json');
    if (userRaw != null) {
      currentUser = jsonDecode(userRaw) as Map<String, dynamic>;
    }
  }

  Future<void> saveSession(Map<String, dynamic> data) async {
    _accessToken = data['access_token'] as String?;
    _refreshToken = data['refresh_token'] as String?;
    currentUser = data['user'] as Map<String, dynamic>?;
    final prefs = await SharedPreferences.getInstance();
    if (_accessToken != null) await prefs.setString('access_token', _accessToken!);
    if (_refreshToken != null) await prefs.setString('refresh_token', _refreshToken!);
    if (currentUser != null) await prefs.setString('user_json', jsonEncode(currentUser));
  }

  Future<void> logout() async {
    _accessToken = null;
    _refreshToken = null;
    currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access_token');
    await prefs.remove('refresh_token');
    await prefs.remove('user_json');
  }

  Map<String, String> _headers() => {
        'Content-Type': 'application/json',
        if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
      };

  Uri _uri(String path) => Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}$path');

  Future<Map<String, dynamic>> getJson(String path) async {
    final res = await http.get(_uri(path), headers: _headers());
    return _handle(res);
  }

  Future<Map<String, dynamic>> postJson(String path, [Map<String, dynamic>? body]) async {
    final res = await http.post(
      _uri(path),
      headers: _headers(),
      body: jsonEncode(body ?? {}),
    );
    return _handle(res);
  }

  Future<Map<String, dynamic>> patchJson(String path, Map<String, dynamic> body) async {
    final res = await http.patch(_uri(path), headers: _headers(), body: jsonEncode(body));
    return _handle(res);
  }

  Future<Map<String, dynamic>> putJson(String path, Map<String, dynamic> body) async {
    final res = await http.put(_uri(path), headers: _headers(), body: jsonEncode(body));
    return _handle(res);
  }

  Future<Map<String, dynamic>> deleteJson(String path) async {
    final res = await http.delete(_uri(path), headers: _headers());
    return _handle(res);
  }

  Map<String, dynamic> _handle(http.Response res) {
    final decoded = res.body.isNotEmpty ? jsonDecode(res.body) : <String, dynamic>{};
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return decoded is Map<String, dynamic> ? decoded : {'data': decoded};
    }
    final msg = decoded is Map<String, dynamic>
        ? (decoded['error']?.toString() ?? 'Request failed (${res.statusCode})')
        : 'Request failed (${res.statusCode})';
    throw Exception(msg);
  }
}
