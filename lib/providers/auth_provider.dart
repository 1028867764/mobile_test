import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../pages/login_page.dart';
import '../services/auth_service.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

final authServiceProvider = Provider<AuthService>((ref) => AuthService());

final authProvider = AsyncNotifierProvider<AuthNotifier, bool>(
  AuthNotifier.new,
);

final apiClientProvider = Provider<Dio>((ref) {
  final service = ref.watch(authServiceProvider);
  return service.createApiClient(() async {
    await ref.read(authProvider.notifier).logout();
  });
});

// 派生剩余有效期秒数流：仅用于首页展示倒计时，不污染 AuthNotifier 主状态
final tokenRemainingSecondsProvider = StreamProvider<int>((ref) async* {
  final authState = ref.watch(authProvider);
  if (authState.value != true) {
    yield 0;
    return;
  }

  final service = ref.read(authServiceProvider);
  final token = await service.readToken();
  final expDate = service.getExpirationDate(token);
  if (expDate == null) {
    yield 0;
    return;
  }

  int calcRemaining() {
    final seconds = expDate.difference(DateTime.now()).inSeconds;
    return seconds > 0 ? seconds : 0;
  }

  yield calcRemaining();

  await for (final _ in Stream.periodic(const Duration(seconds: 1))) {
    final remaining = calcRemaining();
    yield remaining;
    if (remaining <= 0) break;
  }
});

class AuthNotifier extends AsyncNotifier<bool> {
  AuthService get _service => ref.read(authServiceProvider);
  Timer? _logoutTimer;
  bool _isLoggingOut = false;

  @override
  Future<bool> build() async {
    ref.onDispose(_cancelTimer);

    final token = await _service.readToken();
    if (_service.isExpired(token)) {
      await _service.clearToken();
      return false;
    }
    // 启动校验通过后，按剩余有效期调度自动登出倒计时
    _scheduleLogout(token);
    return true;
  }

  void _cancelTimer() {
    _logoutTimer?.cancel();
    _logoutTimer = null;
  }

  void _scheduleLogout(String? token) {
    _cancelTimer();
    final expDate = _service.getExpirationDate(token);
    if (expDate == null) return;

    final remaining = expDate.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      unawaited(logout());
      return;
    }

    _logoutTimer = Timer(remaining, () {
      unawaited(logout());
    });
  }

  /// App 回到前台时调用，防止后台挂起导致倒计时漂移
  Future<void> syncExpirationOnResume() async {
    if (state.value != true) return;
    final token = await _service.readToken();
    if (_service.isExpired(token)) {
      await logout();
    } else {
      _scheduleLogout(token);
    }
  }

  Future<void> login({
    required String account,
    required String password,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (account.trim().isEmpty || password.isEmpty) {
        throw Exception('账号或密码不能为空');
      }
      // 替换为真实登录接口返回的 JWT access_token
      // 接入后端时，直接复用 apiClientProvider 发登录请求，并通过 extra 跳过 401 自动登出：
      // final dio = ref.read(apiClientProvider);
      // final res = await dio.post(
      //   '/auth/login',
      //   data: {'account': account.trim(), 'password': password},
      //   options: Options(extra: {'skipAuthLogout': true}), // 账号密码错误返回 401 时不触发跳登录页
      // );
      // final token = res.data['access_token'] as String; // 按后端实际字段调整，如 res.data['data']['token']
      // await _service.saveToken(token);
      // _scheduleLogout(token);

      // 下面两行是本地联调用的 30 秒过期假 JWT，方便直接测倒计时自动登出；接好真实接口后删掉它们
      final mockJwt = _service.buildMockJwt(ttl: const Duration(seconds: 30));
      await _service.saveToken(mockJwt);
      _scheduleLogout(mockJwt);
      return true;
    });
  }

  Future<void> logout() async {
    // 防止倒计时到期与拦截器 401 同时触发时重复登出/重复跳转
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    _cancelTimer();
    try {
      await _service.clearToken();
      state = const AsyncData(false);
      rootNavigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (route) => false,
      );
    } finally {
      _isLoggingOut = false;
    }
  }
}
