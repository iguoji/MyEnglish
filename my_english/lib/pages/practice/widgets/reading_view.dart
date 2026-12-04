// dart:async 提供 Timer：两遍之间要等待固定间隔。
import 'dart:async';
// dart:math 提供 Random：从释义里随机挑三条来读；同时把牌堆角度换算成弧度。
import 'dart:math' as math;

// material.dart 提供容器、手势与文字等基础组件。
import 'package:flutter/material.dart';

// 引入设计令牌与 Tabler 图标（theme.dart 已经把图标表一起导出）。
import '../../../common/theme.dart';
// 引入单词模型、发音服务与口音设置。
import '../../../models/word.dart';
import '../../../services/word_audio.dart';
import '../../../store/settings.dart';
// 模块顶栏那颗图标按钮（眼睛）的画布尺寸，与随身听答案卡用同一档。
import '../../../widgets/module_scaffold.dart';
// 随身听大卡片的正文组件：朗读卡的正文与它一字不差。
import '../../listening/widgets/listening_answer_content.dart';
// 左上角历史条：与默写卡共用的同一个组件。
import 'card_history_strip.dart';

///
/// 朗读卡自己的尺寸表。
///
/// 和默写卡共用同一套牌堆与白卡，所以「卡片里面怎么排」的数值必须单独成表：
/// 两张卡切换时，正文的起始位置、眼睛按钮的位置都不能跳。
///
abstract final class ReadingLayout {
  ///
  /// 正文起始高度：让开左上角的历史条与右上角的眼睛按钮。
  ///
  /// 由历史条自身的内缩加上一档大留白得出，改一处两张卡一起动。
  static const double contentTopInset =
      CardHistoryStrip.inset + AppSpace.p5 + AppSpace.p2;

  ///
  /// 眼睛按钮距离卡片上边和右边的留白。
  static const double actionInset = AppSpace.p2;

  ///
  /// 中间那颗圆形播放键的直径。
  ///
  /// 比按钮点击下限（44）再大一圈：它是这一屏唯一的主动作，做得比旁边
  /// 两个「上一个 / 下一个」更显眼。
  static const double playButtonSize = AppSize.touchTarget + AppSpace.p2;

  ///
  /// 历史条右侧要让开眼睛按钮的点击画布，避免文字钻进按钮里。
  static const double historyRightInset =
      actionInset + ModuleScaffoldLayout.headerButtonSize + AppSpace.p1;
}

///
/// 朗读模式：按列表顺序循环朗读，每个词读 3 遍、间隔 2 秒，
/// 再用本地 TTS 随机读 3 个中文含义（设备不支持就跳过）。
///
/// 生活化理解：像跟着磁带跟读——一个词连听三遍，每遍之间停两秒留给你反应，
/// 听完了再听几句中文解释。整本词库放完后从头再来。
///
/// 中间那张卡片与默写模式共用同一套牌堆、白卡和左上角历史条；
/// 卡片里的正文则直接复用随身听的大卡片，保证两处看到的单词与释义完全一致。
///
/// 当前下标由外层 [PracticePage] 持有并持久化，这里只负责
/// 「按给定状态播放 + 把状态变化回调出去」，切走再回来能接着读。
class ReadingView extends StatefulWidget {
  ///
  /// [words] 有序播放列表；[index] 当前下标；[repeat] 每词读几遍；[intervalSeconds] 间隔秒数。
  ///
  const ReadingView({
    required this.words,
    required this.index,
    required this.repeat,
    required this.intervalSeconds,
    required this.accent,
    required this.definitionSeparator,
    required this.audioPlayer,
    required this.onIndexChanged,
    this.suspended = false,
    this.recentResults = const <bool>[],
    this.lastReviewedAt,
    super.key,
  });

  /// 有序播放清单。
  final List<Word> words;

  /// 当前播放到的下标。
  final int index;

  /// 每个词重复几遍（想法里是 3）。
  final int repeat;

  /// 每遍之间的间隔秒数（想法里是 2）。
  final int intervalSeconds;

  /// 发音口音。
  final PronunciationAccent accent;

  /// 同一词性下多条释义之间的连接符，来自用户设置。
  final String definitionSeparator;

  /// 发音服务（含中文释义 TTS）。
  final WordAudioPlayer audioPlayer;

  /// 换词时回调，交给外层持久化下标。
  final ValueChanged<int> onIndexChanged;

  /// 词库维护期间临时停播，恢复后沿用用户原先的播放或暂停选择。
  final bool suspended;

  /// 当前词最近 5 次默写结果，从旧到新；卡片左上角圆点用。
  final List<bool> recentResults;

  /// 当前词上次默写时间（毫秒时间戳）；没练过为 null。
  final int? lastReviewedAt;

