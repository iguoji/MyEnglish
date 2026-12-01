// material.dart 提供抽屉、搜索框、列表与手势反馈等基础组件。
import 'package:flutter/material.dart';

// 全局设计令牌：颜色、间距、圆角、字号与图标语义。
import '../../../common/theme.dart';
// 单词模型与默写统计：列表要显示拼写、难度和复习日期。
import '../../../models/word.dart';
import '../services/practice_stats.dart';

///
/// 词库抽屉自己的尺寸表。
///
/// 抽屉里只有三种行：搜索框、难度分组头、单词行。三者高度必须能相加，
/// 因为「打开抽屉时把当前词滚到正中间」是靠固定行高直接算偏移做出来的
/// （逐行测量正是旧版打开卡一两秒的原因）。所以这些数值必须收在一处。
///
abstract final class PracticeLibraryLayout {
  ///
  /// 抽屉展开后的宽度。
  static const double drawerWidth = 300;

  ///
  /// 顶部搜索框的高度。
  static const double searchFieldHeight = AppSize.headerRow + AppRadius.rounded;

  ///
  /// 为对齐设置抽屉而均摊到上下两侧的半格补偿。
  ///
  /// 设置抽屉顶部那一块（logo 与「应用名 + 版本号」两行并排）比一个 40 高的
  /// 搜索框要高，所以它下面那条分割线比词库抽屉的滚动区上边框低了一截。
  /// 要让两条线齐平，就得把这段差值补回去；补在一侧会让搜索框明显偏下或
  /// 偏上，所以上下各分一半。
  ///
  /// 这个值不是拍脑袋定的：它等于「设置抽屉分割线位置」减「搜索框那一块的
  /// 高度」再除以二。字号体系调整后应用名从 14 提到 16，设置抽屉那一块高了
  /// 一行，差值从 10 变成 18，补偿也就从 5 变成 9。
  /// library_drawer_layout_test.dart 会实测两者是否齐平，改动字号后跑一次
  /// 就知道要不要跟着调。
  static const double alignNudge = 9;

  ///
  /// 搜索框上方的留白。
  ///
  /// 基准留白（18）再加半格补偿（5），合计 23。这样「搜索框上边框」与
  /// 设置抽屉里 logo 的上边框几乎在同一条线上，肉眼看去两个抽屉的起始
  /// 节奏一致。
  static const double searchFieldTopGap = AppSpace.pBase + alignNudge;

  ///
  /// 搜索框下方到滚动区上边框的留白。
  ///
  /// 原来这一档是 16（等于设置抽屉里「版本号底部到分割线」的距离），
  /// 加上半格补偿后变成 21。补偿加进来之后，这两段距离就不再相等了——
  /// 但换来的是「滚动区上边框」与「设置抽屉分割线」严格齐平，
  /// 而后者才是用户左右滑开时真正会去比的那条线。
  static const double searchFieldBottomGap = AppSpace.p3 + alignNudge;

  ///
  /// 搜索图标左右两侧的留白，两侧必须完全相等。
  ///
  /// 这个值同时决定三件事：图标到左边框的距离、图标到光标的距离、
  /// 以及光标之后文字与右边框之间的呼吸。原先用 TextField 自带的
  /// prefixIcon，它默认把图标塞进一个 48 宽的盒子里居中，再叠加
  /// contentPadding，结果左边 20、右边 30，看着就是「图标偏左」。
  /// 现在改成显式的行布局，两侧留白由同一个常量给出，不会再错位。
  static const double searchIconGap = AppSpace.p3;

  ///
  /// 搜索框这一整块的高度：上留白 + 输入框 + 下留白。
  ///
  /// 它就是滚动区上边框距离抽屉顶部的距离，也是「对齐设置抽屉分割线」
  /// 这个要求的具体算式：18 + 40 + 16 = 74。
  static const double searchBlockHeight =
      searchFieldTopGap + searchFieldHeight + searchFieldBottomGap;

  ///
  /// 难度分组头的高度。
  static const double sectionHeight = AppSize.headerRow;

  ///
  /// 单词行的高度。
  ///
  /// 比分组头高 2 像素：分组头是「一段的标签」，单词行是「一条内容」，
  /// 内容行略微高一点更好点；但不能高太多——早先取 40 时，单词行明显
  /// 比分组头厚一圈，看上去像两种不同规格的列表。
  static const double wordRowHeight = 36;

  ///
  /// 左滑露出的操作区里，单块色块的宽度（「修改」「删除」各一块）。
  static const double actionButtonWidth = AppSpace.p5 * 2;

