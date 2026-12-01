// material.dart 提供下拉菜单、手势、容器与文字等基础组件。
import 'package:flutter/material.dart';
// foundation.dart 提供 ValueListenable：顶栏那一格时长是「可监听的值」，
// 页面每秒只更新它，不必让整页重建。
import 'package:flutter/foundation.dart';

// 引入全局设计令牌与应用名（单一数据源来自 pubspec.yaml）。
import '../../../common/app_info.dart';
import '../../../common/theme.dart';

///
/// 练习页的两种模式。
///
/// 默写：听单词发音，用屏幕键盘把单词拼出来，再逐条选出正确释义。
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
/// 练习页顶栏自己的尺寸表。
///
/// 顶栏是「两行文字 + 左右各一颗按钮」的固定高度结构，里面的每个高度都参与
/// 同一个减法：总高减去两行文字与它们之间的缝，剩下的才是可用的余量。
/// 所以这些数值必须放在一处、一起看，不能散在 build 里各写一遍。
///
abstract final class PracticeHeaderLayout {
  ///
  /// 顶栏总高：上行 20 + 缝隙 4 + 下行 16 = 40。
  ///
  /// 比标准行高（34）高出 6 像素。顶栏是门面，值得多占这一档；
  /// 而它下面紧接着就是难度条，40 仍然不显臃肿。
  static const double height = 40;

  ///
  /// 上行「应用名」那一行实际占掉的高度。
  ///
  /// 字号 16 乘紧凑行距 1.25 得 20，正好是整数，不需要再向上取整。
  /// 顶栏总高也跟着从 38 提到 40，两行文字与中间那档缝才放得下。
  static const double upperLineHeight = 20;

  ///
  /// 下行（模式 · 时长 · 对错）那一行的高度。
  ///
  /// 由总高减去上行占位与两行之间的缝得来：38 − 18 − 4 = 16。
  /// 这一行里最高的是 12 号字（按 1.25 行距占 15），16 刚好放得下。
  static const double modeLineHeight =
      height - upperLineHeight - AppSpace.p1;

  ///
  /// 上下两行文字的行距。
  ///
  /// 用紧凑那一档：这一行是写死高度的单行文字，用正文行距会撑破顶栏。
  static const double lineHeight = AppLine.lhSm;

  ///
  /// 左右两颗按钮的点击方块边长。
  static const double actionButtonSize = AppSize.headerRow;

  ///
  /// 模式与时长之间那颗分隔小圆点的直径。
  ///
  /// 它比最小图标还小一档，是「一个点」而不是「一个图标」，所以不进图标表。
  static const double separatorDotSize = 5;

  ///
  /// 模式下拉菜单锚点向左右各扩出去的宽度。
  static const double menuAnchorHalfWidth = AppSpace.p6;

  ///
  /// 模式下拉菜单相对锚点向下偏移的距离。
  static const double menuAnchorOffsetY = AppSpace.p3;

  ///
  /// 模式下拉菜单可用的垂直空间。
  static const double menuAnchorHeight = AppSpace.p6 * 5;
}

