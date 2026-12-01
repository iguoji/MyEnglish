#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
把一份 version=3 的完整备份，整理成「当前这版 App 能一次导入成功」的备份。

用法：
    python3 tools/convert_backup_for_import.py 原备份.json 输出.json

生活化解释：
    原备份是旧版 App 导出的十一张表，里面有 100 多局历史会话、3 万多道小题、
    以及每一局开打时的词库快照，一共 38 MB。
    可现在这版 App（死记硬背）启动后只有「默写 / 朗读」一个练习页，
    它真正会读的只有三样东西：单词、释义、偏好设置。
    其余八张表既没人看，又占了 95% 的体积——整包塞进手机内存去解析，
    既慢又容易在中途被系统杀掉。
    所以这个脚本做的事就是：把词库和偏好挑出来重新誊一份，
    历史会话那几摞纸留在原备份里，不进新文件。

为什么不是「原样再存一遍」：
    原备份本身能通过数据库层的校验，但它要经过「读文件 → 解析 JSON →
    跨原生通道传 38 MB 对象」这一整条路，手机很容易在中间卡住。
    整理后约 1 MB，导入是一条直线，几秒内完成。

设计依据：
    `my_english/android/app/src/main/kotlin/com/example/my_english/`
    下的 `StudySchema.kt`（建表与列白名单）、`WordsDatabase.kt`（导入校验）、
    `StudyRepository.kt`（业务校验）。

