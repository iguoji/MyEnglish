// dart:async 提供 Timer：答错停留、转阶段、候选变绿停顿都靠它。
import 'dart:async';
// dart:math 用来把牌堆角度换成弧度、抖动插值，以及给含义题洗牌。
import 'dart:math' as math;

// material.dart 提供容器、布局、动画与文字等基础组件。
import 'package:flutter/material.dart';
// services.dart 用于系统导航条颜色与答题触觉反馈。
import 'package:flutter/services.dart';

// 引入全局设计令牌（颜色、图标、间距、时长）。
import '../../../common/theme.dart';
import '../../../common/toast.dart';
import '../../../services/app_log.dart';
// 引入听音辨义同款组件：大圆扬声器、播音胶囊、词性含义面板、四选一候选。
import '../../../widgets/audio_speaker_button.dart';
import '../../../widgets/audio_playback_capsule.dart';
import '../../../widgets/answer_slots.dart';
import '../../../widgets/choice_option_grid.dart';
import '../../../widgets/pos_meaning_panel.dart';
import '../../../widgets/qwerty_keyboard.dart';
import '../../../widgets/question_content_transition.dart';
// 复用拼写巩固的尺寸表与听音辨义的正文尺寸。
import '../../spelling_reinforcement/widgets/spelling_layout.dart';
import '../../listening_meaning/widgets/listening_meaning_layout.dart';
// 引入单词与含义模型。
import '../../../models/word.dart';
import '../../../models/meaning.dart';
// 左上角「最近 5 次对错圆点 + 上次默写时间」：与朗读卡共用的同一个组件。
import 'card_history_strip.dart';

///
/// 默写题卡自己的尺寸与节奏表。
///
/// 这张表只管「这一张牌」：卡片入场 / 轻抬 / 飞出三段动画的时长与位移、
/// 牌堆错开的角度、正文给左上角历史条让出的高度。
///
/// 动画参数为什么单独成表而不是塞进 AppDuration：总表管的是「全站通用的
/// 过渡节奏」，而这三段是**这一张牌**的造型动作（往哪飞、转几度、抬多高），
/// 换到别的页面没有意义。时长仍然引用总表的台阶，不另写数字。
///
abstract final class DictationCardLayout {
  ///
  /// 顶牌入场动画时长：比一次普通过渡长一点，让「抽出一张牌」看得出过程。
  static const int entranceDurationMs = AppDuration.ms350;

  ///
  /// 答完后轻轻抬起再落回的时长。
  static const int doneDurationMs = AppDuration.ms250;

  ///
  /// 点「下一题」后把顶牌发出去的时长。
  static const int dealDurationMs = AppDuration.ms250;

  ///
  /// 入场用的缓出曲线：起手快、收尾慢，落定感更强。
  static const Cubic entranceCurve = Cubic(0.16, 1, 0.3, 1);

  ///
  /// 发牌用的缓入缓出曲线，抄 demo 的 cubic-bezier(.2,.7,.3,1)。
  static const Cubic dealCurve = Cubic(0.2, 0.7, 0.3, 1);

  ///
  /// 牌堆里底牌各自错开的角度（度）。四张底牌两两成对，形成轻微扇形。
  static const List<double> stackAngles = <double>[0.9, -0.9, 0.55, -0.55];

  ///
  /// 发牌时往左上飞出的水平距离。
  static const double dealOffsetX = AppSpace.p6 + AppSpace.p5 + AppSpace.p4;

  ///
  /// 发牌时往左上飞出的垂直距离。
  static const double dealOffsetY = AppSpace.p5 - AppSpace.p1;

  ///
  /// 入场时从右下方落定的起始水平偏移。
  static const double entranceOffsetX = AppSpace.p5 + AppSpace.p1;

  ///
  /// 入场时从右下方落定的起始垂直偏移。
  static const double entranceOffsetY = AppSpace.p3;

  ///
  /// 发牌时顺时针转过的角度（度）。
  static const double dealRotationDegrees = -3;

  ///
  /// 入场时逆时针转过的起始角度（度）。
  static const double entranceRotationDegrees = 1.8;

  ///
  /// 答完后顶牌轻轻抬起的高度（先抬再落回，形成一次呼吸）。
  static const double doneLiftHeight = AppSpace.p1;

  ///
  /// 正文顶部为左上角历史条让出的高度。
  ///
  /// 历史条本身贴着卡片上沿一档，再加上它自身的高度与一档缝，
  /// 就是正文该从哪里开始。
  static const double contentTopInset =
      CardHistoryStrip.inset + AppSpace.p5 + AppSpace.p2;

