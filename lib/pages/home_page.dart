import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  Future<void> _test(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(apiClientProvider).get('/profile');
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('请求成功')));
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) return;
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('请求失败：${e.message}')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remainingAsync = ref.watch(tokenRemainingSecondsProvider);
    final remainingText = remainingAsync.when(
      data: (seconds) => '登录倒计时：${seconds}s',
      loading: () => '登录倒计时：计算中...',
      error: (_, __) => '登录倒计时：--s',
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('首页'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(authProvider.notifier).logout(),
          ),
        ],
      ),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(remainingText, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _test(context, ref),
              child: const Text('测试请求（401 自动登出）'),
            ),
          ],
        ),
      ),
    );
  }
}
