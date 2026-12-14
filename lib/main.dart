import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timeago/timeago.dart' as time_ago;

import 'core/theme.dart';
import 'data/core/app_database.dart';
import 'providers/app_providers.dart';
import 'ui/pages/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 图片解码缓存上调：帖子详情一屏内常有大量头像/表情/正文图，
  // 默认 1000 张 / 100MB 在长贴滚动时容易反复解码重绘。
  PaintingBinding.instance.imageCache.maximumSize = 500;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 150 << 20; // 150 MB
  time_ago.setLocaleMessages('zh', time_ago.ZhCnMessages());
  time_ago.setLocaleMessages('zh_cn', time_ago.ZhCnMessages());
  final storage = await AppStorage.ensureInitialized();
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
    final settings = ref.watch(settingsProvider);
    return MaterialApp(
      title: 'NGA Material',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      theme: AppThemeBuilder.buildLight(settings.colorPreset),
      darkTheme: AppThemeBuilder.buildDark(settings.colorPreset),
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