  ///
  /// 卡片底部提示区的高度：上下各一档内边距 + 一枚小图标 + 一行缝。
  ///
  /// 这个值要从正文可用高度里预先扣掉，正文才能继续垂直居中。
  static const double hintHeight = AppSpace.p3 * 2 + AppIcon.i16 + AppSpace.p1;
}

///
/// 默写题的两个阶段，和听音辨义完全对应：先拼出单词，再逐条选释义。
enum _DictationStage {
  /// 听发音拼单词。
  word,

  /// 按顺序选择每条中文释义。
  meaning,
}

///
/// 默写模式的一道题：听发音 → 拼出单词 → 逐条选释义 → 停在完成态。
///
/// 拼写阶段沿用拼写巩固那套逻辑（逐字填入、大小写对齐、整词自检、
/// 答错抖红清空重来）；整词拼对后不急着切词，而是像听音辨义那样进入
/// 含义选择阶段。全部释义答完后也不自动切词，而是停在完成态，由用户
/// 选择「再试一次」或「下一题」。
class DictationView extends StatefulWidget {
  const DictationView({
    required this.word,
    required this.allWords,
    required this.accentLabel,
    required this.definitionSeparator,
    required this.isPlaying,
    required this.onPlayTap,
    required this.onCompleted,
    required this.onRetry,
    required this.onNext,
    this.recentResults = const <bool>[],
    this.lastReviewedAt,
    super.key,
  });

  /// 当前单词。
  final Word word;

  /// 整本词库，用来给含义题挑干扰项。
  final List<Word> allWords;

  /// 口音显示名，交给播音胶囊。
  final String accentLabel;

  /// 同词性多条释义之间的分隔符，来自用户设置。
  final String definitionSeparator;

  /// 发音是否进行中（喇叭波纹状态）。
  final bool isPlaying;

  /// 点扬声器、播音胶囊或白卡任意位置发音。
  final VoidCallback onPlayTap;

  /// 拼写和全部释义都答完后回调：只把本次结果交给外层暂存，
  /// 真正结算要等用户点「下一题」。
  final void Function(bool correct, int elapsedMs) onCompleted;

  /// 完成态点「再试一次」：外层丢掉暂存结果，左上角圆点回到原样。
  final VoidCallback onRetry;

  /// 完成态点「下一题」：外层先结算本题，再换词。
  final Future<void> Function() onNext;

  /// 最近 5 次默写结果，从旧到新；卡片左上角圆点用。
  final List<bool> recentResults;

  /// 上一次默写时间（毫秒时间戳）；没练过为 null。
  final int? lastReviewedAt;

  @override
  State<DictationView> createState() => _DictationViewState();
}

