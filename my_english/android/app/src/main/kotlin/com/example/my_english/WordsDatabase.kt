package com.example.my_english

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import java.math.BigDecimal
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener

/**
 * 单词、设置和备份的本地入口。
 *
 * 3.0 之后应用只剩练习页：单词、释义、设置三张表就是全部数据。
 * 原来的计划、会话、题目、答案、结算整条链路已经随旧界面一起下线。
 */
class WordsDatabase(context: Context, dbName: String = DATABASE_NAME) :
    SQLiteOpenHelper(context, dbName, null, 1) {
    companion object {
        private const val DATABASE_NAME = "my_english_v3.db"
        private const val MAX_DART_TIMESTAMP = 8640000000000000L
        private val practiceKeys = listOf(
            "practiceStats", "practiceReadingIndex", "practiceReadingWordId", "practiceTempWord",
            "practiceTodayDictated", "practiceModuleTime", "practiceTodayOutcome",
        )

        /** 业务表清单：备份导入导出都按这个顺序走。 */
        val tables = listOf("settings", "words", "word_meanings")

        /** 这些列在库里存的是 JSON 文本，导出时还原成数组。 */
        val arrayColumns = mapOf(
            "words" to setOf("confusions", "syllables"),
            "word_meanings" to setOf("confusions"),
        )
    }

    override fun onCreate(db: SQLiteDatabase) = createSchema(db)

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        error("没有从结构 " + oldVersion + " 升级到 " + newVersion + " 的规则")
    }

    /** 建表：三张业务表 + 各自的唯一约束与索引。 */
    private fun createSchema(db: SQLiteDatabase) {
        val common = "created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER NULL"
        val definitions = linkedMapOf(
            "settings" to """
                key          TEXT NOT NULL,
                value        TEXT NOT NULL,
                type         TEXT NOT NULL CHECK(type IN ('string','int','double','bool','json'))
            """,
            "words" to """
                spelling     TEXT    NOT NULL CHECK(length(trim(spelling)) > 0),
                difficulty   INTEGER NOT NULL DEFAULT 0 CHECK(difficulty >= 0),
                confusions   TEXT    NOT NULL DEFAULT '[]',
                syllables    TEXT    NOT NULL DEFAULT '[]',
                reviewed_at  INTEGER NULL
            """,
            "word_meanings" to """
                word_id      INTEGER NOT NULL REFERENCES words(id),
                pos          TEXT    NULL,
                sub_pos      TEXT    NULL,
                definition   TEXT    NOT NULL CHECK(length(trim(definition)) > 0),
                confusions   TEXT    NOT NULL DEFAULT '[]',
                sort         INTEGER NOT NULL DEFAULT 0
            """,
        )
        for ((table, fields) in definitions) {
            db.execSQL("CREATE TABLE " + table + " (id INTEGER PRIMARY KEY AUTOINCREMENT, " + fields.trim() + ", " + common + ")")
        }
        // 唯一约束与索引都只针对有效记录；软删除后允许重新使用同一个设置名。
        db.execSQL("CREATE UNIQUE INDEX settings_key ON settings(key) WHERE deleted_at IS NULL")
        db.execSQL("CREATE INDEX words_spelling ON words(spelling COLLATE NOCASE,id) WHERE deleted_at IS NULL")
        db.execSQL("CREATE INDEX words_difficulty ON words(difficulty DESC,reviewed_at DESC,id) WHERE deleted_at IS NULL")
        db.execSQL("CREATE INDEX words_reviewed ON words(reviewed_at ASC,difficulty ASC,id) WHERE deleted_at IS NULL")
        db.execSQL("CREATE INDEX word_meanings_order ON word_meanings(word_id,sort DESC,id) WHERE deleted_at IS NULL")
        db.execSQL("CREATE INDEX word_meanings_definition ON word_meanings(definition,word_id) WHERE deleted_at IS NULL")
    }

    override fun onConfigure(db: SQLiteDatabase) = db.setForeignKeyConstraintsEnabled(true)

    /** 共用事务：一组写入全部成功才保存；嵌套业务复用外层事务。 */
    internal fun <T> transaction(action: () -> T): T {
        val db = writableDatabase
        val owns = !db.inTransaction()
        if (owns) db.beginTransaction()
        try {
            val result = action()
            if (owns) db.setTransactionSuccessful()
            return result
        } finally {
            if (owns) db.endTransaction()
        }
    }

    internal fun rows(sql: String, args: List<Any?> = emptyList()): List<Map<String, Any?>> =
        readableDatabase.rawQuery(sql, args.map { it?.toString().orEmpty() }.toTypedArray()).use { cursor ->
            val result = mutableListOf<Map<String, Any?>>()
            while (cursor.moveToNext()) {
                val row = linkedMapOf<String, Any?>()
                for (i in 0 until cursor.columnCount) {
                    row[cursor.getColumnName(i)] = when (cursor.getType(i)) {
                        Cursor.FIELD_TYPE_NULL -> null
                        Cursor.FIELD_TYPE_INTEGER -> cursor.getLong(i)
                        Cursor.FIELD_TYPE_FLOAT -> cursor.getDouble(i)
                        else -> cursor.getString(i)
                    }
                }
                result.add(row)
            }
            result
        }

    internal fun insert(table: String, fields: Map<String, Any?>): Long {
        val now = System.currentTimeMillis()
        return writableDatabase.insertOrThrow(table, null, values(
            mapOf("created_at" to now, "updated_at" to now) + fields,
        ))
    }

    internal fun update(table: String, id: Long, fields: Map<String, Any?>): Int =
        writableDatabase.update(table, values(fields + ("updated_at" to System.currentTimeMillis())), "id=?", arrayOf(id.toString()))

    private fun values(fields: Map<String, Any?>): ContentValues = ContentValues().apply {
        for ((key, value) in fields) when (value) {
            null -> putNull(key)
            is Boolean -> put(key, if (value) 1 else 0)
            is Int -> put(key, value)
            is Long -> put(key, value)
            is Number -> put(key, value.toDouble())
            is List<*>, is Map<*, *> -> put(key, encode(value))
            else -> put(key, value.toString())
        }
    }

    /** 一次读出全部偏好设置。 */
    fun getSettings(): Map<String, Any?> = rows(
        "SELECT key,value,type FROM settings WHERE deleted_at IS NULL ORDER BY key",
    ).associate { it["key"].toString() to mapOf("value" to it["value"], "type" to it["type"]) }

    /** 练习页只读取自己的小份快照，不搬运其它设置或历史会话。 */
    fun getPracticeSettings(): Map<String, Any?> = rows(
        "SELECT key,value,type FROM settings WHERE deleted_at IS NULL AND key IN (" + marks(practiceKeys.size) + ") ORDER BY key",
        practiceKeys,
    ).associate { it["key"].toString() to mapOf("value" to it["value"], "type" to it["type"]) }

    fun setSetting(key: String, value: String, type: String) {
        require(key.isNotBlank()) { "无效的偏好设置名称" }
        if (type == "json") decode(value)
        putSetting(key, value, type)
    }

    internal fun putSetting(key: String, value: String, type: String = "json") {
        require(type in setOf("string", "int", "double", "bool", "json")) { "未知设置类型：" + type }
        val old = rows("SELECT id,value,type FROM settings WHERE key=? AND deleted_at IS NULL", listOf(key)).firstOrNull()
        if (old != null && old["value"] == value && old["type"] == type) return
        if (old == null) insert("settings", mapOf("key" to key, "value" to value, "type" to type))
        else update("settings", old.long("id"), mapOf("value" to value, "type" to type))
    }

    /** 重置全部偏好设置。 */
    fun clearSettings() = transaction {
        val now = System.currentTimeMillis()
        writableDatabase.execSQL(
            "UPDATE settings SET deleted_at=?,updated_at=? WHERE deleted_at IS NULL",
            arrayOf(now, now),
        )
    }

    fun getAllWords(): List<Map<String, Any?>> = readWords(rows("SELECT * FROM words WHERE deleted_at IS NULL ORDER BY id"))

    fun getWordsByIds(ids: List<Long>): List<Map<String, Any?>> = ids.distinct().chunked(800).flatMap { batch ->
        readWords(rows("SELECT * FROM words WHERE deleted_at IS NULL AND id IN (" + marks(batch.size) + ") ORDER BY id", batch))
    }

    private fun readWords(source: List<Map<String, Any?>>): List<Map<String, Any?>> {
        if (source.isEmpty()) return emptyList()
        val meanings = source.map { it.long("id") }.chunked(800).flatMap { ids -> rows(
            "SELECT * FROM word_meanings WHERE deleted_at IS NULL AND word_id IN (" + marks(ids.size) + ") ORDER BY sort DESC,id", ids,
        ) }.groupBy { it.long("word_id") }
        return source.map { row -> row + mapOf(
            "confusions" to strings(row["confusions"]),
            "syllables" to textArray(row["syllables"]),
            "meanings" to (meanings[row.long("id")] ?: emptyList()).map { it + ("confusions" to strings(it["confusions"])) },
        ) }
    }

    fun createWord(payload: Map<*, *>): Long = transaction {
        val createdAt = (payload["created_at"] as? Number)?.toLong() ?: System.currentTimeMillis()
        val id = insert("words", wordFields(payload) + ("created_at" to createdAt))
        writeMeanings(id, payload["meanings"])
        id
    }

    fun updateWord(payload: Map<*, *>) = transaction {
        val id = (payload["id"] as? Number)?.toLong() ?: error("更新单词缺少编号")
        require(rows("SELECT id FROM words WHERE id=? AND deleted_at IS NULL", listOf(id)).isNotEmpty()) { "单词已不存在" }
        update("words", id, wordFields(payload))
        val now = System.currentTimeMillis()
        writableDatabase.execSQL("UPDATE word_meanings SET deleted_at=?,updated_at=? WHERE word_id=? AND deleted_at IS NULL", arrayOf(now, now, id))
        writeMeanings(id, payload["meanings"])
    }

    /**
     * 只改难度与复习时间，不碰释义。
     *
     * 练习页每次结算只需要动这两个字段。走整词更新会把该词的释义全部软删除
     * 再重新插入一遍——既慢，又会让含义主键全部变号。这里单独留一条窄通道。
     */
    fun updateWordProgress(id: Long, difficulty: Long, reviewedAt: Long?): Int {
        require(difficulty >= 0) { "难度不能小于零" }
        reviewedAt?.let { timestamp(it, "reviewed_at") }
        val changed = writableDatabase.update(
            "words", values(mapOf("difficulty" to difficulty, "reviewed_at" to reviewedAt,
                "updated_at" to System.currentTimeMillis())),
            "id=? AND deleted_at IS NULL", arrayOf(id.toString()),
        )
        require(changed == 1) { "单词已不存在，无法保存练习结果" }
        return changed
    }

    /**
     * 一次默写只提交一次事务：难度、历史、今日名单与正误同时成功或同时撤回。
     * a 保存该词最近一次提交的身份；网络/通道回复丢失后重试不会再次记账。
     */
    fun settleDictation(payload: Map<*, *>): Map<String, Any?> = transaction {
        val id = integer(payload["id"], "id", minimum = 1)
        val correct = payload["correct"] as? Boolean ?: error("correct 必须是布尔值")
        val threshold = integer(payload["threshold"], "threshold", minimum = 1)
        val reviewedAt = timestamp(payload["reviewed_at"], "reviewed_at")
        val date = calendarDate(payload["date"], "date")
        val attemptId = payload["attempt_id"] as? String ?: error("attempt_id 必须是文本")
        require(attemptId.isNotBlank()) { "attempt_id 不能为空" }
        val word = rows("SELECT * FROM words WHERE id=? AND deleted_at IS NULL", listOf(id))
            .singleOrNull() ?: error("单词已不存在，无法结算")
        val settings = getPracticeSettings()
        fun text(key: String): String? = (settings[key] as? Map<*, *>)?.get("value") as? String
        val stats = parsePracticeStats(text("practiceStats"))
        val old = stats[id.toString()] ?: linkedMapOf("c" to 0L, "w" to 0L, "r" to null, "h" to "", "s" to 0L)
        if (old["a"] == attemptId) {
            return@transaction mapOf("word" to readWords(listOf(word)).single(), "settings" to settings)
        }
        // 先解析全部将要改写的值；任何损坏都在第一条写入前报告。
        val (savedDate, savedIds) = parseTodayDictated(text("practiceTodayDictated"))
        val savedOutcome = parseTodayOutcome(text("practiceTodayOutcome"))
        val todayIds = if (savedDate == date) savedIds else linkedSetOf()
        val todayCorrect = if (savedOutcome["date"] == date) savedOutcome["correct"] as Long else 0L
        val todayWrong = if (savedOutcome["date"] == date) savedOutcome["wrong"] as Long else 0L
        val streak = if (correct) Math.addExact(old["s"] as Long, 1L) else 0L
        val difficultyBefore = integer(word["difficulty"], "单词难度", minimum = 0)
        val difficulty = if (!correct) Math.addExact(difficultyBefore, 1L)
            else if (streak >= threshold && difficultyBefore > 0) difficultyBefore - 1 else difficultyBefore
        val nextCorrect = Math.addExact(old["c"] as Long, if (correct) 1L else 0L)
        val nextWrong = Math.addExact(old["w"] as Long, if (correct) 0L else 1L)
        val outcome = mapOf("date" to date,
            "correct" to Math.addExact(todayCorrect, if (correct) 1L else 0L),
            "wrong" to Math.addExact(todayWrong, if (correct) 0L else 1L))
        stats[id.toString()] = old.toMutableMap().apply {
            put("c", nextCorrect); put("w", nextWrong); put("r", reviewedAt)
            put("h", ((old["h"] as String) + if (correct) "1" else "0").takeLast(100))
            put("s", streak); put("a", attemptId)
        }
        val liveIds = rows("SELECT id FROM words WHERE deleted_at IS NULL").map { it.long("id").toString() }.toHashSet()
        stats.keys.retainAll(liveIds)
        todayIds.add(id)
        updateWordProgress(id, difficulty, reviewedAt)
        putSetting("practiceStats", encode(stats), "string")
        putSetting("practiceTodayDictated", date + "|" + todayIds.joinToString(","), "string")
        putSetting("practiceTodayOutcome", encode(outcome), "string")
        mapOf("word" to getWordsByIds(listOf(id)).single(), "settings" to getPracticeSettings())
    }

    private fun wordFields(payload: Map<*, *>): Map<String, Any?> {
        val spelling = payload["spelling"]?.toString()?.trim().orEmpty()
        require(spelling.isNotEmpty()) { "单词拼写不能为空" }
        val difficulty = (payload["difficulty"] as? Number)?.toLong() ?: 0L
        require(difficulty >= 0) { "难度不能小于零" }
        return mapOf("spelling" to spelling, "difficulty" to difficulty,
            "confusions" to strings(payload["confusions"]), "syllables" to textArray(payload["syllables"]),
            "reviewed_at" to (payload["reviewed_at"] as? Number)?.toLong())
    }

    private fun writeMeanings(wordId: Long, raw: Any?) {
        val meanings = raw as? List<*> ?: emptyList<Any?>()
        for ((index, value) in meanings.withIndex()) {
            val row = value as? Map<*, *> ?: error("第 " + (index + 1) + " 条含义格式不正确")
            val definition = row["definition"]?.toString()?.trim().orEmpty()
            require(definition.isNotEmpty()) { "含义不能为空" }
            insert("word_meanings", mapOf(
                "word_id" to wordId, "pos" to row["pos"]?.toString()?.trim()?.takeIf { it.isNotEmpty() && it != "*" },
                "sub_pos" to row["sub_pos"]?.toString()?.trim()?.takeIf { it.isNotEmpty() },
                "definition" to definition, "confusions" to strings(row["confusions"]), "sort" to meanings.size - index,
            ))
        }
    }

    fun deleteWord(id: Long) = transaction {
        val now = System.currentTimeMillis()
        update("words", id, mapOf("deleted_at" to now))
        writableDatabase.execSQL("UPDATE word_meanings SET deleted_at=?,updated_at=? WHERE word_id=? AND deleted_at IS NULL", arrayOf(now, now, id))
    }

    fun saveWordSyllables(id: Long, raw: Any?) { update("words", id, mapOf("syllables" to textArray(raw))) }

    /** 完整备份：三张表、原始编号和毫秒时间；包含软删除行以保留历史关联。 */
    fun exportData(): Map<String, Any?> = transaction {
        linkedMapOf<String, Any?>("version" to 3, "time_unit" to "milliseconds").apply {
            for (table in tables) put(table, rows("SELECT * FROM " + table + " ORDER BY id").map { row ->
                row.mapValues { (column, value) ->
                    if (column in (arrayColumns[table] ?: emptySet()) && value != null) decode(value.toString()) else value
                }
            })
        }
    }

    /**
     * 导入先校验整份结构，再在一个事务内替换。
     * 任何字段或外键有问题都整体回滚，绝不悄悄跳过坏行后报告成功。
     */
    fun importData(data: Map<*, *>) {
        require(integer(data["version"], "version") == 3L) { "请导入新版格式（version=3），旧备份需要先转换" }
        require(data["time_unit"] == null || data["time_unit"] == "milliseconds") { "时间单位必须为 milliseconds" }
        val prepared = linkedMapOf<String, List<Map<String, Any?>>>()
        for (table in tables) {
            val source = data[table] as? List<*> ?: error("备份缺少 " + table + " 数组")
            val columns = rows("PRAGMA table_info(" + table + ")").map { it["name"].toString() }.toSet()
            val ids = hashSetOf<Long>()
            prepared[table] = source.mapIndexed { index, value ->
                val label = table + " 第 " + (index + 1) + " 行"
                val row = value as? Map<*, *> ?: error(table + " 第 " + (index + 1) + " 行不是对象")
                require(row.keys.all { it is String && it in columns }) { label + "含未知字段" }
                val result = row.entries.associate { it.key.toString() to it.value }.toMutableMap()
                val id = integer(result["id"], label + ".id", minimum = 1)
                require(ids.add(id)) { label + "编号重复" }
                result["id"] = id
                for (column in arrayColumns[table] ?: emptySet()) {
                    // 完整恢复保留原顺序和重复元素；音节等列表不能按候选词去重。
                    if (column in result) {
                        val array = result[column]
                        require(array is List<*> && array.all { it is String }) { label + "." + column + " 必须是文本数组" }
                        result[column] = array
                    }
                }
                for (column in listOf("created_at", "updated_at", "deleted_at", "reviewed_at")) {
                    if (column in columns && result[column] != null) result[column] = timestamp(result[column], label + "." + column)
                    if (column == "created_at" || column == "updated_at") {
                        require(column !in result || result[column] != null) { label + "." + column + " 不能为空" }
                    }
                }
                when (table) {
                    "words" -> {
                        nonblankText(result["spelling"], label + ".spelling")
                        if ("difficulty" in result) result["difficulty"] = integer(result["difficulty"], label + ".difficulty", minimum = 0)
                    }
                    "word_meanings" -> {
                        result["word_id"] = integer(result["word_id"], label + ".word_id", minimum = 1)
                        nonblankText(result["definition"], label + ".definition")
                        for (column in listOf("pos", "sub_pos")) require(result[column] == null || result[column] is String) { label + "." + column + " 必须是文本或空值" }
                        if ("sort" in result) result["sort"] = integer(result["sort"], label + ".sort")
                    }
                    "settings" -> {
                        val key = nonblankText(result["key"], label + ".key")
                        val settingValue = result["value"] as? String ?: error(label + ".value 必须是文本")
                        val type = result["type"] as? String ?: error(label + ".type 必须是文本")
                        validateSettingValue(key, settingValue, type)
                    }
                }
                result
            }
        }
        val wordIds = prepared.getValue("words").map { it["id"] as Long }.toHashSet()
        require(prepared.getValue("word_meanings").all { it["word_id"] in wordIds }) { "备份释义指向不存在的单词" }
        val settingKeys = hashSetOf<String>()
        for (setting in prepared.getValue("settings")) {
            if (setting["deleted_at"] == null) require(settingKeys.add(setting["key"] as String)) { "备份存在重复的有效设置名称" }
        }
        transaction {
            writableDatabase.execSQL("PRAGMA defer_foreign_keys = ON")
            for (table in tables.asReversed()) writableDatabase.delete(table, null, null)
            for ((table, source) in prepared) for (row in source) insert(table, row)
            require(rows("PRAGMA foreign_key_check").isEmpty()) { "备份存在无法对应的编号" }
        }
    }

    /** 先收窄为整数，禁止 SQLite 把文本或小数悄悄存进 INTEGER 列。 */
    private fun integer(value: Any?, label: String, minimum: Long = Long.MIN_VALUE, maximum: Long = Long.MAX_VALUE): Long {
        val number = when (value) {
            is Byte, is Short, is Int, is Long -> (value as Number).toLong()
            is Float, is Double -> try { BigDecimal(value.toString()).longValueExact() }
                catch (_: NumberFormatException) { error(label + " 必须是有限整数") }
                catch (_: ArithmeticException) { error(label + " 必须是有效整数") }
            else -> error(label + " 必须是整数")
        }
        require(number in minimum..maximum) { label + " 超出允许范围" }
        return number
    }

    private fun timestamp(value: Any?, label: String): Long =
        integer(value, label, -MAX_DART_TIMESTAMP, MAX_DART_TIMESTAMP)

    private fun nonblankText(value: Any?, label: String): String {
        val text = value as? String ?: error(label + " 必须是文本")
        require(text.isNotBlank()) { label + " 不能为空" }
        return text
    }

    /** 固定四位年、真实公历日期，拒绝 2 月 30 日等自动进位的日期。 */
    private fun calendarDate(value: Any?, label: String): String {
        val text = value as? String ?: error(label + " 必须是日期文本")
        require(Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}").matches(text)) { label + " 必须采用 yyyy-MM-dd" }
        val year = text.substring(0, 4).toInt()
        val month = text.substring(5, 7).toInt()
        val day = text.substring(8, 10).toInt()
        require(year in 1..9999 && month in 1..12) { label + " 日期无效" }
        val leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        val days = listOf(31, if (leap) 29 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
        require(day in 1..days[month - 1]) { label + " 日期无效" }
        return text
    }

    /** 统计损坏必须明确报错，不能把历史当作空表覆盖。兼容尚未保存 s/a 的旧行。 */
    private fun parsePracticeStats(source: String?): MutableMap<String, MutableMap<String, Any?>> {
        if (source == null) return linkedMapOf()
        val decoded = completeJson(source) as? Map<*, *> ?: error("默写历史必须是对象")
        val result = linkedMapOf<String, MutableMap<String, Any?>>()
        for ((key, value) in decoded) {
            val idText = key as? String ?: error("默写历史编号必须是文本")
            val id = idText.toLongOrNull()
            require(id != null && id > 0 && id.toString() == idText) { "默写历史编号无效" }
            val row = value as? Map<*, *> ?: error("单词 " + idText + " 的默写历史必须是对象")
            require(row.keys.all { it is String }) { "默写历史字段名必须是文本" }
            val correct = if ("c" in row) integer(row["c"], "历史正确次数", minimum = 0) else 0L
            val wrong = if ("w" in row) integer(row["w"], "历史错误次数", minimum = 0) else 0L
            val history = if ("h" in row) row["h"] as? String ?: error("默写历史 h 必须是文本") else ""
            require(history.length <= 100 && history.all { it == '0' || it == '1' }) { "默写历史 h 格式不正确" }
            require(correct >= history.count { it == '1' } && wrong >= history.count { it == '0' }) { "默写历史次数与 h 不一致" }
            val trailing = history.takeLastWhile { it == '1' }.length.toLong()
            val streak = if ("s" in row) integer(row["s"], "连续正确次数", minimum = 0) else trailing
            require(streak <= correct && streak >= trailing && ('0' !in history || streak == trailing)) { "连续正确次数与默写历史不一致" }
            val reviewedAt = row["r"]?.let { timestamp(it, "历史复习时间") }
            if ("a" in row) nonblankText(row["a"], "历史 attempt_id")
            result[idText] = row.entries.associate { it.key as String to it.value }.toMutableMap().apply {
                put("c", correct); put("w", wrong); put("r", reviewedAt); put("h", history); put("s", streak)
            }
        }
        return result
    }

    private fun parseTodayDictated(source: String?): Pair<String?, LinkedHashSet<Long>> {
        if (source == null) return null to linkedSetOf()
        val parts = source.split('|')
        require(parts.size == 2) { "今日已默写名单格式不正确" }
        val date = calendarDate(parts[0], "今日已默写日期")
        val ids = linkedSetOf<Long>()
        if (parts[1].isNotEmpty()) for (piece in parts[1].split(',')) {
            val id = piece.toLongOrNull()
            require(id != null && id > 0) { "今日已默写编号无效" }
            ids.add(id)
        }
        return date to ids
    }

    private fun parseTodayOutcome(source: String?): Map<String, Any?> {
        if (source == null) return mapOf("date" to null, "correct" to 0L, "wrong" to 0L)
        val row = completeJson(source) as? Map<*, *> ?: error("今日正误统计必须是对象")
        return mapOf("date" to calendarDate(row["date"], "今日正误日期"),
            "correct" to integer(row["correct"], "今日正确次数", minimum = 0),
            "wrong" to integer(row["wrong"], "今日错误次数", minimum = 0))
    }

    private fun completeJson(source: String): Any? {
        require(source.isNotBlank()) { "JSON 设置不能为空" }
        val parser = JSONTokener(source)
        val value = parser.nextValue()
        require(parser.nextClean() == '\u0000') { "JSON 设置包含多余内容" }
        return unwrap(value)
    }

    private fun validateSettingValue(key: String, value: String, type: String) {
        when (type) {
            "string" -> Unit
            "int" -> require(value.toLongOrNull() != null) { key + " 必须是整数文本" }
            "double" -> require(value.toDoubleOrNull()?.isFinite() == true) { key + " 必须是有限数字文本" }
            "bool" -> require(value in setOf("true", "false", "0", "1")) { key + " 必须是布尔值文本" }
            "json" -> completeJson(value)
            else -> error("未知设置类型：" + type)
        }
        when (key) {
            "practiceStats" -> parsePracticeStats(value)
            "practiceTodayDictated" -> parseTodayDictated(value)
            "practiceTodayOutcome" -> parseTodayOutcome(value)
            "practiceModuleTime" -> {
                val row = completeJson(value) as? Map<*, *> ?: error("练习时长必须是对象")
                calendarDate(row["date"], "练习时长日期")
                for (mode in listOf("dictation", "reading")) integer(row[mode], "练习时长 " + mode, minimum = 0)
            }
            "practiceReadingIndex" -> require(value.toLongOrNull()?.let { it >= 0 } == true) { "朗读位置必须是非负整数" }
            "practiceReadingWordId", "practiceTempWord" -> require(value.isEmpty() || value.toLongOrNull()?.let { it > 0 } == true) { key + " 必须是有效编号或空文本" }
        }
    }

    /** 清空是明确的维护操作；三张表整库替换。 */
    fun clearAll() = transaction {
        writableDatabase.execSQL("PRAGMA defer_foreign_keys = ON")
        for (table in tables.asReversed()) writableDatabase.delete(table, null, null)
    }
}

