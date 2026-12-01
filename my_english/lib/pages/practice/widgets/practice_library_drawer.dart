// material.dart 提供抽屉、搜索框、列表与手势反馈等基础组件。
import 'package:flutter/material.dart';

// 全局设计令牌：颜色、间距、圆角、字号与图标语义。
import '../../../common/theme.dart';
// 单词模型与默写统计：列表要显示拼写、难度和复习日期。
import '../../../models/word.dart';
import '../services/practice_stats.dart';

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
  final ScrollController _scrollController = ScrollController();

  /// 被折叠的难度分组。空集合表示全部展开。
  final Set<int> _collapsed = <int>{};

  /// 当前搜索词，已经转成小写。
  String _query = '';

  /// 当前滑开操作区的词；同一时刻只允许一行滑开，避免界面错乱。
  Word? _swipedWord;

  /// 本次横向拖动累计位移，用来判断是否滑开操作区。
  double _rowDragDistance = 0;

  /// demo 里的抽屉宽度。
  static const double _drawerWidth = 300;

  /// 分组头与单词行的高度，算目标词偏移时按这个累加。
  /// 必须和下面 _buildSectionHeader / _buildWordRow 里的高度保持一致。
  static const double _sectionHeight = 34;
  static const double _wordHeight = 40;

  /// 是否已经完成过首次定位。
  /// 首次用 jumpTo 瞬时到位，之后当前词变化才用 animateTo 可见滚动。
  bool _didInitialJump = false;

  /// 本帧是否已经安排过首次定位，避免同一帧重复安排回调。
  bool _jumpScheduled = false;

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
    final map = <int, List<Word>>{};
    for (final word in widget.words) {
      if (!_matches(word)) continue;
      final level = word.difficulty < 0 ? 0 : word.difficulty;
      map.putIfAbsent(level, () => <Word>[]).add(word);
    }
    final entries = map.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    return entries;
  }

  ///
  /// 把分组头和单词行摊平成一份列表数据，交给 ListView.builder 一次渲染。
  List<_LibraryRow> get _rows {
    final rows = <_LibraryRow>[];
    for (final entry in _groups) {
      rows.add(_LibraryRow.section(entry.key, entry.value.length));
      if (_collapsed.contains(entry.key)) continue;
      for (final word in entry.value) {
        rows.add(_LibraryRow.word(word));
      }
    }
    return rows;
  }

  /// 安排首次定位；列表还没布局时下一帧会再试，直到成功为止。
  void _scheduleInitialJump() {
    if (_didInitialJump || _jumpScheduled || widget.currentWordId == null) {
      return;
    }
    _jumpScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpScheduled = false;
      _scrollToCurrentWord(animated: false);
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
    final rows = _rows;
    final targetIndex = rows.indexWhere((row) => row.word?.id == currentId);
    // 当前词被搜索过滤掉或所在分组被折叠，列表里没有它，就不定位。
    if (targetIndex < 0) return;

    // 分组头 34 高、单词行 40 高，累加出目标行之前的总高度。
    var before = 0.0;
    for (var i = 0; i < targetIndex; i++) {
      before += rows[i].word == null ? _sectionHeight : _wordHeight;
    }
    final rowHeight =
        rows[targetIndex].word == null ? _sectionHeight : _wordHeight;
    final position = controller.position;
    final raw = before + rowHeight / 2 - position.viewportDimension / 2;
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
    final rows = _rows;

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
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.pBase,
                AppSpace.p2,
                AppSpace.pBase,
                AppSpace.p0,
              ),
              child: SizedBox(
                height: 40,
                child: TextField(
                  key: const Key('practice-library-search'),
                  controller: _controller,
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                  decoration: InputDecoration(
                    hintText: '搜索单词',
                    prefixIcon: const Icon(AppGlyph.search, size: AppIcon.i16),
                    filled: true,
                    fillColor: tokens.card,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.p2,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.roundedLg),
                      borderSide: BorderSide(color: tokens.rowBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.roundedLg),
                      borderSide: BorderSide(color: tokens.rowBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.roundedLg),
                      borderSide: BorderSide(color: AppTokens.primary),
                    ),
                  ),
                  style: textTheme.fs5,
                ),
              ),
            ),
            const SizedBox(height: AppSpace.p2),
            // 列表区：有结果就按分组摊平显示；没有结果给一行空状态。
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Text(
                        '未找到相关单词',
                        style: textTheme.fs5.copyWith(color: tokens.muted),
                      ),
                    )
                  : Scrollbar(
                      // 和列表共用同一个专用控制器，别再去找系统的默认控制器。
                      controller: _scrollController,
                      // 词库往往上千词，常驻一条细滚动条，方便直接拖动定位。
                      thumbVisibility: true,
                      child: ListView.builder(
                        key: const Key('practice-library-list'),
                        controller: _scrollController,
                        itemCount: rows.length,
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          final word = row.word;
                          if (word == null) {
                            return _buildSectionHeader(
                              textTheme,
                              tokens,
                              row.level!,
                              row.count,
                            );
                          }
                          return _buildWordRow(textTheme, tokens, word);
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// 分组头：浅底、34 高、名称 + 数量 + 折叠箭头。
  Widget _buildSectionHeader(
    TextTheme textTheme,
    AppTokens tokens,
    int level,
    int count,
  ) {
    final collapsed = _collapsed.contains(level);
    return InkWell(
      key: Key('practice-library-section-$level'),
      onTap: () => setState(
        () => collapsed ? _collapsed.remove(level) : _collapsed.add(level),
      ),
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

  /// 单词行：40 高，拼写 + 难度徽章 + 复习日期。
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
                  width: 64,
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
                  width: 64,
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
              if (_rowDragDistance.abs() < 30) return;
              setState(() => _swipedWord = swiped ? null : word);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: AppDuration.ms160),
              curve: Curves.ease,
              transform: Matrix4.translationValues(swiped ? -128 : 0, 0, 0),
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
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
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
                          style: textTheme.fs4Semibold.copyWith(
                            color: tokens.text,
                          ),
                        ),
                      ),
                      if (level > 0) ...<Widget>[
                        Container(
                          constraints: const BoxConstraints(
                            minWidth: 22,
                            maxHeight: 22,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpace.p2,
                          ),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppTokens.danger.withValues(alpha: 0.14),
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
                        width: 40,
                        child: Text(
                          _dateOf(word),
                          textAlign: TextAlign.right,
                          style: textTheme.fs5.copyWith(color: tokens.muted),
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
/// 摊平后的列表项：要么是一组的表头，要么是一个单词行。
class _LibraryRow {
  const _LibraryRow.section(this.level, this.count) : word = null;
  const _LibraryRow.word(this.word) : level = null, count = 0;

  final int? level;
  final int count;
  final Word? word;
}
