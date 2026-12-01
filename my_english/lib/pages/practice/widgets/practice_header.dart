// material.dart 提供下拉菜单、手势、容器与文字等基础组件。
import 'package:flutter/material.dart';

// 引入全局设计令牌与应用名（单一数据源来自 pubspec.yaml）。
import '../../../common/app_info.dart';
import '../../../common/theme.dart';
import '../../../common/design/glyphs.dart';

///
/// 练习页的两种模式。
///
/// 默写：看/听单词，把英文拼出来，点「下一个」才结算对错。
/// 朗读：按列表顺序自动播放，每个词读 3 遍、间隔 2 秒，并读若干中文释义。
enum PracticeMode {
  /// 默写模式（默认）。
  dictation('默写'),

  /// 朗读模式。
  reading('朗读');

  const PracticeMode(this.label);

  /// 顶栏下拉里显示的中文名。
  final String label;
}

///
/// 练习页顶栏：中间两行（应用名 + 模式 · 进度⌄），左侧词库按钮，右侧设置按钮。
///
/// 无返回键——练习页就是首页，没有「上一页」可回。
/// 点中间那块弹出「默写 / 朗读」下拉；这是两种玩法的唯一切换入口。
///
class PracticeHeader extends StatelessWidget {
  ///
  /// [mode] 当前模式；[elapsedText] 是今日在该模式累计停留的时长；
  /// 两个回调分别打开词库与设置。
  const PracticeHeader({
    required this.mode,
    required this.elapsedText,
    this.todayCorrect = 0,
    this.todayWrong = 0,
    required this.onModeChanged,
    required this.onLibraryTap,
    required this.onLibraryLongPress,
    required this.onSettingsTap,
    super.key,
  });

  /// 当前练习模式。
  final PracticeMode mode;

  /// 今日在当前模式累计停留的时长，已格式化成 HH:MM:SS。
  final String elapsedText;

  /// 今日默写答对、答错的题数；只在默写模式的时间右边显示。
  final int todayCorrect;
  final int todayWrong;

  /// 切换模式的回调。
  final ValueChanged<PracticeMode> onModeChanged;

  /// 点左侧词库按钮（进词库管理）。
  final VoidCallback onLibraryTap;

  /// 长按左侧词库按钮（弹出选词框，指定本次默写的临时单词）。
  final VoidCallback onLibraryLongPress;

  /// 点右侧设置按钮。
  final VoidCallback onSettingsTap;