  @override
  State<ReadingView> createState() => _ReadingViewState();
}

class _ReadingViewState extends State<ReadingView> {
  ///
  /// 当前词已经完成的遍数。
  int _completed = 0;

  ///
  /// 是否正在自动播放（暂停时停表、不推进）。
  bool _playing = false;

  ///
  /// 眼睛按钮的长期状态：true 表示一直显示答案。
  bool _revealAll = false;

  ///
  /// 按住卡片时的临时状态：松手就恢复。
  bool _peeking = false;

  ///
  /// 是否要显示真实单词与释义；两者任一成立就显示。
  bool get _revealed => _revealAll || _peeking;

  ///
  /// 等待下一遍的倒计时秒数；null 表示不在等待。
  int? _remaining;

  ///
  /// 间隔倒计时定时器。
  Timer? _tickTimer;

  ///
  /// 读释义用的随机源。
  final math.Random _random = math.Random();

  ///
  /// 播放代次：换词、暂停、离开页面都会自增，让旧的异步朗读回调失效。
  int _generation = 0;
  Future<void> _suspensionStop = Future<void>.value();

  /// 正文起始高度：让开左上角历史条和右上角眼睛按钮。
  static const double _contentTopInset = ReadingLayout.contentTopInset;

  /// 眼睛按钮距离卡片上边和右边的留白。
  static const double _actionInset = ReadingLayout.actionInset;

  /// 中间那颗圆形播放键的直径。
  static const double _playButtonSize = ReadingLayout.playButtonSize;

  /// 历史条右侧要让开眼睛按钮的点击画布，避免文字钻进按钮里。
  static const double _historyRightInset = ReadingLayout.historyRightInset;

  /// 当前词，越界时兜底为 null（空列表由外层拦住，这里只是保险）。
  Word? get _current => widget.index >= 0 && widget.index < widget.words.length
      ? widget.words[widget.index]
      : null;