class _DictationViewState extends State<DictationView>
    with TickerProviderStateMixin {
  /// 当前阶段：先拼单词，再选释义。
  _DictationStage _stage = _DictationStage.word;

  /// 整词是否已经答完，完成后底部换成「再试一次 / 下一题」。
  bool _isCurrentWordComplete = false;

  /// 已输入的字符，按答案原形逐格对齐（含自动补上的静态字符）。
  final List<String> _typedLetters = <String>[];

  /// 每格对应的入场动画编号；自动补的静态字符用 -1 表示不播动画。
  final List<int> _typedEntryTokens = <int>[];
  int _nextLetterEntryToken = 0;

  /// 自检反馈期间锁住键盘。
  bool _inputLocked = false;
  bool _showWrongFeedback = false;
  bool _showCorrectFeedback = false;

  /// 答错抖动的控制器，关键帧与时长都取自拼写巩固的尺寸表。
  late final AnimationController _shakeController;
  Timer? _unlockTimer;
  Timer? _advanceTimer;
  Timer? _answerTimer;

  /// 本题开始时刻，用来算用时；「再试一次」会重新计时。
  DateTime _startedAt = DateTime.now();

  /// 本题累计错误次数：拼写错和含义错都算，决定最后圆点的颜色。
  int _currentWrong = 0;

  /// 当前正在作答第几条释义（摊平后的下标）。
  int _meaningIndex = 0;

  /// 四个候选项与对错标记。
  List<String> _options = const <String>[];
  final Set<String> _wrongOptions = <String>{};
  final Set<String> _correctOptions = <String>{};

  /// 正确候选变绿的短暂停顿期间不接受下一击，避免连点跨题。
  bool _answerLocked = false;

  /// 卡片三档动作：入场、答完轻抬、下一题发出去。
  late final AnimationController _cardInController;
  late final AnimationController _cardDoneController;
  late final AnimationController _cardDealController;
  bool _isDealing = false;

  /// 入场动画只安排一次；MediaQuery 要等组件挂载后才能读。
  bool _entranceHandled = false;

  /// 目标拼写保留大小写和静态字符，和字母格逐格对应。
  String get _targetSpelling => widget.word.spelling;

  /// 是否已填满整词。
  bool get _isFilled => _typedLetters.length >= _targetSpelling.length;

  /// 当前要找出的那一条释义。
  Meaning? get _currentMeaning => _meaningIndex < _flatMeanings.length
      ? _flatMeanings[_meaningIndex]
      : null;

  /// 按词性分组摊平后的全部释义，顺序与公共面板一致。
  List<Meaning> get _flatMeanings => [
    for (final group in widget.word.meaningGroups)
      for (final meaning in group.meanings) meaning,
  ];

  /// 公共面板按词性合并后的行；揭示条数与当前下标都用摊平口径。
  List<PosMeaningRow> get _meaningRows =>
      PosMeaningRow.fromGroups(widget.word.meaningGroups);

  ///
  /// 白卡底部提示，和听音辨义同一个口径：
  /// 本题错过就显示累计错误次数；全程零错且完成时显示「一气呵成」。
  /// 拼写阶段答错也走这里，不再在答案槽位组下方单独提示。
  ({Color color, IconData icon, String? text}) get _cardHint {
    if (!_isCurrentWordComplete && _currentWrong == 0) {
      return (color: AppTokens.danger, icon: AppGlyph.warning, text: null);
    }
    if (_currentWrong > 0) {
      return (
        color: AppTokens.danger,
        icon: AppGlyph.warning,
        text: '本题已答错 $_currentWrong 次',
      );
    }
    if (_isCurrentWordComplete) {
      return (
        color: AppTokens.success,
        icon: AppGlyph.allCorrect,
        text: '一气呵成 · 完美通过！',
      );
    }
    return (color: AppTokens.danger, icon: AppGlyph.warning, text: null);
  }

  static bool _isLetter(String character) => AnswerSlots.isLetter(character);

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: SpellingLayout.shakeDurationMs),
    );
    _cardInController = AnimationController(
      vsync: this,
      duration: const Duration(
        milliseconds: DictationCardLayout.entranceDurationMs,
      ),
    );
    _cardDoneController = AnimationController(
      vsync: this,
      duration: const Duration(
        milliseconds: DictationCardLayout.doneDurationMs,
      ),
    );
    _cardDealController = AnimationController(
      vsync: this,
      duration: const Duration(
        milliseconds: DictationCardLayout.dealDurationMs,
      ),
    );
    _autoFillNonLetters();
    _advancePrefilledWord();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entranceHandled) return;
    _entranceHandled = true;
    // MediaQuery 属于 InheritedWidget，initState 时组件还没挂到树上，
    // 在那里读取会抛异常、让页面构建中断，必须放到这里读。
    // 系统开启「减少动态效果」时直接把卡片停在终态，不做位移。
    if (MediaQuery.disableAnimationsOf(context)) {
      _cardInController.duration = Duration.zero;
      _cardDoneController.duration = Duration.zero;
      _cardDealController.duration = Duration.zero;
      _cardInController.value = 1;
    } else {
      _cardInController.forward();
    }
  }

  @override
  void dispose() {
    _unlockTimer?.cancel();
    _advanceTimer?.cancel();
    _answerTimer?.cancel();
    _shakeController.dispose();
    _cardInController.dispose();
    _cardDoneController.dispose();
    _cardDealController.dispose();
    super.dispose();
  }

  /// 答案这一格是大写就转大写，否则小写。和拼写巩固同一条规则。
  String _alignCaseToAnswer(String letter, int index) {
    if (index < 0 || index >= _targetSpelling.length) return letter;
    final expected = _targetSpelling[index];
    return expected == expected.toUpperCase()
        ? letter.toUpperCase()
        : letter.toLowerCase();
  }

  /// 把紧跟在已输入字母后面的静态字符自动补上，光标落到下一个字母格。
  void _autoFillNonLetters() {
    var index = _typedLetters.length;
    while (index < _targetSpelling.length &&
        !_isLetter(_targetSpelling[index])) {
      _typedLetters.add(_targetSpelling[index]);
      _typedEntryTokens.add(-1);
      index += 1;
    }
  }

  /// 兼容旧词库中没有英文字母的内容，避免整词已自动填满却无法继续。
  void _advancePrefilledWord() {
    if (!_isFilled) return;
    scheduleMicrotask(() {
      if (mounted && !_isCurrentWordComplete) _onWordSolved();
    });
  }

  /// 敲一个字母：先照常填入，整词填满后才统一自检。
  void _onLetter(String letter) {
    if (_inputLocked || _isFilled || _isCurrentWordComplete) return;
    final slotIndex = _typedLetters.length;
    setState(() {
      _typedLetters.add(_alignCaseToAnswer(letter, slotIndex));
      _typedEntryTokens.add(_nextLetterEntryToken++);
      _autoFillNonLetters();
    });
    if (_isFilled) _evaluateCurrentWord();
  }

  /// 退格：先退掉自动补的静态字符，再退一个真正敲进去的字母。
  void _onDelete() {
    if (_inputLocked || _typedLetters.isEmpty || _isCurrentWordComplete) return;
    setState(() {
      while (_typedLetters.isNotEmpty && !_isLetter(_typedLetters.last)) {
        _typedLetters.removeLast();
        _typedEntryTokens.removeLast();
      }
      if (_typedLetters.isNotEmpty) {
        _typedLetters.removeLast();
        _typedEntryTokens.removeLast();
      }
    });
  }

  /// 整词填完后一次性比较，不在输入过程中逐字报错。
  void _evaluateCurrentWord() {
    final correct =
        _typedLetters.join().toLowerCase() == _targetSpelling.toLowerCase();
    if (correct) {
      _onWordSolved();
    } else {
      _onWrongAnswer();
    }
  }

  /// 答错：整排抖红，白卡底部累加错误次数，停留一会儿后清空重拼同一个词。
  ///
  /// 这里只累计本题错误次数，不写统计；左上角圆点只在整题完成后预览。
  void _onWrongAnswer() {
    _inputLocked = true;
    if (!mounted) return;
    _currentWrong += 1;
    AppLog.i(
      'practice',
      '拼写答错 wordId=${widget.word.id} '
          'word=${widget.word.spelling} input=${_typedLetters.join()} '
          'wrong=$_currentWrong',
    );
    setState(() {
      _showWrongFeedback = true;
      _showCorrectFeedback = false;
      _inputLocked = true;
    });
    _shakeController.forward(from: 0);
    unawaited(HapticFeedback.selectionClick());
    _unlockTimer?.cancel();
    _unlockTimer = Timer(
      const Duration(milliseconds: SpellingLayout.wrongFeedbackDurationMs),
      () {
        if (!mounted) return;
        setState(() {
          _typedLetters.clear();
          _typedEntryTokens.clear();
          _autoFillNonLetters();
          _showWrongFeedback = false;
          _inputLocked = false;
        });
      },
    );
  }

  /// 拼写答对：整排转绿，短暂停留后像听音辨义那样进入含义选择。
  void _onWordSolved() {
    _inputLocked = true;
    if (!mounted) return;
    setState(() {
      _showCorrectFeedback = true;
      _showWrongFeedback = false;
      _inputLocked = true;
    });
    _advanceTimer?.cancel();
    _advanceTimer = Timer(
      const Duration(milliseconds: SpellingLayout.wordAdvanceDelayMs),
      () {
        if (!mounted) return;
        if (_flatMeanings.isEmpty) {
          _completeCurrentWord();
          return;
        }
        setState(() {
          _stage = _DictationStage.meaning;
          _meaningIndex = 0;
          _wrongOptions.clear();
          _correctOptions.clear();
          _options = _buildOptions();
        });
      },
    );
  }

  ///
  /// 给当前释义配四个候选：一条正确答案，加三条从词库其它词里挑的释义。
  /// 顺序每次洗牌，和听音辨义「四选一」的观感一致。
  ///
  /// 干扰项用集合去重、再一次性洗牌：原来每遇到一条候选都要在 List 上线性
  /// 查一遍重，词库上千词、每题又有好几条释义时，点击后那一下会明显卡顿。
  List<String> _buildOptions() {
    final answer = _currentMeaning?.definition.trim() ?? '';
    // 本词的其它正确释义也不能成为错项，尤其同词性多义项无法靠空位区分。
    final seen = <String>{
      answer,
      for (final meaning in _flatMeanings) meaning.definition.trim(),
    };
    final pool = <String>[];
    for (final word in widget.allWords) {
      if (word.id == widget.word.id) continue;
      for (final meaning in word.allMeanings) {
        final text = meaning.definition.trim();
        if (text.isEmpty || !seen.add(text)) continue;
        pool.add(text);
      }
    }
    final random = math.Random();
    pool.shuffle(random);
    final options = <String>[answer, ...pool.take(3)];
    // 词库太小时兜底，保证 ChoiceOptionGrid 永远拿到四张卡。
    var fallback = 1;
    while (options.length < 4) {
      options.add('其它含义 $fallback');
      fallback += 1;
    }
    options.shuffle(random);
    return options;
  }

  ///
  /// 点一个候选项：错了置灰并累计错误，对了先变绿，短暂停顿后推进。
  /// 和听音辨义一样，最后一条答完后不自动切词，而是进入完成态。
  void _pickOption(String text) {
    if (_isCurrentWordComplete ||
        _answerLocked ||
        _wrongOptions.contains(text)) {
      return;
    }
    if (text != _currentMeaning?.definition.trim()) {
      _currentWrong += 1;
      AppLog.i(
        'practice',
        '释义答错 wordId=${widget.word.id} '
            'word=${widget.word.spelling} meaningIndex=$_meaningIndex '
            'selected=$text expected=${_currentMeaning?.definition} '
            'options=$_options wrong=$_currentWrong',
      );
      unawaited(HapticFeedback.heavyImpact());
      if (!mounted) return;
      setState(() => _wrongOptions.add(text));
      return;
    }

    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _answerLocked = true;
      _correctOptions.add(text);
    });
    _answerTimer?.cancel();
    _answerTimer = Timer(const Duration(milliseconds: AppDuration.ms160), () {
      if (!mounted) return;
      final isLast = _meaningIndex + 1 >= _flatMeanings.length;
      setState(() {
        _answerLocked = false;
        _meaningIndex += 1;
        _wrongOptions.clear();
        _correctOptions.clear();
        if (!isLast) _options = _buildOptions();
      });
      if (isLast) _completeCurrentWord();
    });
  }

  ///
  /// 拼写和全部释义都答完：停在完成态，把结果交给外层暂存，并奖励一次发音。
  /// 这里不写统计、不改难度，用户点「下一题」时才真正结算。
  void _completeCurrentWord() {
    _advanceTimer?.cancel();
    _answerTimer?.cancel();
    if (!mounted) return;
    unawaited(HapticFeedback.mediumImpact());
    // demo 里答完只是轻抬一下顶牌，不做发牌；这里保留这个节奏。
    _cardDoneController.forward(from: 0);
    setState(() {
      _isCurrentWordComplete = true;
      _wrongOptions.clear();
      _correctOptions.clear();
      _options = const <String>[];
    });
    final elapsed = DateTime.now().difference(_startedAt).inMilliseconds;
    widget.onCompleted(_currentWrong == 0, elapsed < 0 ? 0 : elapsed);
    // 和听音辨义一样，完成本题后自动重播一次发音作为奖励。
    widget.onPlayTap();
  }

  ///
  /// 「再试一次」：只重置题卡自己的状态；外层丢掉暂存结果。
  /// 重做会从拼写阶段开始，错误次数归零，并重新播放发音。
  void _retryCurrentWord() {
    if (!_isCurrentWordComplete) return;
    _unlockTimer?.cancel();
    _advanceTimer?.cancel();
    _answerTimer?.cancel();
    unawaited(HapticFeedback.lightImpact());
    widget.onRetry();
    if (!mounted) return;
    setState(() {
      _stage = _DictationStage.word;
      _isCurrentWordComplete = false;
      _typedLetters.clear();
      _typedEntryTokens.clear();
      _autoFillNonLetters();
      _meaningIndex = 0;
      _currentWrong = 0;
      _wrongOptions.clear();
      _correctOptions.clear();
      _options = const <String>[];
      _answerLocked = false;
      _inputLocked = false;
      _showWrongFeedback = false;
      _showCorrectFeedback = false;
      _startedAt = DateTime.now();
      _shakeController.reset();
    });
    // 重做也走一次完整的入场，像从牌堆里重新抽出一张新卡。
    _cardDoneController.reset();
    _cardDealController.reset();
    _cardInController.forward(from: 0);
    _advancePrefilledWord();
    widget.onPlayTap();
  }

  ///
  /// 「下一题」：发牌同时开始保存，外层保存完成并等动画结束后再换词。
  /// 保存失败时复原完成态，保留结果供用户重试。
  Future<void> _goToNextWord() async {
    if (!_isCurrentWordComplete || _isDealing) return;
    unawaited(HapticFeedback.lightImpact());
    setState(() => _isDealing = true);
    _cardDealController.forward(from: 0);
    try {
      await widget.onNext();
    } catch (_) {
      if (!mounted) return;
      _cardDealController.reset();
      setState(() => _isDealing = false);
      Toast.show(context, '本题记录未保存，请再点一次下一题');
    }
  }

  ///
  /// 把一组关键帧按动画进度线性插值，得到这一帧的横向位移。
  static double _interpolateFrames(List<double> frames, double t) {
    final scaled = (t * (frames.length - 1)).clamp(
      0.0,
      (frames.length - 1).toDouble(),
    );
    final index = scaled.floor().clamp(0, frames.length - 2);
    final fraction = scaled - index;
    return frames[index] + (frames[index + 1] - frames[index]) * fraction;
  }

  /// 答案槽位：外面套一层抖动动画，答错时整排左右摇头。
  Widget _buildSlots() {
    final tone = _showWrongFeedback
        ? AnswerSlotTone.wrong
        : (_showCorrectFeedback
              ? AnswerSlotTone.correct
              : AnswerSlotTone.neutral);
    return AnimatedBuilder(
      animation: _shakeController,
      builder: (context, child) {
        final offset = _showWrongFeedback
            ? _interpolateFrames(
                SpellingLayout.shakeKeyframes,
                _shakeController.value,
              )
            : 0.0;
        return Transform.translate(offset: Offset(offset, 0), child: child);
      },
      child: AnswerSlots(
        key: const Key('dictation-answer-slots'),
        tone: tone,
        showCaret: !_inputLocked,
        cells: [
          for (var i = 0; i < _targetSpelling.length; i += 1)
            if (!_isLetter(_targetSpelling[i]))
              AnswerSlotCell.static(
                _targetSpelling[i],
                key: Key('dictation-slot-$i'),
              )
            else
              AnswerSlotCell(
                key: Key('dictation-slot-$i'),
                text: _targetSpelling[i],
                shown: i < _typedLetters.length ? _typedLetters[i] : null,
                filled: i < _typedLetters.length,
                entryToken:
                    i < _typedEntryTokens.length && _typedEntryTokens[i] >= 0
                    ? _typedEntryTokens[i]
                    : null,
              ),
        ],
      ),
    );
  }

  /// 牌堆里的一张底牌：只有白底、细边和圆角，不承载任何内容。
  Widget _cardShell(AppTokens tokens) => Container(
    decoration: BoxDecoration(
      color: tokens.card,
      borderRadius: BorderRadius.circular(AppRadius.roundedLg),
      border: Border.all(color: tokens.rowBorder),
    ),
  );

  ///
  /// 左上角历史条：最近 5 次对错圆点 + 上次默写时间。
  ///
  /// 题目刚答完还没点「下一题」时，先把本次结果作为预览追加进去；
  /// 这只是界面上的假样子，不写数据库。点「再试一次」后本题不再算完成，
  /// 预览自然消失，圆点就回到原来的历史记录。
  Widget _buildHistoryStrip(AppTokens tokens) {
    final states = <bool?>[...widget.recentResults];
    if (_isCurrentWordComplete) states.add(_currentWrong == 0);
    return CardHistoryStrip(
      results: states,
      lastReviewedAt: widget.lastReviewedAt,
      tokens: tokens,
    );
  }

  /// 拼写阶段的正文：大圆扬声器 →「这个单词是？」→ 提示语 → 答案槽位。
  /// 答错后的错误次数统一放到白卡底部提示区显示。
  List<Widget> _buildWordStage(TextTheme textTheme) => [
    AudioSpeakerButton(
      key: const Key('dictation-word-card-speaker'),
      isPlaying: widget.isPlaying,
      onTap: widget.onPlayTap,
      size: ListeningMeaningLayout.questionSpeakerSize,
      iconSize: AppIcon.i32,
    ),
    const SizedBox(height: AppSpace.pBase),
    // 阶段标题降到 16：原来 18 只比它下面那句 14 的提示语大 4 像素，
    // 却又比大单词小太多，夹在中间既压不住也不协调。16 和顶栏应用名同档，
    // 「页面级标题」这一层就统一了。
    Text('这个单词是？', style: textTheme.fs4Semibold),
    const SizedBox(height: AppSpace.p2),
    Text(
      '仔细听发音，在下面键盘中输入正确的单词拼写',
      textAlign: TextAlign.center,
      style: textTheme.fs5.copyWith(color: AppTokens.of(context).textSecondary),
    ),
    const SizedBox(height: AppSpace.pBase),
    _buildSlots(),
  ];

  /// 含义阶段的正文：大号单词 → 播音胶囊 → 逐条揭示的释义面板。
  List<Widget> _buildMeaningStage(TextTheme textTheme) => [
    Text(
      widget.word.spelling,
      textAlign: TextAlign.center,
      // 大单词从 40 降到 32。
      //
      // 40 是 14 号正文的 2.9 倍，跳得太大：单词一显出来，周围一切都
      // 显得局促；而 concentrate 这种长词在 40 号下会顶满整行甚至换行。
      // 32 仍是全站最大的一档，配上加粗已经足够突出，长词也放得下。
      style: textTheme.heroWord.copyWith(
        height: ListeningMeaningLayout.wordLineHeight,
      ),
    ),
    const SizedBox(height: AppSpace.pBase),
    AudioPlaybackCapsule(
      isPlaying: widget.isPlaying,
      onTap: widget.onPlayTap,
      accentLabel: widget.accentLabel,
    ),
    const SizedBox(height: AppSpace.pBase),
    PosMeaningPanel.reveal(
      rows: _meaningRows,
      separator: widget.definitionSeparator,
      revealedCount: _meaningIndex,
      activeIndex: _meaningIndex < _flatMeanings.length ? _meaningIndex : null,
      keyPrefix: 'dictation',
    ),
  ];

  /// 白卡底部提示：错误次数或全对，样式照抄听音辨义的卡内提示。
  Widget _buildCardHint(
    ({Color color, IconData icon, String? text}) hint,
    TextTheme textTheme,
  ) {
    final text = hint.text;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.all(AppSpace.p3),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(hint.icon, size: AppIcon.i16, color: hint.color),
            const SizedBox(width: AppSpace.p2),
            Text(
              text,
              style: textTheme.fs5Semibold.copyWith(color: hint.color),
            ),
          ],
        ),
      ),
    );
  }

  /// 完成态底部按钮：左「再试一次」，右「下一题」，和听音辨义同一套布局。
  Widget _buildNextQuestionButton(TextTheme textTheme) {
    // demo 的按钮容器是一档小动作上移淡入；这里照同一节奏，减轻完成态的突兀感。
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: AppDuration.ms160),
      curve: Curves.easeOut,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * AppSpace.p1),
          child: child,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.pBase,
          AppSpace.p0,
          AppSpace.pBase,
          AppSpace.p0,
        ),
        child: SizedBox(
          width: double.infinity,
          height: ListeningMeaningLayout.actionHeight,
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('retry-dictation-word'),
                  onPressed: _isDealing ? null : _retryCurrentWord,
                  icon: const Icon(AppGlyph.retry, size: AppIcon.i16),
                  label: const Text('再试一次'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      0,
                      ListeningMeaningLayout.actionHeight,
                    ),
                    padding: EdgeInsets.zero,
                    textStyle: textTheme.fs5Semibold,
                  ),
                ),
              ),
              const SizedBox(width: ListeningMeaningLayout.columnGap),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('next-dictation-word'),
                  onPressed: _isDealing ? null : _goToNextWord,
                  icon: const Icon(AppGlyph.nextQuestion, size: AppIcon.i16),
                  label: const Text('下一题'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(
                      0,
                      ListeningMeaningLayout.actionHeight,
                    ),
                    padding: EdgeInsets.zero,
                    textStyle: textTheme.fs5Semibold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  ///
  /// 顶层卡片的三段动作合成一层：
  /// 入场时从右下轻轻落定；答完轻抬一下；下一题向左上飞出并淡出。
  /// 底牌保持静止，只有顶牌动画，和 demo 的牌堆逻辑一致。
  Widget _buildAnimatedCard(Widget card) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        _cardInController,
        _cardDoneController,
        _cardDealController,
      ]),
      builder: (context, child) {
        final enter = DictationCardLayout.entranceCurve.transform(
          _cardInController.value,
        );
        final deal = DictationCardLayout.dealCurve.transform(
          _cardDealController.value,
        );
        // sin 半圈天然完成 0 → 负高度 → 0 的轻抬回落，不必再写一段 TweenSequence。
        final lift =
            -DictationCardLayout.doneLiftHeight *
            math.sin(math.pi * _cardDoneController.value);
        final dx =
            -DictationCardLayout.dealOffsetX * deal +
            DictationCardLayout.entranceOffsetX * (1 - enter);
        final dy =
            -DictationCardLayout.dealOffsetY * deal +
            DictationCardLayout.entranceOffsetY * (1 - enter) +
            lift;
        final angle =
            (-DictationCardLayout.dealRotationDegrees * deal +
                DictationCardLayout.entranceRotationDegrees * (1 - enter)) *
            math.pi /
            180;
        final opacity = ((1 - deal) * enter).clamp(0.0, 1.0).toDouble();
        return Transform.translate(
          offset: Offset(dx, dy),
          child: Transform.rotate(
            angle: angle,
            child: Opacity(
              opacity: opacity,
              // 发牌期间顶牌正在离场，不再接受点击；新卡入场后自动恢复。
              child: IgnorePointer(ignoring: _isDealing, child: child),
            ),
          ),
        );
      },
      child: card,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final keyboardPanelColor = QwertyKeyboard.panelColor(context);
    final isWordStage = _stage == _DictationStage.word;
    final hint = _cardHint;
    return Column(
      children: [
        // 中段：四层错落牌堆 + 顶层卡片。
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
                for (final degrees in DictationCardLayout.stackAngles)
                  Positioned.fill(
                    child: Transform.rotate(
                      angle: degrees * math.pi / 180,
                      child: _cardShell(tokens),
                    ),
                  ),
                Positioned.fill(
                  // 顶牌自己播入场 / 轻抬 / 发牌动作，底牌始终静止。
                  child: _buildAnimatedCard(
                    // 白卡整块都是发音热区：点圆点、时间、正文或提示都等于点扬声器。
                    // 用 translucent，让内部按钮仍先拿到点击；它们回调同一个发音方法。
                    GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: widget.onPlayTap,
                      child: Semantics(
                        button: true,
                        label: '播放当前单词发音',
                        child: Container(
                          decoration: BoxDecoration(
                            color: tokens.card,
                            borderRadius: BorderRadius.circular(
                              AppRadius.roundedLg,
                            ),
                            border: Border.all(color: tokens.rowBorder),
                          ),
                          child: Stack(
                            children: [
                              // 左上角：最近对错圆点 + 上次默写时间。
                              Positioned(
                                top: CardHistoryStrip.inset,
                                left: CardHistoryStrip.inset,
                                right: CardHistoryStrip.inset,
                                child: IgnorePointer(
                                  child: _buildHistoryStrip(tokens),
                                ),
                              ),
                              // 正文 + 卡内底部提示。
                              Positioned.fill(
                                child: Column(
                                  children: [
                                    Expanded(
                                      child: LayoutBuilder(
                                        builder: (context, constraints) {
                                          final reserved = hint.text == null
                                              ? 0.0
                                              : DictationCardLayout.hintHeight;
                                          final minHeight = math.max(
                                            0.0,
                                            constraints.maxHeight -
                                                DictationCardLayout
                                                    .contentTopInset -
                                                AppSpace.p3 -
                                                reserved,
                                          );
                                          return SingleChildScrollView(
                                            padding: EdgeInsets.fromLTRB(
                                              AppSpace.p3,
                                              DictationCardLayout
                                                  .contentTopInset,
                                              AppSpace.p3,
                                              hint.text == null
                                                  ? AppSpace.p3
                                                  : AppSpace.p0,
                                            ),
                                            child: ConstrainedBox(
                                              constraints: BoxConstraints(
                                                minHeight: minHeight,
                                              ),
                                              // 阶段切换时只淡入淡出正文，白卡与提示不参与，
                                              // 和听音辨义的 QuestionContentTransition 一致。
                                              child: QuestionContentTransition(
                                                contentKey: isWordStage
                                                    ? 'dictation-word'
                                                    : 'dictation-meaning',
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.center,
                                                  children: isWordStage
                                                      ? _buildWordStage(
                                                          textTheme,
                                                        )
                                                      : _buildMeaningStage(
                                                          textTheme,
                                                        ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    _buildCardHint(hint, textTheme),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // 拼写阶段是键盘；含义阶段换成听音辨义同款四选一或完成态按钮。
        if (isWordStage)
          AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: isDark
                  ? Brightness.light
                  : Brightness.dark,
              systemNavigationBarColor: keyboardPanelColor,
              systemNavigationBarDividerColor: keyboardPanelColor,
              systemNavigationBarIconBrightness: isDark
                  ? Brightness.light
                  : Brightness.dark,
              systemNavigationBarContrastEnforced: false,
            ),
            child: ColoredBox(
              color: keyboardPanelColor,
              child: SafeArea(
                top: false,
                left: false,
                right: false,
                // 真机手势导航可能上报 0 的安全区高度，保底留一段距离，
                // 免得键盘最后一排紧贴屏幕底边；模拟器已有的安全区不受影响。
                minimum: const EdgeInsets.only(bottom: AppSpace.p3),
                child: QwertyKeyboard(
                  edgeToEdge: true,
                  enabled: !_inputLocked,
                  onLetterTap: _onLetter,
                  onDeleteTap: _onDelete,
                ),
              ),
            ),
          )
        else
          // 底部安全区交给页面背景色自然形成：候选区和按钮都不再额外留底边距。
          SafeArea(
            top: false,
            left: false,
            right: false,
            // 同键盘段：保底底部留白，候选区不会贴死屏幕底边。
            minimum: const EdgeInsets.only(bottom: AppSpace.p3),
            child: _isCurrentWordComplete
                ? _buildNextQuestionButton(textTheme)
                : ChoiceOptionGrid(
                    options: _options,
                    questionKey: (widget.word.id, _meaningIndex),
                    keyPrefix: 'dictation-option',
                    wrong: _wrongOptions,
                    correct: _correctOptions,
                    enabled: !_answerLocked,
                    bottomInset: AppSpace.p0,
                    onTap: _pickOption,
                  ),
          ),
      ],
    );
  }
}
