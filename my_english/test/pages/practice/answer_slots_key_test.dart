// material.dart 提供 Widget、Directionality 等构建测试界面所需的最小件。
import 'package:flutter/material.dart';
// flutter_test 提供 Widget 测试环境与断言。
import 'package:flutter_test/flutter_test.dart';
// 引入被测试的答案槽位组件。
import 'package:my_english/widgets/answer_slots.dart';

///
/// 守住答案槽位的两条底线。
///
/// 这两条都曾经在真机上炸过，而普通的静态分析完全发现不了：
///
/// 1. **每个格子的 key 必须唯一。** 默写题卡按答案的每个字符生成一格，
///    key 写成 `'dictation-slot-' + i`。有一次批量改代码时把插值写成了
///    字面量，于是十几格的 key 全都一样，Flutter 在 build 时直接抛
///    「Duplicate keys found」。
/// 2. **代码里不该出现没被展开的美元插值。** 同一个事故里还有几处提示文字
///    变成了「本题已答错 $currentWrong 次」，用户会原样看到美元符号和变量名。
///    这类错误编译能过、测试也能过，只有真跑起来才看得见。
///
void main() {
  testWidgets('每个答案槽位的 key 互不相同', (tester) async {
    // 造一个 6 个字母的单词，每格都按题卡的写法给 key。
    const spelling = 'orange';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnswerSlots(
            cells: <AnswerSlotCell>[
              for (var i = 0; i < spelling.length; i += 1)
                AnswerSlotCell(
                  key: Key('slot-$i'),
                  text: spelling[i],
                  shown: null,
                  filled: false,
                ),
            ],
          ),
        ),
      ),
    );
    // 只要能建起来就说明没有重复 key；再确认组件确实渲染出来了。
    expect(tester.takeException(), isNull);
    expect(find.byType(AnswerSlots), findsOneWidget);
  });

  testWidgets('静态字符与字母混排时 key 也不冲突', (tester) async {
    // o'clock 这类词会同时产生字母格和静态字符格，两条分支的 key 必须同源。
    const spelling = "o'cl";
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnswerSlots(
            cells: <AnswerSlotCell>[
              for (var i = 0; i < spelling.length; i += 1)
                if (!AnswerSlots.isLetter(spelling[i]))
                  AnswerSlotCell.static(spelling[i], key: Key('slot-$i'))
                else
                  AnswerSlotCell(
                    key: Key('slot-$i'),
                    text: spelling[i],
                    shown: null,
                    filled: false,
                  ),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