  ///
  /// 左滑后整行往左移的距离：正好等于两块色块的总宽，操作区才会刚好露完。
  static const double actionRevealOffset = actionButtonWidth * 2;

  ///
  /// 当前正在练的那个词左侧的绿色圆点直径。
  ///
  /// 它是一颗「状态点」而不是图标，所以不进图标表；取最小间距的一倍，
  /// 和旁边的文字对齐时不显突兀。
  static const double currentWordDotSize = AppSpace.p2;

  ///
  /// 难度徽标的最小边长。
  ///
  /// 用最小宽度而不是写死宽度：难度从一位数变成两位数时徽标能自己变宽。
  static const double levelBadgeSize = AppSpace.p4 - AppRadius.roundedSm;

  ///
  /// 右侧复习日期列的固定宽度。
  ///
  /// 写死宽度让所有行的日期右边缘对齐成一条线；没练过时显示占位符，
  /// 占位与真实日期一样宽，列宽不会跳。
  static const double dateColumnWidth = AppSpace.p5 + AppSpace.p2;

  ///
  /// 左滑多远才算「划开」：小于这个距离当作误触，保持原样。
  static const double swipeThreshold = AppSpace.p5;

  ///
  /// 右侧自绘滚动条的命中带宽度。
  ///
  /// 整条窄带都能按下跳转：内置 Scrollbar 只认精确落在滑块上的手势，
  /// 词库上千词时滑块很短，手指一按就落到列表上变成普通滚动。
  static const double scrollHitWidth = AppSpace.p3 + AppStroke.ring;

  ///
  /// 滚动条滑块的可视宽度，比命中带窄，居中显示。
  static const double scrollBarWidth = AppSpace.p1 + AppStroke.thin;

  ///
  /// 滑块的最小高度。
  ///
  /// 取手指可点的下限：内容再多，滑块也不能细到按不住。
  static const double scrollMinThumb = AppSize.touchTarget;

  ///
  /// 算出「把第 [indexInGroups] 个分组里的第 [indexInGroup] 行滚到视口正中」
  /// 需要的滚动偏移。
  ///
  /// 这是一个**不依赖渲染**的纯计算：只用到固定行高与分组结构，
  /// 所以可以在抽屉还没打开、列表还没构建的时候就先算好。
  /// 这正是「提前定位」的关键——把「算」和「画」拆开，
  /// 算的部分放到后台，画的时候直接用结果。
  ///
  /// [viewportHeight] 是列表可视区的高度。它取决于屏幕尺寸与抽屉内部
  /// 布局，外层可以在布局完成后用 [PracticeLibraryLayout.viewportHeightOf]
  /// 估算，也可以用一次实际测量值缓存起来。
  ///
  /// 返回 null 表示这个词不在列表里（被搜索过滤掉或所在分组被折叠），
  /// 或者列表压根不需要滚动。
  static double? wordOffsetOf({
    required List<MapEntry<int, List<Word>>> groups,
    required int wordId,
    required Set<int> collapsedLevels,
    required double viewportHeight,
  }) {
    // 逐组累加，找到目标词所在的组与行号。
    var before = 0.0;
    double? center;
    for (final entry in groups) {
      final collapsed = collapsedLevels.contains(entry.key);
      if (!collapsed) {
        final index = entry.value.indexWhere((word) => word.id == wordId);
        if (index >= 0) {
          // 组头 + 组内前面若干行 + 半行，就是这一行的中线。
          center =
              before + sectionHeight + index * wordRowHeight + wordRowHeight / 2;
          break;
        }
      }
      before +=
          sectionHeight + (collapsed ? 0 : entry.value.length * wordRowHeight);
    }
    if (center == null) return null;
    // 让这一行的中线对准视口中线；两端会被夹到合法范围（由调用方做）。
    return center - viewportHeight / 2;
  }

  ///
  /// 估算列表可视区的高度。
  ///
  /// 抽屉总高减去搜索框那一整块，就是列表能占的高度。
  /// 抽屉高度等于屏幕高度减去上下安全区，这里只做保守估算：
  /// 多估一点只会让目标行略微偏上，比少估导致滚不到目标要好。
  ///
  static double viewportHeightOf(double screenHeight) =>
      screenHeight - searchBlockHeight;
}