转换后仍然是一份 JSON 文件，由 App 的「导入数据」入口整库替换写入。
"""

from __future__ import annotations

import json
import sys
from datetime import datetime
from typing import Any

# --------------------------------------------------------------------------
# 新版十一张表，以及每张表允许出现的列
# 与 StudySchema.kt 的 tables / 各表字段一一对应；多一个列都会被导入拒绝。
# --------------------------------------------------------------------------

TABLE_COLUMNS: dict[str, list[str]] = {
    "settings": ["id", "key", "value", "type", "created_at", "updated_at", "deleted_at"],
    "words": ["id", "spelling", "difficulty", "confusions", "syllables", "reviewed_at",
              "created_at", "updated_at", "deleted_at"],
    "word_meanings": ["id", "word_id", "pos", "sub_pos", "definition", "confusions", "sort",
                      "created_at", "updated_at", "deleted_at"],
    "plans": ["id", "date", "created_at", "updated_at", "deleted_at"],
    "plan_words": ["id", "plan_id", "word_id", "word_type", "created_at", "updated_at", "deleted_at"],
    "sessions": ["id", "module", "date", "kind", "status", "requires_answer", "settlement_status",
                 "plan_id", "current_main_question_id", "elapsed_seconds", "answer_seconds",
                 "created_at", "updated_at", "deleted_at"],
    "session_main_questions": ["id", "session_id", "question_no", "phase", "retry_count",
                               "current_sub_question_id", "created_at", "updated_at", "deleted_at"],
    "session_sub_questions": ["id", "main_question_id", "question_no", "question_type",
                              "content_type", "answer_type", "used_seconds", "content", "answers",
                              "distractors", "options", "created_at", "updated_at", "deleted_at"],
    "session_question_details": ["id", "sub_question_id", "word_id", "meaning_id",
                                 "created_at", "updated_at", "deleted_at"],
    "session_question_answers": ["id", "sub_question_id", "attempt_no", "answer", "is_correct",
                                 "created_at", "updated_at", "deleted_at"],
    "session_word_settlements": ["id", "apply_status", "session_id", "word_id", "date", "is_correct",
                                 "difficulty_before", "difficulty_after", "suggested_adjustment",
                                 "adjustment", "operation", "created_at", "updated_at", "deleted_at"],
}

# 导入时会被还原成数组的列（其余一律是文本/数字）。
ARRAY_COLUMNS: dict[str, set[str]] = {
    "words": {"confusions", "syllables"},
    "word_meanings": {"confusions"},
    "session_sub_questions": {"content", "answers", "distractors", "options"},
    "session_question_answers": {"answer"},
}

# 需要搬过来的偏好键。
# 前八个是朗读与显示相关的老设置；streakToEasier 是这一版新增的「连对几次降难度」。
# 以 session. 开头的快照/播放进度一律不搬：那些属于旧版的复习模块，新程序不读。
SETTING_KEYS = [
    "accent", "theme", "definitionSeparator", "dailyGoal",
    "listeningRepeat", "listeningInterval", "listeningLoop", "listeningRevealAll",
    "streakToEasier",
]

SETTING_TYPES = {"string", "int", "double", "bool", "json"}

# 只保留词库的表，其余八张表输出空表。
KEPT_TABLES = {"settings", "words", "word_meanings"}


# --------------------------------------------------------------------------
# 工具函数
# --------------------------------------------------------------------------

def clean_text(value: Any) -> str:
    """把任意值收敛成去掉首尾空白的字符串。"""
    return "" if value is None else str(value).strip()


def as_millis(value: Any, fallback: int | None) -> int | None:
    """
    把一个时间值收敛成毫秒整数。

    新版的四列时间一律是整数毫秒；JSON 里如果混进了小数或字符串，
    直接当作「没有这个时间」，而不是硬转出一串看不懂的数字。
    """
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return fallback
    if float(value) != int(value):
        return fallback
    return int(value)


def string_list(raw: Any) -> list[str]:
    """
    把混淆词 / 音节这类列收敛成文本数组。

    这两列会原样保留顺序和重复项（音节列表里重复的片段有语音意义），
    所以只做类型收敛，不去重。
    """
    if not isinstance(raw, list):
        return []
    return [str(item) for item in raw if isinstance(item, (str, int, float))]


def take_rows(raw: Any, label: str, report: dict[str, Any]) -> list[dict[str, Any]]:
    """
    取出一张表的行，顺便丢掉不是对象的行和编号重复的行。

    编号必须是正整数：数据库那一列的 CHECK 不接受 0 和负数，
    导入时也会逐行核对，坏行留着只会让整包导入失败。
    """
    if not isinstance(raw, list):
        report["warnings"].append(f"原备份缺少 {label} 数组，按空表处理")
        return []
    rows: list[dict[str, Any]] = []
    seen: set[int] = set()
    for row in raw:
        if not isinstance(row, dict):
            report["dropped"][label] += 1
            continue
        raw_id = row.get("id")
        if isinstance(raw_id, bool) or not isinstance(raw_id, int) or raw_id <= 0:
            report["dropped"][label] += 1
            continue
        if raw_id in seen:
            report["dropped"][label] += 1
            continue
        seen.add(raw_id)
        rows.append(row)
    return rows


def to_row(table: str, row: dict[str, Any]) -> dict[str, Any]:
    """
    按目标表的列白名单过滤一行。

    导入会拒绝任何未知列，所以这里主动剔除旧备份多出来的字段，
    而不是等 App 报错。
    """
    allowed = set(TABLE_COLUMNS[table])
    return {key: value for key, value in row.items() if key in allowed}


# --------------------------------------------------------------------------
# 主流程
# --------------------------------------------------------------------------

def convert(source: dict[str, Any]) -> tuple[dict[str, Any], dict[str, Any]]:
    """把完整备份整理成词库备份；同时返回一份供人工核对的报告。"""
    version = source.get("version")
    if version != 3:
        raise ValueError(f"只处理 version=3 的备份，当前是 {version!r}")

    report: dict[str, Any] = {
        "dropped": {
            "words": 0,
            "word_meanings": 0,
            "settings": 0,
        },
        "warnings": [],
    }
    now = int(datetime.now().timestamp() * 1000)

    # ---- 单词表 ----------------------------------------------------------
    words: list[dict[str, Any]] = []
    for word in take_rows(source.get("words"), "words", report):
        spelling = clean_text(word.get("spelling"))
        # 拼写为空的行数据库不收，留着只会让整次导入回滚。
        if not spelling:
            report["dropped"]["words"] += 1
            continue
        created = as_millis(word.get("created_at"), now) or now
        difficulty = word.get("difficulty")
        if isinstance(difficulty, bool) or not isinstance(difficulty, int) or difficulty < 0:
            difficulty = 0
        words.append(to_row("words", {
            "id": word["id"],
            "spelling": spelling,
            "difficulty": difficulty,
            "confusions": string_list(word.get("confusions")),
            "syllables": string_list(word.get("syllables")),
            "reviewed_at": as_millis(word.get("reviewed_at"), None),
            "created_at": created,
            "updated_at": as_millis(word.get("updated_at"), created) or created,
            "deleted_at": as_millis(word.get("deleted_at"), None),
        }))

    # ---- 释义表 ----------------------------------------------------------
    word_ids = {word["id"] for word in words}
    meanings: list[dict[str, Any]] = []
    for meaning in take_rows(source.get("word_meanings"), "word_meanings", report):
        definition = clean_text(meaning.get("definition"))
        # 指向已丢掉的单词、或正文为空，都留不住。
        if not definition or meaning.get("word_id") not in word_ids:
            report["dropped"]["word_meanings"] += 1
            continue
        created = as_millis(meaning.get("created_at"), now) or now
        pos = clean_text(meaning.get("pos"))
        sub_pos = clean_text(meaning.get("sub_pos"))
        sort = meaning.get("sort")
        if isinstance(sort, bool) or not isinstance(sort, int):
            sort = 0
        meanings.append(to_row("word_meanings", {
            "id": meaning["id"],
            "word_id": meaning["word_id"],
            # 空词性存成空值：页面把空值显示成「*」，写空串会绕过这层判断。
            "pos": pos or None,
            "sub_pos": sub_pos or None,
            "definition": definition,
            "confusions": string_list(meaning.get("confusions")),
            "sort": sort,
            "created_at": created,
            "updated_at": as_millis(meaning.get("updated_at"), created) or created,
            "deleted_at": as_millis(meaning.get("deleted_at"), None),
        }))

    # ---- 设置表 ----------------------------------------------------------
    # 只搬白名单里的偏好键；同一个键出现多次时以最后一条为准（导入会按唯一索引拒绝重复）。
    raw_settings: dict[str, dict[str, Any]] = {}
    for row in take_rows(source.get("settings"), "settings", report):
        key = clean_text(row.get("key"))
        if key in SETTING_KEYS:
            raw_settings[key] = row
    settings: list[dict[str, Any]] = []
    next_id = 1
    for key in SETTING_KEYS:
        row = raw_settings.get(key)
        if row is None:
            report["warnings"].append(f"设置 {key} 不存在，App 将使用默认值")
            continue
        value = row.get("value")
        kind = row.get("type")
        if not isinstance(value, str) or kind not in SETTING_TYPES:
            report["dropped"]["settings"] += 1
            continue
        if kind == "json":
            try:
                json.loads(value)
            except ValueError:
                report["dropped"]["settings"] += 1
                continue
        created = as_millis(row.get("created_at"), now) or now
        # 设置表的编号只是主键，重新从 1 排一遍，避免搬过来的空号看着奇怪。
        settings.append({
            "id": next_id,
            "key": key,
            "value": value,
            "type": kind,
            "created_at": created,
            "updated_at": as_millis(row.get("updated_at"), created) or created,
            "deleted_at": None,
        })
        next_id += 1

    # ---- 组装 ------------------------------------------------------------
    result: dict[str, Any] = {"version": 3, "time_unit": "milliseconds"}
    for table in TABLE_COLUMNS:
        result[table] = []
    result["settings"] = settings
    result["words"] = words
    result["word_meanings"] = meanings

    report["kept"] = {
        "settings": len(settings),
        "words": len(words),
        "word_meanings": len(meanings),
    }
    report["emptied"] = {
        table: len(source.get(table) or [])
        for table in TABLE_COLUMNS
        if table not in KEPT_TABLES
    }
    return result, report


def validate(payload: dict[str, Any]) -> None:
    """按导入校验的口径自检一遍，宁可脚本报错，也不要 App 导入到一半失败。"""
    assert payload["version"] == 3
    assert payload["time_unit"] == "milliseconds"
    for table, columns in TABLE_COLUMNS.items():
        rows = payload.get(table)
        assert isinstance(rows, list), f"{table} 必须是数组"
        allowed = set(columns)
        seen: set[int] = set()
        for row in rows:
            assert isinstance(row, dict), f"{table} 里有非对象行"
            unknown = set(row) - allowed
            assert not unknown, f"{table} 第 {row.get('id')} 行含未知字段 {sorted(unknown)}"
            raw_id = row.get("id")
            assert isinstance(raw_id, int) and not isinstance(raw_id, bool) and raw_id > 0
            assert raw_id not in seen, f"{table} 编号重复：{raw_id}"
            seen.add(raw_id)
            for column in ARRAY_COLUMNS.get(table, set()):
                value = row.get(column)
                if value is not None:
                    assert isinstance(value, list) and all(isinstance(x, str) for x in value)
            if table in ("settings", "words", "word_meanings"):
                for column in ("created_at", "updated_at", "deleted_at", "reviewed_at"):
                    if column in allowed and row.get(column) is not None:
                        assert isinstance(row[column], int) and not isinstance(row[column], bool)
    words = {row["id"] for row in payload["words"]}
    for row in payload["words"]:
        assert row["spelling"].strip(), "单词拼写不能为空"
        assert row["difficulty"] >= 0, "难度不能为负"
    for row in payload["word_meanings"]:
        assert row["definition"].strip(), "释义正文不能为空"
        assert row["word_id"] in words, "释义指向了不存在的单词"
    keys = [row["key"] for row in payload["settings"]]
    assert len(keys) == len(set(keys)), "设置键重复"
    for row in payload["settings"]:
        if row["type"] == "json":
            json.loads(row["value"])


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__)
        return 2
    source_path, target_path = argv[1], argv[2]
    with open(source_path, encoding="utf-8") as handle:
        source = json.load(handle)
    payload, report = convert(source)
    validate(payload)
    with open(target_path, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False, indent=1)
        handle.write("\n")

    print("=== 整理完成 ===")
    print(f"输出：{target_path}")
    print("保留：", ", ".join(f"{k} {v} 行" for k, v in report["kept"].items()))
    print("清空：", ", ".join(f"{k} {v} 行" for k, v in report["emptied"].items()))
    dropped = {k: v for k, v in report["dropped"].items() if v}
    print("丢弃：", dropped or "无")
    for warning in report["warnings"]:
        print("提示：", warning)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