  ///
  /// 弹出「默写 / 朗读」下拉菜单。
  ///
  /// 用 showMenu 而不是自绘浮层：它自带点击外部收起、位置计算与遮挡处理，
  /// 省掉一整套「点外面关掉」的边界情况。
  Future<void> _showModeMenu(BuildContext context, Offset anchor) async {
    final tokens = AppTokens.of(context);
    final picked = await showMenu<PracticeMode>(
      context: context,
      // 以点击位置为锚点，菜单落在它下方。
      // left/right 夹出菜单的水平位置（居中对齐标题），top 紧贴标题下方，
      // bottom 给足空间让菜单按自身高度展开，不能和 top 相等否则高度为 0。
      position: RelativeRect.fromLTRB(
        anchor.dx - 48,
        anchor.dy + 12,
        anchor.dx + 48,
        anchor.dy + 220,
      ),
      color: tokens.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.rounded),
      ),
      items: [
        for (final option in PracticeMode.values)
          PopupMenuItem<PracticeMode>(
            value: option,
            child: Text(
              option.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: option == mode ? AppTokens.primary : tokens.text,
                fontWeight: option == mode
                    ? FontWeight.w600
                    : FontWeight.normal,
              ),
            ),
          ),
      ],
    );
    if (picked != null && picked != mode) onModeChanged(picked);
  }

  ///
  /// 时间右边的今日默写统计：绿勾 + 对题数，红叉 + 错题数。
  ///
  /// 图标和数字都用时间那一档字号，放在同一行里居中；朗读模式不显示
  /// 这组默写数据，避免让人以为朗读也算了对错。
  List<Widget> _todayOutcomeTokens(AppTokens tokens, TextTheme textTheme) {
    if (mode != PracticeMode.dictation) return const <Widget>[];
    final numberStyle = textTheme.fs6.copyWith(
      height: 1.2,
      color: tokens.textSecondary,
      fontWeight: FontWeight.w600,
    );
    return <Widget>[
      const SizedBox(width: AppSpace.p1),
      Icon(AppGlyph.correct, size: AppFont.fs6, color: AppTokens.success),
      const SizedBox(width: AppSpace.p1),
      Text('$todayCorrect', style: numberStyle),
      const SizedBox(width: AppSpace.p2),
      Icon(AppGlyph.wrong, size: AppFont.fs6, color: AppTokens.danger),
      const SizedBox(width: AppSpace.p1),
      Text('$todayWrong', style: numberStyle),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.pBase,
        AppSpace.p3,
        AppSpace.pBase,
        AppSpace.p0,
      ),
      child: SizedBox(
        // 两行文字之间留出呼吸感后，整行比标准顶栏略高一点；
        // 左右按钮仍是 34 的画布，在 Stack 里自然垂直居中。
        height: AppSize.headerRow + AppSpace.p1,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 只有中间这两行文字才响应点击。之前铺满整行，左右按钮之间的
            // 空白也会弹出菜单，用户会觉得「点哪里都弹」。
            Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) {
                  _showModeMenu(context, details.globalPosition);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 上行：应用名（单一数据源）。
                    // 行高收紧到 1.2：两行文字加 4px 间隙正好落在加高后的
                    // 顶栏里，不会撑出 Flutter 的红色溢出提示。
                    Text(
                      AppInfo.displayName,
                      style: textTheme.fs5Bold.copyWith(height: 1.2),
                      maxLines: 1,
                    ),
                    const SizedBox(height: AppSpace.p1),
                    // 下行：模式名 · 今日停留时长 + 下拉箭头。
                    // 统一给这一行固定高度并让每项居中，避免文字、小圆点和图标
                    // 因为各自基线不同而看起来上下错位。
                    // 高度 16：顶栏总高 38，上行文字 17 + 间距 4 + 本行 16 刚好放下；
                    // 用 18 会溢出 1 像素，顶部就冒出红色错误条纹。
                    SizedBox(
                      height: 16,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            mode.label,
                            style: textTheme.fs6.copyWith(
                              height: 1.2,
                              color: AppTokens.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: AppSpace.p1),
                          // 小圆点是 Tabler 图标，不是文字里的「·」。
                          Icon(
                            AppGlyph.dotSeparator,
                            size: 5,
                            color: tokens.textSecondary,
                          ),
                          const SizedBox(width: AppSpace.p1),
                          Text(
                            elapsedText,
                            style: textTheme.fs6.copyWith(
                              height: 1.2,
                              color: tokens.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          // 时间右边接今日对错统计，再空开一段放下拉箭头。
                          ..._todayOutcomeTokens(tokens, textTheme),
                          const SizedBox(width: AppSpace.p2),
                          Icon(
                            AppGlyph.dropdown,
                            size: AppIcon.i14,
                            color: tokens.textMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // 左上：词库列表按钮。图标贴着左边缘，和标题行的左边界对齐；
            // 用清单图标而不是汉堡菜单，因为点开的是单词列表抽屉。
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: AppSize.headerRow,
                height: AppSize.headerRow,
                child: InkWell(
                  key: const Key('practice-library-button'),
                  onTap: onLibraryTap,
                  onLongPress: onLibraryLongPress,
                  borderRadius: BorderRadius.circular(AppSize.headerRow / 2),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Icon(
                      AppGlyph.wordList,
                      size: AppIcon.i20,
                      color: tokens.textMedium,
                    ),
                  ),
                ),
              ),
            ),
            // 右上：设置按钮。图标贴着右边缘，和标题行的右边界对齐。
            Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: AppSize.headerRow,
                height: AppSize.headerRow,
                child: InkWell(
                  key: const Key('practice-settings-button'),
                  onTap: onSettingsTap,
                  borderRadius: BorderRadius.circular(AppSize.headerRow / 2),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Icon(
                      AppGlyph.settings,
                      size: AppIcon.i20,
                      color: tokens.textMedium,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
