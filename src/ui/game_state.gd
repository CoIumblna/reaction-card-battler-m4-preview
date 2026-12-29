class_name GameState
extends RefCounted
## 跨场景的小状态（refcount 单例式的静态容器）。
##
## 为什么要有它：主菜单选完对手后要进战斗场景，两个场景之间需要一个不随场景销毁的格子。
## 只有「选择」这类纯 UI 状态放这里；对局本身仍然只在 Battle 里。

static var selected_level: int = 0
## 选中的玩家牌组（data/decks/ 下的路径）。空字符串 = 用默认牌组。
static var selected_deck: String = ""
## 本局随机种子。主菜单每次「开始战斗」都会重新取时间种子（真随机）；
## 测试/复现时可以直接赋值覆盖。
static var seed_value: int = 1
## 锁种子。正常游玩是 false（每局真随机）；自动化测试置 true 后再设 seed_value，
## 主菜单就不会覆盖它 —— 否则「走真实入口点开始战斗」的测试每一局都不一样，
## 同一个用例昨天绿今天红，根本没法定位。
static var seed_locked: bool = false
## 锁牌组。同上：测试要指定牌组时必须置 true，否则主菜单 _start() 会拿
## 当前高亮的那个牌组（默认 index 0 = deck_01）把 selected_deck 覆盖掉 ——
## 「我明明设了 player_deck，跑出来却是蒙德闪击」就是这么来的。
static var deck_locked: bool = false
## 剧情模式：当前要打的章节 id（data/tables/story_chapters.json 的 chapters[].id）。
## 空字符串 = 普通自由对战（battle_screen 照旧用 selected_level 去 enemies.json 取关卡）。
## 剧情模式里 selected_level 不参与选对手，battle_screen 用本字段去 story_chapters.json 取该章 enemy。
static var story_chapter: String = ""
## 玩法教学：当前正在打的教学关卡对应的牌组路径（data/decks/deck_XX.json）。
## 空字符串 = 普通对局。非空时 battle_screen 强制用这套牌组、按 deck_tutorials.json
## 的 enemy 取对手，并在右侧显示教学面板（battle_lesson.gd）。
static var tutorial_deck: String = ""
## 【第三十七轮 · 自动存档】主菜单「继续」读到的整份存档（SaveSystem.load_game(1) 的结果）。
## 非空 = 下一次 battle_screen._new_battle() 不走全新开局，而是把这份状态灌回建好的 Battle。
## battle_screen 取走时立刻清空（「再来一局」/正常进普局都不会再读到旧档）。
static var resume_state: Dictionary = {}


static func reset() -> void:
	selected_level = 0
	selected_deck = ""
	seed_value = 1
	seed_locked = false
	deck_locked = false
	story_chapter = ""
	tutorial_deck = ""
	resume_state = {}