///
/// 练习页左侧词库抽屉。
///
/// 内容与 outputs/听音辨义.html 的词库抽屉保持一致：
/// 上方是搜索框，下方是可滚动列表，按难度降序分组，组头可折叠；
/// 每一行显示拼写、难度徽章（难度 0 不显示）和复习日期。
///
/// 与 demo 不同的只有一处：点单词行会立刻把它设为临时单词并切换当前题，
/// 这正是练习页需要的入口行为。
class PracticeLibraryDrawer extends StatefulWidget {
  const PracticeLibraryDrawer({
    required this.words,
    required this.stats,
    required this.onPick,
    required this.onEdit,
    required this.onDelete,
    this.currentWordId,
    this.initialScrollOffset,
    super.key,
  });

  /// 整本词库。
  final List<Word> words;

  /// 默写统计，用来显示每个词最近一次练习日期。
  final PracticeStats stats;

  /// 当前正在默写或朗读的词编号。
  ///
  /// 打开抽屉时列表会瞬时定位到这个词并让它居中；抽屉已经打开、
  /// 朗读又自动换词时才可见地滚过去。该词左侧还会多一个绿色小圆点。
  final int? currentWordId;

  ///
  /// 打开抽屉前就预先算好的滚动偏移。
  ///
  /// 为什么需要它：抽屉关闭时 Flutter 根本不会构建里面的列表（实测
  /// 找不到任何节点），所以「等抽屉打开再定位」必然发生在滑入动画期间，
  /// 用户会看到内容先停在第 0 行、随后突然跳到中间。
  ///
  /// 改成：当前词一确定，外层就用 [PracticeLibraryLayout.wordOffsetOf]
  /// 在后台把「这个词应该滚到哪」算好，通过本参数传进来。抽屉第一次
  /// 构建时直接给滚动控制器一个初始偏移，首帧就已经在正确位置，
  /// 滑入过程中不会有任何跳动。
  ///
  /// 为 null 表示外层没算（例如搜索词变化导致列表内容不同），
  /// 此时退回「打开后再定位」的老路径。
  final double? initialScrollOffset;

  /// 点某一行：外层保存临时单词并切换当前题。
  final ValueChanged<Word> onPick;

  /// 滑开后点「修改」：沿用首页的表单和保存流程，界面留在抽屉。
  final ValueChanged<Word> onEdit;

  /// 滑开后点「删除」：外层弹二次确认，确认后才真正删除。
  final ValueChanged<Word> onDelete;

  @override
  State<PracticeLibraryDrawer> createState() => _PracticeLibraryDrawerState();
}

class _PracticeLibraryDrawerState extends State<PracticeLibraryDrawer> {
  /// 搜索框控制器；抽屉关闭时由 dispose 统一释放。
  final TextEditingController _controller = TextEditingController();

  /// 词库列表专用的滚动控制器。
  ///
  /// Scrollbar 必须和 ListView 绑同一个控制器：如果两边都省略，
  /// 它们会各自去拿系统默认的 PrimaryScrollController，一旦页面里
  /// 还有别的滚动区域也用它，就会报「挂了多个滚动位置」并崩溃。
  ///
  /// 初始偏移由外层预先算好传进来：抽屉关闭时列表根本不会被构建，
  /// 等它打开再定位就只能在滑入动画中途跳一下。这里在创建控制器时
  /// 就把偏移定好，抽屉第一次布局就落在正确位置。
  late final ScrollController _scrollController = ScrollController(
    initialScrollOffset: widget.initialScrollOffset ?? 0,
  );

  /// 被折叠的难度分组。空集合表示全部展开。
  final Set<int> _collapsed = <int>{};

  /// 当前搜索词，已经转成小写。
  String _query = '';

  /// 当前滑开操作区的词；同一时刻只允许一行滑开，避免界面错乱。
  Word? _swipedWord;

  /// 本次横向拖动累计位移，用来判断是否滑开操作区。
  double _rowDragDistance = 0;

  /// demo 里的抽屉宽度。
  static const double _drawerWidth = PracticeLibraryLayout.drawerWidth;

  /// 分组头与单词行的高度，算目标词偏移时按这个累加。
  /// 必须和下面 _buildSectionHeader / _buildWordRow 里的高度保持一致。
  static const double _sectionHeight = PracticeLibraryLayout.sectionHeight;
  static const double _wordHeight = PracticeLibraryLayout.wordRowHeight;

  /// 是否已经完成过首次定位。
  /// 首次用 jumpTo 瞬时到位，之后当前词变化才用 animateTo 可见滚动。
  ///
  /// 外层传了 [PracticeLibraryDrawer.initialScrollOffset] 时，首帧就已经
  /// 在正确位置，这里直接置为 true，不再安排任何补定位动作。
  late bool _didInitialJump = widget.initialScrollOffset != null;

  /// 本帧是否已经安排过首次定位，避免同一帧重复安排回调。
  bool _jumpScheduled = false;

