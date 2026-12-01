// material.dart 提供 MaterialApp 和 StatelessWidget 等应用级组件。
import 'package:flutter/material.dart';

// 引入应用元信息（版本号、展示名来自 pubspec.yaml）。
import 'common/app_info.dart';
// 引入全局主题配置。
import 'common/theme.dart';
// 引入练习主页，作为应用启动后的第一个页面。
import 'pages/practice/practice_page.dart';
// 引入全局设置 Store，MaterialApp 会监听其中的主题变化。
import 'store/settings.dart';

///
/// 应用根组件；它负责全局配置，不处理首页内部业务。
///
class MainApp extends StatelessWidget {
  ///
  /// App 启动前必须传入已经读取本地数据的设置 Store。
  const MainApp({required this.settings, super.key});

  ///
  /// 口音与主题都由同一个全局 Store 管理。
  final SettingsStore settings;

  ///
  /// build 相当于输出应用最外层模板。
  @override
  Widget build(BuildContext context) {
    // ListenableBuilder 监听 settings，只有设置变化时才重建 MaterialApp。
    return ListenableBuilder(
      // SettingsStore 每次成功修改口音或主题都会发出通知。
      listenable: settings,
      // builder 根据最新主题输出应用根节点。
      builder: (context, child) {
        // MaterialApp 管理主题、页面导航和应用标题。
        return MaterialApp(
          // title 是系统任务列表等位置可能使用的应用名称，
          // 单一数据源是 pubspec.yaml 的 name 字段。
          title: AppInfo.displayName,
          // 关闭右上角 DEBUG 横幅；只影响显示，不影响调试能力。
          debugShowCheckedModeBanner: false,
          // 浅色完整使用 Material 3 配置。
          theme: AppTheme.light,
          // 深色完整使用 Material 3 配置。
          darkTheme: AppTheme.dark,
          // 从已持久化设置决定当前显示哪一种主题。
          themeMode: settings.themeMode,
          // builder 包在每一个页面的最外层，这里挂全站文字缩放。
          //
          // 字号本身不再有 App 内档位：全站文字一律跟随手机系统的
          // 「字体大小」，这里只负责把结果夹在上下限之间。
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(_textScale(context))),
            // home 已经给了 MaterialApp，child 不会为空；兜一个空盒子只为类型安全。
            child: child ?? const SizedBox.shrink(),
          ),
          // 练习主页就是首页，也是目前唯一的页面。
          home: PracticePage(settings: settings),
        );
      },
    );
  }

  ///
  /// 算出最终的文字放大倍数：直接采用系统档位，只做上下限夹取。
  ///
  /// 为什么不再乘一个「App 内档位」：3.0 之后界面只剩练习页，App 内那三档
  /// 字号设置已经取消，再留一个乘法只会让人以为还有别的地方能调字号。
  ///
  /// 为什么必须封顶：系统可以调到两倍甚至更大。顶栏、候选按钮、难度条这些
  /// 写死高度的地方经不起无限放大，超过 [AppTextScale.max] 就开始裁字。
  ///
  /// 下限取 1.0 是同样的道理：字号表里最小的一档也只有 12 像素，
  /// 再按系统设置往下缩就没法读了。
  double _textScale(BuildContext context) {
    // 系统缩放器只提供「把某个字号缩放成多少」，不直接给倍数；
    // 那就拿正文档去问一次，再除回来，得到的商就是系统当前的倍数。
    final systemFactor =
        MediaQuery.textScalerOf(context).scale(AppFont.fs5) / AppFont.fs5;
    return systemFactor.clamp(AppTextScale.min, AppTextScale.max);
  }
}
