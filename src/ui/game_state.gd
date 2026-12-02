class_name GameState
extends RefCounted
## 跨场景的小状态（refcount 单例式的静态容器）。
##
## 为什么要有它：主菜单选完对手后要进战斗场景，两个场景之间需要一个不随场景销毁的格子。
## 只有「选择」这类纯 UI 状态放这里；对局本身仍然只在 Battle 里。

static var selected_level: int = 0
static var seed_value: int = 1


static func reset() -> void:
	selected_level = 0
	seed_value = 1