  /// 上一次分组用的输入（词库、统计、搜索词）与它的结果。
  ///
  /// 分组要遍历整本词库再排序，词库上千词时是一次实打实的开销。
  /// 而 build 和定位两处都要读它，抽屉滑入的那几帧里会被反复调用。
  /// 这里把「输入没变就复用上次结果」记下来，避免同一份数据算好几遍。
  List<MapEntry<int, List<Word>>>? _groupCache;
  Object? _groupCacheKey;

  /// 分组结果的缓存键：任何一个输入变了都必须重算。
  Object get _groupInputKey => (
    widget.words,
    _query,
    widget.stats,
    widget.words.length,
  );

  @override
  void didUpdateWidget(covariant PracticeLibraryDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentWordId == widget.currentWordId) return;
    // 当前词变了：朗读自动换下一词会走到这里。
    // 还没做过首次定位时交给 _scheduleInitialJump 统一处理，避免打开瞬间滚一下。
    if (_didInitialJump) _scrollToCurrentWord(animated: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// 一个词是否匹配搜索词：拼写或任意一条中文释义命中即可。
  bool _matches(Word word) {
    if (_query.isEmpty) return true;
    if (word.spelling.toLowerCase().contains(_query)) return true;
    return word.allMeanings.any(
      (meaning) => meaning.definition.toLowerCase().contains(_query),
    );
  }

  ///
  /// 按难度降序分组。难度为 0 或未设置的词合并成「无难度」，
  /// 这和首页词库的分组口径一致。
  List<MapEntry<int, List<Word>>> get _groups {
    final key = _groupInputKey;
    final cached = _groupCache;
    if (cached != null && _groupCacheKey == key) return cached;
    final map = <int, List<Word>>{};
    for (final word in widget.words) {
      if (!_matches(word)) continue;
      final level = word.difficulty < 0 ? 0 : word.difficulty;
      map.putIfAbsent(level, () => <Word>[]).add(word);
    }
    final entries = map.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    _groupCache = entries;
    _groupCacheKey = key;
    return entries;
  }

  /// 安排首次定位。
  ///
  /// 为什么要等两帧：抽屉是从屏幕左侧滑出来的，第一帧时它还在屏幕外，
  /// 此时列表虽然已经布局、能算出滚动位置，但用户看到的画面里抽屉正在
  /// 移动。如果在这一帧就 jumpTo，视觉上就是「抽屉滑到一半，列表里的
  /// 内容突然跳了一下」——这正是之前不丝滑的原因。
  ///
  /// 所以改成：先等首帧布局完成（拿到可用的滚动位置），再等下一帧
  /// 让抽屉滑入动画推进到可见状态，最后一次性 jumpTo。用户看到的是
  /// 「抽屉滑出来，当前词已经在正中间」，中间没有可见的跳动。
  void _scheduleInitialJump() {
    if (_didInitialJump || _jumpScheduled || widget.currentWordId == null) {
      return;
    }
    _jumpScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        _jumpScheduled = false;
        return;
      }
      // 第一帧：列表已 attach，可以读 position 了。
      if (!_scrollController.hasClients) {
        // 还没 attach，下一帧再试（词库很大时可能要多等一两帧）。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _jumpScheduled = false;
          if (mounted) _scheduleInitialJump();
        });
        return;
      }
      // 第二帧：抽屉已经滑出一段，此时瞬时定位不会被看见。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _jumpScheduled = false;
        if (mounted) _scrollToCurrentWord(animated: false);
      });
    });
  }

  /// 把当前正在练习的词滚到列表正中间。
  ///
  /// [animated] 为 false 是打开抽屉后的首次定位，用 jumpTo 一帧到位；
  /// 为 true 是抽屉已打开、朗读自动换下一词，用 animateTo 让用户看见滚动。
  void _scrollToCurrentWord({required bool animated}) {
    final controller = _scrollController;
    // 抽屉还没布局、或词还没加载出来时没有可滚的位置，直接跳过。
    if (!controller.hasClients) return;
    final currentId = widget.currentWordId;
    if (currentId == null) return;
    // 分组结果先取一次：它在循环里会被反复读，缓存命中后是同一个对象，
    // 不会每次迭代都重新分组排序。
    final groups = _groups;
    // 每个分组 = 一个 34 高的吸顶组头 + 若干 36 高的单词行。
    // 高度固定，这里只做加法就能算出目标词中心，不必像普通列表那样
    // 从头逐行测量（那正是打开抽屉卡 1-2 秒的原因）。
    var before = 0.0;
    double? targetCenter;
    for (final entry in groups) {
      final collapsed = _collapsed.contains(entry.key);
      if (!collapsed) {
        final index = entry.value.indexWhere((word) => word.id == currentId);
        if (index >= 0) {
          targetCenter =
              before + _sectionHeight + index * _wordHeight + _wordHeight / 2;
          break;
        }
      }
      before +=
          _sectionHeight + (collapsed ? 0 : entry.value.length * _wordHeight);
    }
    // 当前词被搜索过滤掉或所在分组被折叠，列表里没有它，就不定位。
    if (targetCenter == null) return;

    final position = controller.position;
    final raw = targetCenter - position.viewportDimension / 2;
    // 开头和结尾附近的词滚不到正中，夹在范围内，免得 debug 下越界断言。
    final target = raw
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (animated) {
      controller.animateTo(
        target,
        duration: const Duration(milliseconds: AppDuration.ms250),
        curve: Curves.easeOut,
      );
    } else {
      controller.jumpTo(target);
    }
    _didInitialJump = true;
  }

  /// 复习日期按 MM.DD 显示；没练过就显示占位符。
  String _dateOf(Word word) {
    final id = word.id;
    if (id == null) return '--.--';
    final ts = widget.stats.reviewedAtOf(id);
    if (ts == null) return '--.--';
    final date = DateTime.fromMillisecondsSinceEpoch(ts);
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$month.$day';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final groups = _groups;

    // 抽屉关闭时也可能先被构建，那时列表还没布局；每帧安排一次，
    // 直到列表真正布局好并完成首次定位，打开时当前词已在正中间。
    _scheduleInitialJump();

    return Drawer(
      width: _drawerWidth,
      backgroundColor: tokens.page,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: Column(
          children: [
            // 搜索框：白底、细边、40 高，左侧是 Tabler 放大镜。
            //
            // 上下留白按「对齐设置抽屉分割线」定：上方 18、下方 16，
            // 加起来让滚动区的上边框正好落在设置抽屉那条分割线的高度上。
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.pBase,
                PracticeLibraryLayout.searchFieldTopGap,
                AppSpace.pBase,
                PracticeLibraryLayout.searchFieldBottomGap,
              ),
              child: SizedBox(
                height: PracticeLibraryLayout.searchFieldHeight,
                // 不用 TextField 的 prefixIcon：它把图标塞进固定宽度的盒子里
                // 居中，再叠加 contentPadding，左右间距就对不上了。
                // 这里改成「图标 + 输入框」并排，两侧留白由同一个常量给出。
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.card,
                    borderRadius: BorderRadius.circular(AppRadius.roundedLg),
                    border: Border.all(color: tokens.rowBorder),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: PracticeLibraryLayout.searchIconGap,
                      ),
                      const Icon(AppGlyph.search, size: AppIcon.i16),
                      const SizedBox(
                        width: PracticeLibraryLayout.searchIconGap,
                      ),
                      Expanded(
                        child: TextField(
                          key: const Key('practice-library-search'),
                          controller: _controller,
                          onChanged: (value) => setState(
                            () => _query = value.trim().toLowerCase(),
                          ),
                          // 边框由外层 DecoratedBox 负责，输入框自己不再画。
                          decoration: const InputDecoration(
                            hintText: '搜索单词',
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                          style: textTheme.fs5,
                        ),
                      ),
                      const SizedBox(
                        width: PracticeLibraryLayout.searchIconGap,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // 列表区：按难度分组显示，组头钉在滚动区顶部；无结果显示空状态。
            Expanded(
              child: groups.isEmpty
                  ? Center(
                      child: Text(
                        '未找到相关单词',
                        style: textTheme.fs5.copyWith(color: tokens.muted),
                      ),
                    )
                  : Stack(
                      children: [
                        // 滚动区顶边加一道细线：它同时充当「分割线」和
                        // 「滚动内容从这里开始」的视觉起点，与设置抽屉里
                        // 那条分割线是同一个角色、同一档颜色。
                        Container(
                          foregroundDecoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(color: tokens.border),
                            ),
                          ),
                          child: CustomScrollView(
                            key: const Key('practice-library-list'),
                            controller: _scrollController,
                            slivers: [
                              for (final entry in groups)
                                ..._buildGroupSlivers(
                                  entry.key,
                                  entry.value,
                                  textTheme,
                                  tokens,
                                ),
                            ],
                          ),
                        ),
                        // 自绘滚动条：内置 Scrollbar 只认精确落在滑块上的手势，
                        // 词库上千词时滑块很短，手指一按就落到列表上变成普通滚动。
                        // 这里把整条右侧窄带都当命中区，按住即可跳转并拖动。
                        Positioned(
                          right: 0,
                          top: 0,
                          bottom: 0,
                          child: _LibraryScrollThumb(controller: _scrollController),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  ///
  /// 一个难度分组 = 钉在顶部的组头 + 固定行高的单词列表。
  /// 用固定行高是为了让控制器跳到任意位置都不必逐行测量，
  /// 词库上千词时也不会在打开抽屉的瞬间卡住。
  List<Widget> _buildGroupSlivers(
    int level,
    List<Word> words,
    TextTheme textTheme,
    AppTokens tokens,
  ) {
    final collapsed = _collapsed.contains(level);
    return [
      SliverPersistentHeader(
        pinned: true,
        delegate: _SectionHeaderDelegate(
          extent: _sectionHeight,
          // 折叠状态或词数变化时才重建组头内容。
          rebuildTag: '$level-${words.length}-$collapsed',
          child: _buildSectionHeader(
            textTheme,
            tokens,
            level,
            words.length,
            collapsed: collapsed,
            onTap: () => setState(
              () => collapsed
                  ? _collapsed.remove(level)
                  : _collapsed.add(level),
            ),
          ),
        ),
      ),
      if (!collapsed)
        SliverFixedExtentList(
          itemExtent: _wordHeight,
          delegate: SliverChildBuilderDelegate(
            (context, index) => _buildWordRow(textTheme, tokens, words[index]),
            childCount: words.length,
          ),
        ),
    ];
  }

  /// 分组头：浅底、34 高、名称 + 数量 + 折叠箭头。
  Widget _buildSectionHeader(
    TextTheme textTheme,
    AppTokens tokens,
    int level,
    int count, {
    required bool collapsed,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: Key('practice-library-section-$level'),
      onTap: onTap,
      child: Container(
        height: _sectionHeight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.pBase),
        decoration: BoxDecoration(
          color: tokens.sub,
          border: Border(bottom: BorderSide(color: tokens.border)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                level == 0 ? '无难度' : '难度 $level',
                style: textTheme.fs6Semibold.copyWith(color: tokens.textMedium),
              ),
            ),
            Text(
              '$count 词',
              style: textTheme.fs6.copyWith(color: tokens.muted),
            ),
            const SizedBox(width: AppSpace.p2),
            AnimatedRotation(
              turns: collapsed ? 0 : 0.25,
              duration: const Duration(milliseconds: AppDuration.ms160),
              child: Icon(
                AppGlyph.expandRow,
                size: AppIcon.i14,
                color: tokens.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 单词行：36 高，拼写 + 难度徽章 + 复习日期。
  ///
  /// 横向滑动会露出右侧的「修改 / 删除」操作区，逻辑和首页词库一致；
  /// 未滑开时点整行仍是设成临时单词并立刻换题。
  Widget _buildWordRow(TextTheme textTheme, AppTokens tokens, Word word) {
    final level = word.difficulty < 0 ? 0 : word.difficulty;
    final swiped = identical(_swipedWord, word);
    final wordKey = word.id ?? word.spelling;

    return ClipRect(
      child: Stack(
        children: [
          // 底层操作区：两颗各 64 宽，跟着词条行左移露出。
          Positioned.fill(
            child: Row(
              children: [
                const Spacer(),
                SizedBox(
                  width: PracticeLibraryLayout.actionButtonWidth,
                  child: Material(
                    color: AppTokens.primary,
                    child: InkWell(
                      key: Key('practice-library-edit-$wordKey'),
                      onTap: () {
                        setState(() => _swipedWord = null);
                        widget.onEdit(word);
                      },
                      child: Center(
                        child: Text(
                          '修改',
                          style: textTheme.fs6Semibold.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: PracticeLibraryLayout.actionButtonWidth,
                  child: Material(
                    color: AppTokens.danger,
                    child: InkWell(
                      key: Key('practice-library-delete-$wordKey'),
                      onTap: () {
                        setState(() => _swipedWord = null);
                        widget.onDelete(word);
                      },
                      child: Center(
                        child: Text(
                          '删除',
                          style: textTheme.fs6Semibold.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // 上层词条：横向滑动超过阈值就切换操作区的开合。
          GestureDetector(
            onHorizontalDragStart: (_) => _rowDragDistance = 0,
            onHorizontalDragUpdate: (details) =>
                _rowDragDistance += details.delta.dx,
            onHorizontalDragEnd: (_) {
              if (_rowDragDistance.abs() < PracticeLibraryLayout.swipeThreshold) {
                return;
              }
              setState(() => _swipedWord = swiped ? null : word);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: AppDuration.ms160),
              curve: Curves.ease,
              transform: Matrix4.translationValues(
                swiped ? -PracticeLibraryLayout.actionRevealOffset : 0,
                0,
                0,
              ),
              child: InkWell(
                key: Key('practice-library-word-$wordKey'),
                onTap: () {
                  // 滑开状态下先收起操作区，不会误设为临时单词。
                  if (swiped) {
                    setState(() => _swipedWord = null);
                    return;
                  }
                  Navigator.of(context).pop();
                  widget.onPick(word);
                },
                child: Container(
                  height: _wordHeight,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.pBase,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.card,
                    border: Border(bottom: BorderSide(color: tokens.rowBorder)),
                  ),
                  child: Row(
                    children: [
                      // 当前正在默写或朗读的词：左侧一个绿色小圆点。
                      if (word.id != null && word.id == widget.currentWordId) ...<Widget>[
                        Container(
                          width: PracticeLibraryLayout.currentWordDotSize,
                          height: PracticeLibraryLayout.currentWordDotSize,
                          decoration: const BoxDecoration(
                            color: AppTokens.success,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: AppSpace.p2),
                      ],
                      Expanded(
                        child: Text(
                          word.spelling,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          // 拼写用 15：比正文（14）大半档，主次分得开；
                          // 又不像 16 那样在 36 高的行里显得顶。
                          // 日期已经降到 12，两者差 3 像素，层级仍然清楚。
                          style: textTheme.fs5Semibold.copyWith(
                            color: tokens.text,
                            fontSize: AppFont.fs5 + 1,
                          ),
                        ),
                      ),
                      if (level > 0) ...<Widget>[
                        Container(
                          constraints: const BoxConstraints(
                            minWidth: PracticeLibraryLayout.levelBadgeSize,
                            maxHeight: PracticeLibraryLayout.levelBadgeSize,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpace.p2,
                          ),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppTokens.danger.withValues(
                              alpha: AppAlpha.a14,
                            ),
                            borderRadius: BorderRadius.circular(
                              AppRadius.rounded,
                            ),
                          ),
                          child: Text(
                            '$level',
                            style: textTheme.fs6Semibold.copyWith(
                              color: AppTokens.danger,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpace.p2),
                      ],
                      SizedBox(
                        width: PracticeLibraryLayout.dateColumnWidth,
                        child: Text(
                          _dateOf(word),
                          textAlign: TextAlign.right,
                          // 日期降到 12：它是辅助信息，和拼写同档会让这一行
                          // 失去主次；降到辅助层之后，视线先落在单词上。
                          style: textTheme.fs6.copyWith(color: tokens.muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

///
/// 分组头的吸顶代理：把已经构建好的组头按固定高度钉在滚动区顶部。
/// 词库切成多个 sliver 后，普通列表的组头会跟着滚走；
/// 用 pinned 的 SliverPersistentHeader 才能让当前分组始终可见。
class _SectionHeaderDelegate extends SliverPersistentHeaderDelegate {
  _SectionHeaderDelegate({
    required this.child,
    required this.rebuildTag,
    required this.extent,
  });

  /// 已经构建好的组头内容。
  final Widget child;

  /// 折叠状态或词数变化时才重建，避免每帧重复构建。
  final String rebuildTag;

  /// 组头高度，和 _PracticeLibraryDrawerState._sectionHeight 保持一致。
  final double extent;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => child;

  @override
  bool shouldRebuild(covariant _SectionHeaderDelegate oldDelegate) =>
      rebuildTag != oldDelegate.rebuildTag;
}

///
/// 词库列表专用自绘滚动条。
///
/// 为什么不用 Flutter 自带的 Scrollbar：它只在手指精确落在滑块矩形内
/// 才接管拖动，词库上千词时滑块被压到几十像素，手指很容易落在列表上，
/// 结果变成普通滚动而不是拖滚动条。这里改成整条右侧窄带都能按下，
/// 按下位置直接换算成列表位置，拖动时持续跟随。
class _LibraryScrollThumb extends StatefulWidget {
  const _LibraryScrollThumb({required this.controller});

  /// 和列表共用的滚动控制器。
  final ScrollController controller;

  @override
  State<_LibraryScrollThumb> createState() => _LibraryScrollThumbState();
}

class _LibraryScrollThumbState extends State<_LibraryScrollThumb> {
  /// 右侧命中带宽度：手指落在这一整条里都能按下。
  static const double _hitWidth = PracticeLibraryLayout.scrollHitWidth;

  /// 可视滑块宽度，比命中带窄，居中显示。
  static const double _barWidth = PracticeLibraryLayout.scrollBarWidth;

  /// 滑块最小高度：内容再多也保证有一截够粗、按得住。
  static const double _minThumbHeight = PracticeLibraryLayout.scrollMinThumb;

  /// 按下点相对滑块顶部的偏移，避免拖动时滑块跳一下。
  double _grabOffsetWithinThumb = 0;

  /// 是否正在拖动；拖动时把滑块画粗一点作为反馈。
  bool _dragging = false;

  /// 滚动时刷新滑块位置。
  void _onScroll() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
    // 抽屉刚创建时列表还没 attach，position 不存在；等这一帧布局完成，
    // 滚动位置有了再重建一次，滑块才会画出来。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  ///
  /// 把窄带内的纵坐标换算成列表滚动位置。
  ///
  /// 滑块能移动的行程 = 总高度 - 滑块高度；按下的位置扣掉「抓在滑块里的偏移」
  /// 后除以行程得到比例，再乘可滚动的最大距离。
  void _jumpFromLocalY(
    double localY,
    double trackHeight,
    double thumbHeight,
    double maxScroll,
  ) {
    final travel = trackHeight - thumbHeight;
    if (travel <= 0) return;
    final ratio = ((localY - _grabOffsetWithinThumb) / travel).clamp(0.0, 1.0);
    widget.controller.jumpTo(ratio * maxScroll);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    // 抽屉刚构建、列表还没挂上滚动位置时没有 position 可读，先让出空间，
    // 等列表布局完成后 addListener 的回调会触发重建。
    if (!widget.controller.hasClients) return const SizedBox(width: _hitWidth);
    // hasClients 只保证「挂了至少一个位置」，但这个位置可能还没有完成
    // 第一次布局。此时读 maxScrollExtent 会拿到 null，而它的类型是非空的
    // double，于是直接抛「Null check operator used on a null value」。
    // 抽屉刚滑出的那一两帧正好是这种状态，所以这里必须再确认一次。
    if (!widget.controller.position.hasContentDimensions) {
      return const SizedBox(width: _hitWidth);
    }
    final position = widget.controller.position;
    // 内容比一屏还短时没有可滚动距离，不画滑块。
    final maxScroll = position.maxScrollExtent;
    if (maxScroll <= 0) return const SizedBox(width: _hitWidth);

    return LayoutBuilder(
      builder: (context, constraints) {
        final trackHeight = constraints.maxHeight;
        // 滑块高度按可视区占总内容的比例算，再保底 44。
        final contentExtent = maxScroll + position.viewportDimension;
        final thumbHeight = (position.viewportDimension / contentExtent * trackHeight)
            .clamp(_minThumbHeight, trackHeight)
            .toDouble();
        final travel = trackHeight - thumbHeight;
        // 当前滚动位置换算成滑块顶部在窄带里的纵坐标。
        final thumbTop = travel <= 0
            ? 0.0
            : (widget.controller.offset / maxScroll * travel)
                .clamp(0.0, travel)
                .toDouble();

        return SizedBox(
          width: _hitWidth,
          child: GestureDetector(
            // opaque 让整条窄带都吃手势，不把事件漏给下面的列表。
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (details) {
              final localY = details.localPosition.dy;
              // 若落在滑块上，保留抓取点相对滑块顶部的偏移；落在滑块外则从顶部抓。
              _grabOffsetWithinThumb = localY >= thumbTop &&
                      localY <= thumbTop + thumbHeight
                  ? localY - thumbTop
                  : thumbHeight / 2;
              setState(() => _dragging = true);
              _jumpFromLocalY(localY, trackHeight, thumbHeight, maxScroll);
            },
            onVerticalDragUpdate: (details) => _jumpFromLocalY(
              details.localPosition.dy,
              trackHeight,
              thumbHeight,
              maxScroll,
            ),
            onVerticalDragEnd: (_) => setState(() => _dragging = false),
            onVerticalDragCancel: () => setState(() => _dragging = false),
            child: Stack(
              children: [
                // 可视滑块：居中、圆角、半透明，拖动时加深加宽。
                Positioned(
                  left: (_hitWidth - (_dragging ? _barWidth + 2 : _barWidth)) / 2,
                  top: thumbTop,
                  width: _dragging ? _barWidth + 2 : _barWidth,
                  height: thumbHeight,
                  child: Container(
                    decoration: BoxDecoration(
                      color: tokens.textMedium.withValues(
                        alpha: _dragging ? 0.75 : 0.42,
                      ),
                      borderRadius: BorderRadius.circular(_barWidth),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
