// material.dart 提供容器、手势、动画与文字等基础绘制能力。
import 'package:flutter/material.dart';

// 引入全局设计令牌：颜色、间距、圆角、字号、字重、行距、时长都从总表取值。
import '../../../common/theme.dart';

///
/// 难度分布条自己的尺寸表。
///
/// 这张表只管「这一条彩色带」的方寸：轨道多高、每段至少多宽、里面两行字多大。
/// 数值凡是总表有台阶的一律引用台阶，相当于页面专属 CSS 继承基础 CSS。
///
/// 为什么收成一张表而不是散在 build 里：同一条轨道有「只显示数量」和
/// 「数量 + 难度名」两种高度，两个高度必须按同一套内边距算出来，否则点一下
/// 整条会跳一下。
///
abstract final class DifficultyBarLayout {
  ///
  /// 收起难度名时的轨道高度。
  static const double collapsedHeight = 18;

  ///
  /// 展开难度名时的轨道高度：多留一行小字的位置。
  static const double expandedHeight = 28;

  ///
  /// 词库为空时那条灰色空槽的高度。
  ///
  /// 比收起态再矮一档：它不是内容，只是「这里有一条带子」的占位，
  /// 太厚会显得空词库也很满。
  static const double emptyHeight = 12;

  ///
  /// 每一段至少保留的宽度：再窄数字就看不清了。
  static const double minSegmentWidth = 30;

  ///
  /// 段内文字与左右边缘之间的最小留白。
  ///
  /// 用最小档：数字靠 FittedBox 缩放来适配，留白只负责不让字贴边。
  static const double segmentInset = AppSpace.p1;

  ///
  /// 难度名的字号：比最小档再小一档。
  ///
  /// 它是段内的第二行辅助信息，只在用户主动点开时才出现，不该和数量抢眼。
  /// 取最小字号的三分之二：12 × 2/3 = 8，和原来量出来的一致。
  static const double nameFontSize = AppFont.fs6 * 2 / 3;

  ///
  /// 数量的字号：最小档再收一点。
  static const double countFontSize = AppFont.fs6 * 5 / 6;

  ///
  /// 段内两行文字的行距：行盒正好等于字号，上下不留余量。
  ///
  /// 这两行是段内唯一的文字，上下空隙由轨道高度与 FittedBox 决定；
  /// 再留行距会把两行顶出彩色底。
  static const double lineHeight = AppLine.lh1;
}

///
/// 词库难度分布条：一条轨道按各难度的单词数量切成多段。
///
/// 生活化理解：它像一条「词库体检条」——绿色是无难度的新词，越往后颜色越暖，
/// 段越宽代表这个难度的词越多。默写结算改变单词难度后，调用方会传入新统计，
/// 这里用平滑动画把段宽过渡过去，而不是突然跳一下。
///
/// 交互：默认每段只显示数量；点一下整条，露出每段的难度名，再点一下收起。
///
class DifficultyBar extends StatefulWidget {
  ///
  /// [counts] 的键是难度值（0 表示无难度），值是该难度的单词数量。
  const DifficultyBar({required this.counts, super.key});

  ///
  /// 难度 → 数量的映射；由调用方从整本词库统计好后传进来。
  final Map<int, int> counts;

  @override
  State<DifficultyBar> createState() => _DifficultyBarState();
}

///
/// 难度条自身的状态只有一个：是否显示难度名。
class _DifficultyBarState extends State<DifficultyBar> {
  ///
  /// 默认只显示数量，和 demo 的初始态一致。
  bool _showName = false;

  ///
  /// 按难度取颜色：这里只会收到 0~5，5 表示「难度5+」这一合并档。
  ///
  /// 六档色阶在 AppTokens.difficultyScale 里；越界时落到最后一档。
  Color _colorFor(int level) {
    final scale = AppTokens.difficultyScale;
    if (level >= 0 && level < scale.length) return scale[level];
    return scale.last;
  }

  ///
  /// 按数量比例把轨道宽度分给各段，并保证每段不低于
  /// [DifficultyBarLayout.minSegmentWidth]。
  ///
  /// 生活化理解：先按人头分蛋糕，谁那份太小就给他补到最低线，
  /// 补出去的蛋糕再从份量大的那几位手里按原比例匀回来。
  List<double> _segmentWidths(
    double maxWidth,
    List<MapEntry<int, int>> entries,
    int total,
  ) {
    if (maxWidth <= 0 || total <= 0 || entries.isEmpty) {
      return List<double>.filled(entries.length, 0);
    }
    // 数量是 0 的档位宽度为 0，不参与最低宽度保底；
    // 这样结算后某档从有词变成没词时，段宽能平滑收拢到 0。
    final ideal = [
      for (final entry in entries)
        entry.value <= 0 ? 0.0 : maxWidth * entry.value / total,
    ];
    final widths = <double>[...ideal];
    var deficit = 0.0;
    for (var i = 0; i < widths.length; i += 1) {
      if (widths[i] > 0 && widths[i] < DifficultyBarLayout.minSegmentWidth) {
        deficit += DifficultyBarLayout.minSegmentWidth - widths[i];
        widths[i] = DifficultyBarLayout.minSegmentWidth;
      }
    }
    if (deficit > 0) {
      var donors = 0.0;
      for (var i = 0; i < ideal.length; i += 1) {
        if (ideal[i] >= DifficultyBarLayout.minSegmentWidth) donors += ideal[i];
      }
      if (donors > 0) {
        for (var i = 0; i < widths.length; i += 1) {
          if (ideal[i] >= DifficultyBarLayout.minSegmentWidth) {
            widths[i] -= deficit * ideal[i] / donors;
          }
        }
      }
    }
    // 段数特别多、保底宽度加起来超过轨道时整体缩回，宁可个别段略窄，
    // 也不能把整条撑出屏幕。
    final sum = widths.fold<double>(0, (value, width) => value + width);
    if (sum > maxWidth) {
      return [for (final width in widths) width * maxWidth / sum];
    }
    return widths;
  }

