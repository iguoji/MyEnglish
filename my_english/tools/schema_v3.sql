-- 死记硬背数据库结构：仅三张业务表。
-- 运行时来源：WordsDatabase.kt 的 createSchema；所有时间戳为毫秒。
-- 3.0 之后应用只剩练习页，计划、会话、题目、答案、结算五类表已随旧界面下线。
PRAGMA foreign_keys = ON;

CREATE TABLE settings (
    id          INTEGER  PRIMARY KEY AUTOINCREMENT,
    key         TEXT     NOT NULL,
    value       TEXT     NOT NULL,
    type        TEXT     NOT NULL CHECK(type IN ('string','int','double','bool','json')),
    created_at  INTEGER  NOT NULL,
    updated_at  INTEGER  NOT NULL,
    deleted_at  INTEGER  NULL
);

CREATE TABLE words (
    id           INTEGER  PRIMARY KEY AUTOINCREMENT,
    spelling     TEXT     NOT NULL CHECK(length(trim(spelling)) > 0),
    difficulty   INTEGER  NOT NULL DEFAULT 0 CHECK(difficulty >= 0),
    confusions   TEXT     NOT NULL DEFAULT '[]',
    syllables    TEXT     NOT NULL DEFAULT '[]',
    reviewed_at  INTEGER  NULL,
    created_at   INTEGER  NOT NULL,
    updated_at   INTEGER  NOT NULL,
    deleted_at   INTEGER  NULL
);

CREATE TABLE word_meanings (
    id          INTEGER  PRIMARY KEY AUTOINCREMENT,
    word_id     INTEGER  NOT NULL REFERENCES words(id),
    pos         TEXT     NULL,
    sub_pos     TEXT     NULL,
    definition  TEXT     NOT NULL CHECK(length(trim(definition)) > 0),
    confusions  TEXT     NOT NULL DEFAULT '[]',
    sort        INTEGER  NOT NULL DEFAULT 0,
    created_at  INTEGER  NOT NULL,
    updated_at  INTEGER  NOT NULL,
    deleted_at  INTEGER  NULL
);

-- 唯一约束与索引都只针对有效记录；软删除后允许重新使用同一个设置名。
CREATE UNIQUE INDEX settings_key ON settings(key) WHERE deleted_at IS NULL;
CREATE INDEX words_spelling ON words(spelling COLLATE NOCASE,id) WHERE deleted_at IS NULL;
CREATE INDEX words_difficulty ON words(difficulty DESC,reviewed_at DESC,id) WHERE deleted_at IS NULL;
CREATE INDEX words_reviewed ON words(reviewed_at ASC,difficulty ASC,id) WHERE deleted_at IS NULL;
CREATE INDEX word_meanings_order ON word_meanings(word_id,sort DESC,id) WHERE deleted_at IS NULL;
CREATE INDEX word_meanings_definition ON word_meanings(definition,word_id) WHERE deleted_at IS NULL;