internal fun Map<*, *>.long(key: String): Long = (this[key] as? Number)?.toLong() ?: 0L
internal fun Map<*, *>.int(key: String): Int = long(key).toInt()
internal fun marks(count: Int): String = List(count) { "?" }.joinToString(",")
internal fun encode(value: Any?): String = when (value) {
    null -> "null"
    is Map<*, *> -> JSONObject(value).toString()
    is List<*> -> JSONArray(value).toString()
    else -> JSONObject.wrap(value)?.toString() ?: "null"
}
internal fun decode(text: String): Any? = unwrap(JSONTokener(text).nextValue())
private fun unwrap(value: Any?): Any? = when (value) {
    null, JSONObject.NULL -> null
    is JSONArray -> (0 until value.length()).map { unwrap(value.get(it)) }
    is JSONObject -> value.keys().asSequence().associateWith { unwrap(value.get(it)) }
    else -> value
}
/** 只校验文本数组；备份和音节需要逐项保留，重复片段也有意义。 */
internal fun textArray(raw: Any?): List<String> {
    val decoded = if (raw is String) decode(raw) else raw
    if (decoded == null) return emptyList()
    require(decoded is List<*> && decoded.all { it is String }) { "文本数组格式不正确" }
    return decoded.map { it as String }
}

/** 候选与单次答案按文本去重；不要用于需要保留重复项的有序资料。 */
internal fun strings(raw: Any?): List<String> =
    textArray(raw).map { it.trim() }.filter { it.isNotEmpty() }.distinct()
