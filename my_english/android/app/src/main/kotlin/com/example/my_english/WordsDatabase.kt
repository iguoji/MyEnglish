package com.example.my_english

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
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
        return update("words", id, mapOf("difficulty" to difficulty, "reviewed_at" to reviewedAt))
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
        require((data["version"] as? Number)?.toInt() == 3) { "请导入新版格式（version=3），旧备份需要先转换" }
        require(data["time_unit"] == null || data["time_unit"] == "milliseconds") { "时间单位必须为 milliseconds" }
        val prepared = linkedMapOf<String, List<Map<String, Any?>>>()
        for (table in tables) {
            val source = data[table] as? List<*> ?: error("备份缺少 " + table + " 数组")
            val columns = rows("PRAGMA table_info(" + table + ")").map { it["name"].toString() }.toSet()
            prepared[table] = source.mapIndexed { index, value ->
                val row = value as? Map<*, *> ?: error(table + " 第 " + (index + 1) + " 行不是对象")
                require(row.keys.all { it is String && it in columns }) { table + " 第 " + (index + 1) + " 行含未知字段" }
                val result = row.entries.associate { it.key.toString() to it.value }.toMutableMap()
                require((result["id"] as? Number)?.toLong()?.let { it > 0 } == true) { table + " 第 " + (index + 1) + " 行编号无效" }
                for (column in arrayColumns[table] ?: emptySet()) {
                    // 完整恢复保留原顺序和重复元素；音节等列表不能按候选词去重。
                    if (result[column] != null) result[column] = textArray(result[column])
                }
                for (column in listOf("created_at", "updated_at", "deleted_at", "reviewed_at")) {
                    if (column in columns && result[column] != null) require(result[column] is Number && (result[column] as Number).toDouble() == (result[column] as Number).toLong().toDouble()) { table + "." + column + " 必须是毫秒整数" }
                }
                if (table == "settings" && result["type"] == "json") decode(result["value"]?.toString() ?: error("设置缺少 value"))
                result
            }
        }
        transaction {
            writableDatabase.execSQL("PRAGMA defer_foreign_keys = ON")
            for (table in tables.asReversed()) writableDatabase.delete(table, null, null)
            for ((table, source) in prepared) for (row in source) insert(table, row)
            require(rows("PRAGMA foreign_key_check").isEmpty()) { "备份存在无法对应的编号" }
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
