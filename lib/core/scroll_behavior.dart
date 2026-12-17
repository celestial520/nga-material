import 'package:material_ui/material_ui.dart';

/// 全局弹簧回弹滚动物理：带阻尼回弹且在内容不足一屏时仍可拉动回弹与下拉刷新。
const ScrollPhysics kAppBouncingScrollPhysics = BouncingScrollPhysics(
  parent: AlwaysScrollableScrollPhysics(),
);

/// 全局滚动行为：
/// 1. 统一所有可滚动组件采用 BouncingScrollPhysics 弹簧回弹风格；
/// 2. 移除 Android 默认的 StretchingOverscrollIndicator 拉伸变形效果。
class AppBouncingScrollBehavior extends MaterialScrollBehavior {
  const AppBouncingScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