  /// 数据重载会创建新的对象，只有当前词的身份或正文变化才重播。
  static bool _sameReadingWord(Word? before, Word? after) {
    if (identical(before, after)) return true;
    if (before == null ||
        after == null ||
        before.id != after.id ||
        before.spelling != after.spelling ||
        before.rawMeanings.length != after.rawMeanings.length) {
      return false;
    }
    for (var index = 0; index < before.rawMeanings.length; index += 1) {
      final oldMeaning = before.rawMeanings[index];
      final newMeaning = after.rawMeanings[index];
      if (oldMeaning.pos != newMeaning.pos ||
          oldMeaning.subPos != newMeaning.subPos ||
          oldMeaning.definition != newMeaning.definition) {
        return false;
      }
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    // 进入页面默认开始播放，restore 的下标由外层传入。
    _playing = true;
    // 等首帧渲染完再通知外层和开始播放：
    // 直接在 initState 里回调会让父级在自己 build 期间 setState，抛异常。
    _scheduleCurrentWord();
  }

  @override
  void didUpdateWidget(covariant ReadingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 只有真正换词才收起「按住查看」。
    // 父页面每秒为停留时长重建一次，若在这里无条件清 _peeking，
    // 按住卡片不到一秒答案就会自己缩回去。
    final oldWord =
        oldWidget.index >= 0 && oldWidget.index < oldWidget.words.length
        ? oldWidget.words[oldWidget.index]
        : null;
    final contentChanged =
        !_sameReadingWord(oldWord, _current) ||
        oldWidget.accent != widget.accent;
    final suspensionChanged = oldWidget.suspended != widget.suspended;
    if (!contentChanged && !suspensionChanged) {
      return;
    }
    if (contentChanged) {
      _peeking = false;
      _completed = 0;
    }
    // 维护与换词都作废旧回调，恢复播放只安排一次。
    _generation += 1;
    _remaining = null;
    _cancelTick();
    if (widget.suspended) {
      if (suspensionChanged) {
        _suspensionStop = widget.audioPlayer.stop().catchError((Object _) {});
      }
      return;
    }
    if (_playing) _scheduleCurrentWord();
  }

  @override
  void dispose() {
    _generation += 1;
    _cancelTick();
    unawaited(widget.audioPlayer.stop());
    super.dispose();
  }

  ///
  /// 取消间隔倒计时定时器。
  void _cancelTick() {
    _tickTimer?.cancel();
    _tickTimer = null;
  }

  void _scheduleCurrentWord() {
    final generation = _generation;
    scheduleMicrotask(() async {
      // 等维护时发出的停止请求完成，防止它中断恢复后的新播放。
      await _suspensionStop;
      if (!mounted ||
          generation != _generation ||
          widget.suspended ||
          !_playing) {
        return;
      }
      unawaited(_playCurrentWord());
    });
  }

  ///
  /// 播放当前词一遍；播放完成后按「遍数 → 间隔 → 读释义 → 换词」推进。
  Future<void> _playCurrentWord() async {
    if (!mounted || widget.suspended || !_playing) return;
    final word = _current;
    if (word == null) return;
    final generation = _generation;
    try {
      await widget.audioPlayer.playRandomChannel(word.spelling, widget.accent);
    } catch (_) {
      // 单个词发音失败（网络/引擎问题）不该让整条朗读停摆，照常推进到下一遍。
    }
    // 旧代次的回调直接丢弃，防止换词后旧词还在推进状态。
    if (!mounted ||
        generation != _generation ||
        widget.suspended ||
        !_playing) {
      return;
    }
    setState(() => _completed = math.min(_completed + 1, widget.repeat));
    if (_completed < widget.repeat) {
      _waitThenPlay();
      return;
    }
    // 三遍读完了：读三个随机中文含义，再换下一个词。
    await _speakMeanings(word, generation);
    if (!mounted ||
        generation != _generation ||
        widget.suspended ||
        !_playing) {
      return;
    }
    _advance();
  }

  ///
  /// 等待固定间隔后播放下一遍，每秒刷新一次倒计时显示。
  void _waitThenPlay() {
    if (widget.suspended || !_playing) return;
    final generation = _generation;
    var left = widget.intervalSeconds < 0 ? 0 : widget.intervalSeconds;
    setState(() => _remaining = left);
    _cancelTick();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      left -= 1;
      if (!mounted ||
          generation != _generation ||
          widget.suspended ||
          !_playing) {
        timer.cancel();
        return;
      }
      if (left <= 0) {
        timer.cancel();
        _tickTimer = null;
        setState(() => _remaining = null);
        unawaited(_playCurrentWord());
      } else {
        setState(() => _remaining = left);
      }
    });
  }

  ///
  /// 随机读最多三个中文含义；设备不支持中文 TTS 时会在服务层静默跳过。
  Future<void> _speakMeanings(Word word, int generation) async {
    final definitions = word.allMeanings
        .map((meaning) => meaning.definition.trim())
        .where((text) => text.isNotEmpty)
        .toList();
    if (definitions.isEmpty) return;
    // 打乱后取前三条，不足三条就全读。
    definitions.shuffle(_random);
    final picked = definitions.take(3).toList();
    for (final text in picked) {
      if (!mounted ||
          generation != _generation ||
          widget.suspended ||
          !_playing) {
        return;
      }
      await widget.audioPlayer.speakText(text);
    }
  }

  ///
  /// 换到下一个词：到末尾就回到开头（列表循环）。
  void _advance() {
    if (!mounted || widget.suspended || !_playing || widget.words.isEmpty) {
      return;
    }
    setState(() {
      _completed = 0;
      _remaining = null;
    });
    final next = (widget.index + 1) % widget.words.length;
    _changeIndex(next);
  }

  /// 只有一个词时索引不会变化，仍需主动安排下一轮朗读。
  void _changeIndex(int index) {
    if (widget.suspended) return;
    widget.onIndexChanged(index);
    if (index == widget.index && _playing) {
      _scheduleCurrentWord();
    }
  }

  ///
  /// 上一个词。
  void _previous() {
    if (widget.suspended || widget.words.isEmpty) return;
    _generation += 1;
    _cancelTick();
    _completed = 0;
    _remaining = null;
    final prev = (widget.index - 1 + widget.words.length) % widget.words.length;
    _changeIndex(prev);
  }

  ///
  /// 下一个词。
  void _next() {
    if (widget.suspended || widget.words.isEmpty) return;
    _generation += 1;
    _cancelTick();
    _completed = 0;
    _remaining = null;
    final next = (widget.index + 1) % widget.words.length;
    _changeIndex(next);
  }

  ///
  /// 播放 / 暂停切换。
  void _togglePlay() {
    if (widget.suspended) return;
    if (_playing) {
      // 暂停：自增代次让在途朗读失效，停表并停止声音。
      _generation += 1;
      _cancelTick();
      _playing = false;
      _remaining = null;
      unawaited(widget.audioPlayer.stop());
    } else {
      _playing = true;
      _scheduleCurrentWord();
    }
    setState(() {});
  }

  ///
  /// 牌堆里的一张底牌：只有白底、细边和圆角，不承载任何内容。
  ///
  /// 数值与默写模式的卡片完全一致，切模式时中间那叠牌不会变形。
  Widget _cardShell(AppTokens tokens) => Container(
    decoration: BoxDecoration(
      color: tokens.card,
      borderRadius: BorderRadius.circular(AppRadius.roundedLg),
      border: Border.all(color: tokens.rowBorder),
    ),
  );

  ///
  /// 顶层白卡：牌堆最上面那张，承载历史条、眼睛按钮和单词释义。
  ///
  /// 结构与默写卡一致（左上圆点 + 上次默写时间），正文则换成随身听大卡片
  /// 用的同一个组件，按住卡片临时查看、点眼睛常显。
  Widget _buildCard(AppTokens tokens, Word word) {
    return GestureDetector(
      // 整张卡片都能「按住看答案」，和随身听的答案卡手感一致。
      behavior: HitTestBehavior.translucent,
      onLongPressStart: (_) => setState(() => _peeking = true),
      onLongPressEnd: (_) => setState(() => _peeking = false),
      // Material 同时画出背景、圆角和边框，眼睛按钮的水波纹也才有落点。
      child: Material(
        color: tokens.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.roundedLg),
          side: BorderSide(color: tokens.rowBorder, width: AppStroke.thin),
        ),
        // 正文按同一个圆角轮廓裁剪，滚动时不会从圆角处漏出来。
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // 正文：与随身听大卡片同一棵布局树，显隐切换不跳动。
            Positioned.fill(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.p3,
                  _contentTopInset,
                  AppSpace.p3,
                  AppSpace.p3,
                ),
                child: ListeningAnswerContent(
                  word: word,
                  tokens: tokens,
                  definitionSeparator: widget.definitionSeparator,
                  revealed: _revealed,
                ),
              ),
            ),
            // 左上角：最近对错圆点 + 上次默写时间。
            Positioned(
              top: CardHistoryStrip.inset,
              left: CardHistoryStrip.inset,
              right: _historyRightInset,
              child: IgnorePointer(
                child: CardHistoryStrip(
                  results: widget.recentResults,
                  lastReviewedAt: widget.lastReviewedAt,
                  tokens: tokens,
                ),
              ),
            ),
            // 右上角：眼睛按钮，点一下常显/常隐。
            Positioned(
              top: _actionInset,
              right: _actionInset,
              child: ModuleIconButton(
                key: const Key('reading-toggle-answer'),
                icon: _revealAll ? AppGlyph.revealed : AppGlyph.hidden,
                color: tokens.muted,
                // 图标贴住画布右上角，和随身听那颗按钮同一个画法。
                alignment: Alignment.topRight,
                onTap: () => setState(() => _revealAll = !_revealAll),
              ),
            ),
          ],
        ),
      ),
    );
  }

  ///
  /// 画一行的三个播放控制按钮：上一个、播放/暂停、下一个。
  Widget _buildControls(AppTokens tokens) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          key: const Key('reading-previous'),
          onPressed: _previous,
          icon: Icon(AppGlyph.previousTrack, color: tokens.textMedium),
          iconSize: AppIcon.i32,
        ),
        const SizedBox(width: AppSpace.p4),
        Material(
          color: AppTokens.primary,
          shape: const CircleBorder(),
          child: InkWell(
            key: const Key('reading-toggle'),
            onTap: _togglePlay,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: _playButtonSize,
              height: _playButtonSize,
              child: Icon(
                _playing ? AppGlyph.pause : AppGlyph.play,
                color: Colors.white,
                size: AppIcon.i24,
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpace.p4),
        IconButton(
          key: const Key('reading-next'),
          onPressed: _next,
          icon: Icon(AppGlyph.nextTrack, color: tokens.textMedium),
          iconSize: AppIcon.i32,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final word = _current;
    if (word == null) {
      return const Center(child: Text('还没有可朗读的单词'));
    }
    return Column(
      children: [
        // 中段：四层错落牌堆 + 顶层卡片，与默写模式同一套骨架。
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.pBase,
              AppSpace.p2,
              AppSpace.pBase,
              AppSpace.p2,
            ),
            child: Stack(
              children: [
                for (final degrees in <double>[0.9, -0.9, 0.55, -0.55])
                  Positioned.fill(
                    child: Transform.rotate(
                      angle: degrees * math.pi / 180,
                      child: _cardShell(tokens),
                    ),
                  ),
                Positioned.fill(child: _buildCard(tokens, word)),
              ],
            ),
          ),
        ),
        // 状态行：正在读第几遍 / 间隔倒计时。
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.p1),
          child: Text(
            _remaining != null
                ? '$_remaining 秒后读下一遍'
                : '第 $_completed / ${widget.repeat} 遍',
            style: Theme.of(
              context,
            ).textTheme.fs6.copyWith(color: tokens.textSecondary),
          ),
        ),
        // 控制区：上一个 / 播放暂停 / 下一个。
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.pBase),
          child: _buildControls(tokens),
        ),
      ],
    );
  }
}
