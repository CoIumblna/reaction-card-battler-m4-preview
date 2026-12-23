class_name StoryRules
extends RefCounted
## 剧情「专属规则」的预留接口（第二十九轮）。
##
## 【约定】章节数据（data/tables/story_chapters.json 的 chapters[]）可以带一个**可选**的
## `rule` 字段：
##     "rule": {"id": "<规则 id>", "params": {...任意参数...}}
## 没有 `rule` / 空字典 / id 为空 = 该章没有专属规则（现在的九章都没有）。
##
## 【怎么加一条规则（以后）】
##   1. 在某个脚本里（比如 battle_screen 的 _ready，或一个专门的 story_rules_impl.gd）
##      `StoryRules.register("限时自由", func(battle, chapter, rule): ...)`；
##   2. 在 story_chapters.json 对应章节加 `"rule": {"id": "限时自由", "params": {"turns": 8}}`；
##   3. 建议实现：在 handler 里 `battle.connect("…")` 监听对局事件、在 `battle` 上挂字段、
##      或改初始状态（给单位/总部加 buff、改 first_move 等）。
##   4. 记得在 `docs/第二十八轮-圣土化剧情模式.md` §8 的接口表里留一行说明。
##
## 【钩子时机】`battle_screen._new_battle()` 里 `battle.setup(...)` / `set_nation` /
## `set_ai_profile` / `ai_sides` 之后、`battle.start_battle()` **之前**调用一次
## `StoryRules.apply(battle, chapter)`，此时牌组还没洗、还没发牌/开局，适合做
## 「改初始状态」类的规则；对局进行中的判定请用 battle 自己的钩子。
##
## 【没注册的规则】`apply()` 只 `push_warning`、返回 false，**不影响对局**（不崩、不扣血）。
## 这样以后数据里先写了 id、实现还没跟上时也能安全跑。
##
## 【测试】tests/story_test.gd 的 [5] 段；`StoryRules.handlers` 是 static，测试用完要
## 调用 `StoryRules.unregister(id)` / `StoryRules.clear_handlers()` 复原。

## 章节数据里放规则的字段名。
const RULE_FIELD := "rule"

## 规则 id（String）→ Callable(battle, chapter, rule) 。handlers 为空 = 还没有任何内置规则。
static var handlers: Dictionary = {}


## 取某章声明的规则（没有/非法 → 空字典）。
static func rule_of(chapter: Dictionary) -> Dictionary:
	var r = chapter.get(RULE_FIELD, null)
	if typeof(r) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = r
	if str(d.get("id", "")) == "":
		return {}
	return d


## 登记一条规则。id 为空或 handler 不可调用 → false。
static func register(id: String, handler: Callable) -> bool:
	if id == "" or not handler.is_valid():
		return false
	handlers[id] = handler
	return true


## 注销一条规则（测试 / 动态卸载用）。
static func unregister(id: String) -> void:
	handlers.erase(id)


## 清空全部规则（测试用；正常游玩不会调）。
static func clear_handlers() -> void:
	handlers.clear()


static func has_handler(id: String) -> bool:
	if not handlers.has(id):
		return false
	var c = handlers[id]
	return (c is Callable) and (c as Callable).is_valid()


## 对一章应用其专属规则。返回「是否真的调用了 handler」。
## 没有 rule / id 为空 / 未注册 → false（未注册时只打一条 warning）。
static func apply(battle, chapter: Dictionary) -> bool:
	var rule := rule_of(chapter)
	if rule.is_empty():
		return false
	var id := str(rule.get("id", ""))
	if not has_handler(id):
		push_warning("[StoryRules] 未注册的剧情规则 id：%s（已忽略，不影响对局）" % id)
		return false
	(handlers[id] as Callable).call(battle, chapter, rule)
	return true
