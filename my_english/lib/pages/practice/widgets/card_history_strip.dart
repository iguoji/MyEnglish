// material.dart 提供 Row、圆点容器与文字等基础组件。
import 'package:flutter/material.dart';

// 引入全局设计令牌（颜色、间距、时长）。
import '../../../common/theme.dart';

///
/// 历史条自己的尺寸表。
///
/// 这张表被三处共用：默写卡、朗读卡，以及它们各自的「正文起始高度」算式
/// （见 DictationCardLayout / ReadingLayout）。所以圆点多大、离边多远必须
/// 只有一个来源，否则两张卡的正文会一高一低。
///
abstract final class CardHistoryStripLayout {
  ///
  /// 圆点直径。
  ///
  /// 比最小间距（8）再小一圈：它是「一颗状态点」，不是图标，五颗连排时
  /// 也不该抢走拼写文字的注意力。
  static const double dotSize = AppSpace.p2 - AppStroke.thin * 2;

  ///
  /// 两颗圆点之间的缝。
  ///
  /// 比最小间距再收一点，五颗点才挤得进卡角那一小块地方。
  static const double dotGap = AppSpace.p1 - AppStroke.thin;

  ///
  /// 历史条距离卡片左上角的留白，两种玩法的卡片都读这一档。
  static const double inset = AppSpace.p3 - AppSpace.p1;

  ///
  /// 圆点最多显示几颗；多出来的只保留最近的。
  static const int dotCount = 5;
}

///
/// 白卡左上角的历史条：最近 5 次默写对错圆点 + 上次默写时间。
///
/// 默写和朗读两种玩法共用同一个组件，卡片左上角才会长得一模一样：
/// - 默写模式在整题答完、还没点「下一题」时，把本次结果临时追加进来预览；
/// - 朗读模式只展示已经写进统计表的历史，不追加任何东西。
///
/// 生活化理解：这是每张卡片的「成绩单角标」——五颗小圆点按时间从旧到新排，
/// 绿的是答对、红的是答错、空心的是还没练到；右边那句是距上次默写过了多久。
class CardHistoryStrip extends StatelessWidget {
  ///
  /// [results] 从旧到新，null 表示这一位还没练过；[lastReviewedAt] 是毫秒时间戳。
  ///
  const CardHistoryStrip({
    required this.results,
    required this.lastReviewedAt,
    required this.tokens,
    super.key,
  });

  ///
  /// 最近几次默写结果，从旧到新；null 表示这个位置还没有记录。
  final List<bool?> results;

  ///
  /// 上次默写时间（毫秒时间戳）；从没默写过传 null。
  final int? lastReviewedAt;

  ///
  /// 当前主题颜色集合，跟随明暗模式。
  final AppTokens tokens;

  ///
  /// 圆点直径。
  static const double _dotSize = CardHistoryStripLayout.dotSize;

  ///
  /// 两颗圆点之间的缝。
  static const double _dotGap = CardHistoryStripLayout.dotGap;

  ///
  /// 历史条距离卡片左上角的留白，两种玩法的卡片都读这一档。
  static const double inset = CardHistoryStripLayout.inset;

  ///
  /// 圆点最多显示几颗；多出来的只保留最近的。
  static const int _dotCount = CardHistoryStripLayout.dotCount;

  ///
  /// 把毫秒时间戳说成聊天软件那种相对时间，扫一眼就知道隔了多久。
  ///
  String _relativeTime() {
    final ts = lastReviewedAt;
    if (ts == null) return '还没默写过';
    final now = DateTime.now();
    final diff = now.millisecondsSinceEpoch - ts;
    if (diff < 60 * 1000) return '刚刚';
    if (diff < 60 * 60 * 1000) return '${diff ~/ (60 * 1000)}分钟前';
    final date = DateTime.fromMillisecondsSinceEpoch(ts);
    final today = DateTime(now.year, now.month, now.day);
    final dayDiff = today
        .difference(DateTime(date.year, date.month, date.day))
        .inDays;
    if (dayDiff <= 0) return '${diff ~/ (60 * 60 * 1000)}小时前';
    if (dayDiff == 1) return '昨天';
    if (dayDiff == 2) return '前天';
    if (dayDiff < 7) return '星期${'日一二三四五六'[date.weekday % 7]}';
    final md = '${date.month}月${date.day}日';
    return date.year == now.year ? md : '${date.year}年$md';
  }

  ///
  /// Flutter 每次重建卡片时调用 build。
  @override
  Widget build(BuildContext context) {
    // 只留最近 5 条，不足的补空心位，圆点数量永远是 5 颗，卡片宽度不跳动。
    final states = <bool?>[...results];
    while (states.length < _dotCount) {
      states.add(null);
    }
    if (states.length > _dotCount) {
      states.removeRange(0, states.length - _dotCount);
    }
    // 圆点逐颗生成，中间用固定小缝隔开。
    final dots = <Widget>[];
    for (var i = 0; i < states.length; i += 1) {
      if (i > 0) dots.add(const SizedBox(width: _dotGap));
      dots.add(
        // AnimatedContainer 让圆点从空心变绿变红时有个短过渡，不会突兀跳色。
        AnimatedContainer(
          duration: const Duration(milliseconds: AppDuration.ms160),
          width: _dotSize,
          height: _dotSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: states[i] == null
                ? null
                : (states[i]! ? AppTokens.success : AppTokens.danger),
            border: states[i] == null ? Border.all(color: tokens.border) : null,
          ),
        ),
      );
    }
    // Row 本身只占内容宽度，父级用 Positioned 的左右边界把它钉在左上角。
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: dots),
        const SizedBox(width: AppSpace.p2),
        Text(
          _relativeTime(),
          style: Theme.of(context).textTheme.fs6.copyWith(color: tokens.muted),
        ),
      ],
    );
  }
}
