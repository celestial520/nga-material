import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timeago/timeago.dart' as time_ago;

import 'core/scroll_behavior.dart';
import 'core/theme.dart';
import 'data/core/app_database.dart';
import 'data/core/topic_parse_worker.dart';
import 'providers/app_providers.dart';
import 'ui/pages/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 高刷屏触控重采样：对齐手指采样与 120Hz 屏幕刷新节奏，减少上下滑动微抖动。
  GestureBinding.instance.resamplingEnabled = true;
  // 图片解码缓存上调：帖子详情一屏内常有大量头像/表情/正文图，
  // 默认 1000 张 / 100MB 在长贴滚动时容易反复解码重绘。
  PaintingBinding.instance.imageCache.maximumSize = 500;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 150 << 20; // 150 MB
  time_ago.setLocaleMessages('zh', time_ago.ZhCnMessages());
  time_ago.setLocaleMessages('zh_cn', time_ago.ZhCnMessages());
  final storage = await AppStorage.ensureInitialized();
  // 应用启动阶段提前预热常驻后台解析 Isolate，避免首次进帖触发冷启动抖动。
  unawaited(TopicParseWorker.instance.warmUp());
  runApp(
    ProviderScope(
      overrides: [appStorageProvider.overrideWithValue(storage)],
      child: const NgaMaterialApp(),
    ),
  );
}

class NgaMaterialApp extends ConsumerWidget {
  const NgaMaterialApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (themeMode, colorPreset) = ref.watch(
      settingsProvider.select((s) => (s.themeMode, s.colorPreset)),
    );
    return MaterialApp(
      title: 'NGA Material',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const AppBouncingScrollBehavior(),
      themeMode: themeMode,
      theme: AppThemeBuilder.buildLight(colorPreset),
      darkTheme: AppThemeBuilder.buildDark(colorPreset),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      home: const HomeShell(),
    );
  }
}
