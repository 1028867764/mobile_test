import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AuthService {
  AuthService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _tokenKey = 'access_token';
  static const _baseUrl = 'https://api.example.com';
  final FlutterSecureStorage _storage;

  Future<String?> readToken() => _storage.read(key: _tokenKey);
  Future<void> saveToken(String token) =>
      _storage.write(key: _tokenKey, value: token);
  Future<void> clearToken() => _storage.delete(key: _tokenKey);

  // 本地联调辅助：生成带动态 exp 的假 JWT，默认 30 秒后过期
  String buildMockJwt({Duration ttl = const Duration(seconds: 30)}) {
    final header = base64Url
        .encode(utf8.encode(jsonEncode({'alg': 'none'})))
        .replaceAll('=', '');
    final expSeconds = DateTime.now().add(ttl).millisecondsSinceEpoch ~/ 1000;
    final payload = base64Url
        .encode(utf8.encode(jsonEncode({'sub': '1', 'exp': expSeconds})))
        .replaceAll('=', '');
    return '$header.$payload.';
  }

  // 解析 JWT payload 中的 exp 为本地过期时间
  DateTime? getExpirationDate(String? token) {
    if (token == null || token.isEmpty) return null;
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      ) as Map<String, dynamic>;
      final exp = payload['exp'];
      if (exp is! int) return null;
      return DateTime.fromMillisecondsSinceEpoch(exp * 1000);
    } catch (_) {
      return null;
    }
  }

  bool isExpired(String? token) {
    final expDate = getExpirationDate(token);
    if (expDate == null) return true;
    return !DateTime.now().isBefore(expDate);
  }

  Dio createApiClient(Future<void> Function() onUnauthorized) {
    final dio = Dio(BaseOptions(baseUrl: _baseUrl));
    bool loggingOut = false;

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await readToken();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
        onError: (error, handler) async {
          if (error.response?.statusCode == 401 && !loggingOut) {
            loggingOut = true;
            await onUnauthorized();
            loggingOut = false;
          }
          handler.next(error);
        },
      ),
    );
    return dio;
  }
}