///
/// 练习页顶栏：中间两行（应用名 + 模式 · 进度⌄），左侧词库按钮，右侧设置按钮。
///
/// 无返回键——练习页就是首页，没有「上一页」可回。
/// 点中间那块弹出「默写 / 朗读」下拉；这是两种玩法的唯一切换入口。
///
class PracticeHeader extends StatelessWidget {
  ///
  /// [mode] 当前模式；[elapsedSeconds] 是今日在该模式累计停留的秒数；
  /// 两个回调分别打开词库与设置。
  const PracticeHeader({
    required this.mode,
    required this.elapsedSeconds,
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

  /// 今日在当前模式累计停留的秒数；顶栏把它格式化成 HH:MM:SS。
  ///
  /// 传的是可监听对象而不是字符串：计时器每秒都会变，若由页面 setState
  /// 传字符串下来，整页（含难度条、题卡、抽屉）都会跟着重建。
  final ValueListenable<int> elapsedSeconds;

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
        anchor.dx - PracticeHeaderLayout.menuAnchorHalfWidth,
        anchor.dy + PracticeHeaderLayout.menuAnchorOffsetY,
        anchor.dx + PracticeHeaderLayout.menuAnchorHalfWidth,
        anchor.dy + PracticeHeaderLayout.menuAnchorHeight,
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
              style: Theme.of(context).textTheme.fs5.copyWith(
                color: option == mode ? AppTokens.primary : tokens.text,
                fontWeight: option == mode
                    ? AppWeight.semibold
                    : AppWeight.normal,
              ),
            ),
          ),
      ],
    );
    if (picked != null && picked != mode) onModeChanged(picked);
  }

  ///
  /// 把秒数格式化成 HH:MM:SS。
  static String _formatElapsed(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final rest = seconds % 60;
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${rest.toString().padLeft(2, '0')}';
  }

  ///
  /// 时间右边的今日默写统计：绿勾 + 对题数，红叉 + 错题数。
  ///
  /// 图标和数字都用时间那一档字号，放在同一行里居中；朗读模式不显示
  /// 这组默写数据，避免让人以为朗读也算了对错。
  List<Widget> _todayOutcomeTokens(AppTokens tokens, TextTheme textTheme) {
    if (mode != PracticeMode.dictation) return const <Widget>[];
    final numberStyle = textTheme.fs6.copyWith(
      height: PracticeHeaderLayout.lineHeight,
      color: tokens.textSecondary,
      fontWeight: AppWeight.semibold,
    );
    return <Widget>[
      const SizedBox(width: AppSpace.p1),
      Icon(AppGlyph.correct, size: AppFont.fs6, color: AppTokens.success),
      const SizedBox(width: AppSpace.p1),
      Text(todayCorrect.toString(), style: numberStyle),
      const SizedBox(width: AppSpace.p2),
      Icon(AppGlyph.wrong, size: AppFont.fs6, color: AppTokens.danger),
      const SizedBox(width: AppSpace.p1),
      Text(todayWrong.toString(), style: numberStyle),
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
        // 左右按钮仍是同一档画布，在 Stack 里自然垂直居中。
        height: PracticeHeaderLayout.height,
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
                    // 行高收紧到紧凑那一档：两行文字加一档缝隙正好落在加高后的
                    // 顶栏里，不会撑出 Flutter 的红色溢出提示。
                    SizedBox(
                      height: PracticeHeaderLayout.upperLineHeight,
                      child: Align(
                        alignment: Alignment.center,
                        child: Text(
                          AppInfo.displayName,
                          // 应用名是这一屏的门面，提到 16：原来和菜单项一样是
                          // 14，压不住下面那行 12 的小字，整条顶栏显得轻飘。
                          style: textTheme.fs4Bold.copyWith(
                            height: PracticeHeaderLayout.lineHeight,
                          ),
                          maxLines: 1,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpace.p1),
                    // 下行：模式名 · 今日停留时长 + 下拉箭头。
                    // 统一给这一行固定高度并让每项居中，避免文字、小圆点和图标
                    // 因为各自基线不同而看起来上下错位。
                    SizedBox(
                      height: PracticeHeaderLayout.modeLineHeight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            mode.label,
                            style: textTheme.fs6.copyWith(
                              height: PracticeHeaderLayout.lineHeight,
                              color: AppTokens.primary,
                              fontWeight: AppWeight.semibold,
                            ),
                          ),
                          const SizedBox(width: AppSpace.p1),
                          // 小圆点是 Tabler 图标，不是文字里的「·」。
                          Icon(
                            AppGlyph.dotSeparator,
                            size: PracticeHeaderLayout.separatorDotSize,
                            color: tokens.textSecondary,
                          ),
                          const SizedBox(width: AppSpace.p1),
                          // 只有这一格数字监听计时器，整页不跟着重建。
                          ValueListenableBuilder<int>(
                            valueListenable: elapsedSeconds,
                            builder: (context, seconds, _) => Text(
                              _formatElapsed(seconds),
                              style: textTheme.fs6.copyWith(
                                height: PracticeHeaderLayout.lineHeight,
                                color: tokens.textSecondary,
                                fontWeight: AppWeight.semibold,
                              ),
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
                width: PracticeHeaderLayout.actionButtonSize,
                height: PracticeHeaderLayout.actionButtonSize,
                child: InkWell(
                  key: const Key('practice-library-button'),
                  onTap: onLibraryTap,
                  onLongPress: onLibraryLongPress,
                  borderRadius: BorderRadius.circular(
                    PracticeHeaderLayout.actionButtonSize / 2,
                  ),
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
                width: PracticeHeaderLayout.actionButtonSize,
                height: PracticeHeaderLayout.actionButtonSize,
                child: InkWell(
                  key: const Key('practice-settings-button'),
                  onTap: onSettingsTap,
                  borderRadius: BorderRadius.circular(
                    PracticeHeaderLayout.actionButtonSize / 2,
                  ),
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