  ///
  /// 难度显示名：0 叫「无难度」，5 及以上合并显示「难度5+」。
  String _labelFor(int level) {
    if (level <= 0) return '无难度';
    if (level >= 5) return '难度5+';
    return '难度' + level.toString();
  }

  ///
  /// 把 [widget.counts] 规整成固定的六档：0、1、2、3、4、5+。
  ///
  /// 固定档位很关键：结算前后都保留同样的六段，段宽才能用动画平滑过渡；
  /// 如果某档没有词，就保留数量 0，让它自然收拢成一条缝。
  List<MapEntry<int, int>> get _ordered {
    final buckets = List<int>.filled(6, 0);
    for (final entry in widget.counts.entries) {
      if (entry.value <= 0) continue;
      final level = entry.key < 0 ? 0 : entry.key;
      final bucket = level >= buckets.length - 1 ? buckets.length - 1 : level;
      buckets[bucket] += entry.value;
    }
    return [
      for (var level = 0; level < buckets.length; level += 1)
        MapEntry<int, int>(level, buckets[level]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final entries = _ordered;
    final total = entries.fold<int>(0, (sum, entry) => sum + entry.value);
    // 空词库时画一条灰色空槽，保证顶栏下面的位置不被抽掉。
    if (total == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.pBase,
          AppSpace.p2,
          AppSpace.pBase,
          AppSpace.p0,
        ),
        child: Container(
          height: DifficultyBarLayout.emptyHeight,
          decoration: BoxDecoration(
            color: tokens.sub,
            borderRadius: BorderRadius.circular(AppRadius.rounded),
          ),
        ),
      );
    }

    // 显示难度名时整条加高，容纳「数量 + 难度名」两行。
    final barHeight = _showName
        ? DifficultyBarLayout.expandedHeight
        : DifficultyBarLayout.collapsedHeight;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.pBase,
        AppSpace.p2,
        AppSpace.pBase,
        AppSpace.p0,
      ),
      child: GestureDetector(
        // 点整条切换难度名的显示与隐藏。
        onTap: () => setState(() => _showName = !_showName),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: AppDuration.ms160),
          height: barHeight,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: tokens.sub,
            borderRadius: BorderRadius.circular(AppRadius.rounded),
          ),
          // 按数量比例分宽度，窄段保底；宽度在布局阶段算好，
          // 才能真正保证每段都不会被挤得看不清数字。
          child: LayoutBuilder(
            builder: (context, constraints) {
              final widths = _segmentWidths(
                constraints.maxWidth,
                entries,
                total,
              );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < entries.length; i += 1)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: AppDuration.ms250),
                      curve: Curves.easeOutCubic,
                      width: widths[i],
                      child: _Segment(
                        color: _colorFor(entries[i].key),
                        label: _labelFor(entries[i].key),
                        count: entries[i].value,
                        showName: _showName,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

///
/// 难度条里的一段：彩色底 + 居中数量（可选再显示难度名）。
class _Segment extends StatelessWidget {
  const _Segment({
    required this.color,
    required this.label,
    required this.count,
    required this.showName,
  });

  final Color color;
  final String label;
  final int count;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    return Container(
      // 最低宽度由外层按轨道总宽统一分配，这里只负责画自己那一段。
      // 相邻段之间一道细白线，和 demo 一致；最后一段的线由外层裁掉。
      decoration: BoxDecoration(
        color: color,
        border: const Border(
          right: BorderSide(color: AppTokens.difficultySegmentDivider),
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: DifficultyBarLayout.segmentInset,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (showName)
                Text(
                  label,
                  maxLines: 1,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: DifficultyBarLayout.nameFontSize,
                    fontWeight: AppWeight.semibold,
                    height: DifficultyBarLayout.lineHeight,
                  ),
                ),
              Text(
                count.toString(),
                maxLines: 1,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: DifficultyBarLayout.countFontSize,
                  fontWeight: AppWeight.bold,
                  height: DifficultyBarLayout.lineHeight,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
