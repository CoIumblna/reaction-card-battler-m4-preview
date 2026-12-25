extends RefCounted
## battle_inspect.gd —— BattleScreen 的「查看类交互（牌堆查看器入口、悬停放大卡 / 钉住、场地牌详情）」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 查看类交互：顶栏「牌库 / 知识池 / 弃牌」→ 牌堆查看器；手牌/单位悬停 → 放大卡（_pin_card 钉住）；场地牌点击 → 详情。
## 都只是把已有浮层节点（_pile / _hover / _detail）打开或关掉。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_inspect = BattleInspect.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


## 点场地牌 → 打开详情（用户要求「点击要能够查看效果」）。
func _on_field_card_clicked(id: String) -> void:
	if id == "":
		return
	for c in DataLoader.load_cards():
		if str(c.id) == id:
			# show_card 收的是卡牌 id（String）；以前传了 Card 对象 → 运行期类型错误、详情打不开（ops-audit F1）。
			screen._detail.call("show_card", str(c.id))
			screen._detail.visible = true
			return


func _on_deck_pressed() -> void:
	if screen.battle == null:
		return
	var sheet := screen.battle.snapshot()
	var cards: Array = (sheet.get("deck_cards", []) as Array).duplicate()
	cards.sort_custom(func(a: Card, b: Card) -> bool:
		if a.cost != b.cost:
			return a.cost < b.cost
		return str(a.display_name) < str(b.display_name))
	screen._pile.call("show_pile", "pile_deck", cards, int(sheet.get("deck_left", 0)))


## 点「知识池」→ 把须弥的公共池摊开（卡名 + 稀有标记）。
## 这里刻意复用牌堆查看器：它已经是「一堆卡格的浮层」，知识池就是另一堆卡。
func _on_akasha_pressed() -> void:
	if screen.battle == null:
		return
	var pool: Array = screen.battle.akasha_pool()
	var byid := {}
	for c in DataLoader.load_cards():
		byid[str(c.id)] = c
	var cards: Array = []
	for e in pool:
		var cid := str(e.get("id", ""))
		var c: Card = byid.get(cid, null)
		if c != null:
			cards.append(c)
	cards.sort_custom(func(a: Card, b: Card) -> bool:
		return int(a.cost) < int(b.cost))
	screen._pile.call("show_pile", "pile_akasha", cards, cards.size())


## 点「弃牌 N」→ 看已经打掉/被弃掉的牌。

func _on_discard_pressed() -> void:
	if screen.battle == null:
		return
	var sheet := screen.battle.snapshot()
	screen._pile.call("show_pile", "pile_discard", sheet.get("discard_cards", []))


## 点牌堆里的某张卡 → 打开它的详情（牌堆里的卡也能看效果，和手牌一致）。

func _on_pile_card_picked(card_id: String) -> void:
	screen._detail.call("show_card", card_id)


func _pin_card(card: Card) -> void:
	screen._pinned_card = card
	if screen._hover == null:
		return
	if card == null:
		screen._hover.set("_hover_unit", null)
		screen._hover.set("_hover_index", -1)
		screen._hover.call("hide_card")
		return
	screen._hover.set("_hover_unit", null)
	screen._hover.set("_hover_index", -1)
	screen._hover.call("show_card", card)
	screen._hover.call("place_at_right", screen.size, 92.0)


## 悬停手牌 → 右侧浮出放大卡（KARDS 的看大图）。
## 左键已经用于「选中出牌」，所以放大只能靠悬停/右键，不能抢左键。
## 钉住 / 解除钉住一张牌（null = 解除）。钉住时放大卡固定在右侧。

## 【不再做「鼠标悬停就浮出介绍」】
## 用户明确要求：介绍只在**点击**时显示。悬停回调保留空实现，
## 只用来清掉上一次遗留的浮层状态。
func _on_card_hovered(_index: int) -> void:
	if screen._hover != null and screen._pinned_card == null and screen._hover.visible:
		screen._hover.call("hide_card")


## 悬停场上单位 → 打开「贴膜浮窗」（buffs / 元素附着 / 护盾 / 词条 / 主动技能）。
## 之前这里是空实现，而 refresh() 里读的是 _hover._hover_unit —— 从来没人写过它，
## 所以浮窗永远不出现（用户报的「贴膜浮窗显示没有做」）。
## 用户同时要求「介绍只在点击时出现」，所以悬停只给**贴膜信息**，不给背景故事。
func _on_unit_hovered(u: Unit) -> void:
	if screen._hover == null or u == null or u.is_hq:
		return
	if screen._pinned_card != null:
		return
	screen._hover.set("_hover_unit", u)
	screen._hover.set("_hover_index", -1)
	screen._hover.call("show_unit", u)
	screen._hover.call("place_near", screen._mouse_global(), screen.size)


func _on_card_unhovered() -> void:
	if screen._hover == null:
		return
	if screen._pinned_card != null:
		return
	# 清掉「正在悬停的单位」，否则 refresh() 会一直拿旧单位重画浮窗
	screen._hover.set("_hover_unit", null)
	screen._hover.set("_hover_index", -1)
	screen._hover.call("hide_card")
