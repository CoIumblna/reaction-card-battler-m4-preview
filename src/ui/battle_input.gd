extends RefCounted
## battle_input.gd —— BattleScreen 的「点击 / 选择输入（手牌点击、单位点击、线点击、右键）」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 点击输入：_on_card_clicked / _on_unit_clicked / _on_lane_clicked / _on_card_right_clicked / _on_unit_right_clicked。
## 只做「拿点击 → 问 controller → 调 core/动作桥 → _refresh」。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_input = BattleInput.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


# ================================================================ 输入

## 右键卡牌 = 看详情（不消耗任何行动）。
func _on_card_right_clicked(index: int) -> void:
	if screen.battle == null:
		return
	# 正在逐个指定多目标时右键看牌 = 放弃这次指定（与点空白 / 拖别的牌同一个出口）。
	if screen._multi_card != null:
		screen._abort_targeting("multi_target_cleared")
		screen._refresh()
	var hand: Array = screen.battle.hand
	if index < 0 or index >= hand.size():
		return
	var card: Card = hand[index]
	if card == null:
		return
	screen._detail.call("show_card", str(card.id))


func _on_card_clicked(index: int) -> void:
	if not bool(screen.turn_ctl.call("input_allowed", screen.battle.snapshot())):
		return
	var sheet := screen.battle.snapshot()
	var hand: Array = sheet.get("hand", [])
	if index < 0 or index >= hand.size():
		return
	# 等第 2 个目标期间单击别的牌 = 放弃这次多目标指定（等待态不能留半截）。
	if screen._multi_card != null:
		screen._abort_targeting("multi_target_cleared")
	# 先手换牌阶段：点牌 = 勾选要换掉的
	if bool(screen.hand_ctl.call("is_mulligan_visible", sheet)):
		screen.hand_ctl.call("toggle_mulligan", index)
		screen._refresh()
		return

	# 【操作约定】左键单击手牌 = **只看效果**，绝不自动出牌。
	# 出牌唯一方式是左键按住拖到目标上（用户：「卡在手中的时候，应当是左键按住拖动部署（唯一方式）」）。
	var card: Card = hand[index]
	if screen._pinned_card == card:
		screen._pin_card(null)
		screen.hand_ctl.call("clear_selection")
		screen.play_ctl.call("cancel")
	else:
		screen.hand_ctl.call("click_card", index)
		screen._pin_card(card)
		# 指向性指令：点一下也进入「待点目标」态（KARDS 两种手感都支持：
		# 拖到目标上松手，或者点牌再点目标）。只喂合法目标非空的牌。
		if screen._card_is_targeted(card):
			screen.play_ctl.call("click_card", screen._sheet_with_targets(sheet), card)
		else:
			screen.play_ctl.call("cancel")
	screen._refresh()


## 点场上单位（左键原地松开、没拖动）：
##   · 先看是不是要点选/攻击（旧的点选手感保留，拖拽是主路径）
##   · 没有选中态时 = 选中它（右侧浮出介绍，这是「点击查看」而不是悬停）
func _on_unit_clicked(u: Unit) -> void:
	# 指向性部署：等玩家点目标（优先级最高，不触发选中/看详情）
	if screen._deploy_pending:
		screen._resolve_deploy_pick(u)
		return
	# 【钳击】等玩家选搭档：点合法搭档 = 建链，点别的 = 取消。
	if screen._pincer_pending:
		screen._resolve_pincer_pick(u)
		return
	# 指令多目标的第 2 个起：悬停+左键点击（和部署同一种手势）
	if screen._multi_card != null:
		screen._collect_multi_target(u)
		return
	if screen._await_style != "":
		screen._consume_await_style(u)
		return
	if not bool(screen.turn_ctl.call("input_allowed", screen.battle.snapshot())):
		return
	var sheet := screen._sheet_with_targets(screen.battle.snapshot())
	if str(screen.play_ctl.call("state")) == "card_selected":
		# 【多槽指令】「点牌→点目标」也要逐个指定：第 1 个目标收下后与拖拽松手一样
		# 切到「悬停画箭头 + 左键点击」的第 2 个起等待态（_collect_multi_target 接手）。
		# 不接这一步的话，一张 2 槽指令点两次就按旧的单目标路径打出去了 —— 另一槽
		# 走自动目标，玩家白选。
		var sel_card: Card = screen.play_ctl.get("selected_card")
		if sel_card != null and sel_card.type == "order" and screen._order_target_n(sel_card) > 1:
			var fp: Vector2 = screen._hover_src
			if screen._drag_layer != null:
				var fp2 = screen._drag_layer.call("from_point")
				if fp2 is Vector2 and (fp2 as Vector2) != Vector2.ZERO:
					fp = fp2
			if fp == Vector2.ZERO:
				fp = Vector2(640.0, 400.0)
			if screen._order_multi_first(sel_card, u, fp):
				return
		var resp: Dictionary = screen.play_ctl.call("click_target", sheet, u)
		if str(resp.get("action", "")) == "play_card":
			screen._play(resp.get("card", null), resp.get("target", null))
			screen.play_ctl.call("notify_played")
			screen.hand_ctl.call("clear_selection")
		screen._refresh()
		return
	var sel: Unit = screen.board_ctl.get("selected")
	if sel != null and sel != u:
		var resp2: Dictionary = screen.board_ctl.call("click_unit", screen._sheet_with_legal(sheet), u)
		if str(resp2.get("action", "")) == "attack_unit":
			screen._attack(resp2.get("attacker", null), resp2.get("target", null))
			screen.board_ctl.call("cancel")
			screen._refresh()
			return
	screen.board_ctl.call("select", sheet, u)
	# 左键点单位 = 看详情（用户要求：介绍只在点击时出现，不要悬停弹窗）
	if u != null and not u.is_hq:
		# 点击详情也要带上「已获得特效」—— 以前只有 hover_card 会算，
		# 而详情浮层是另一套（card_detail），用户点开看不到贴膜。
		screen._detail.call("show_card", str(u.id))
		screen._detail.call("show_gained", u)
		# 详情打开时收起悬停浮窗，两块别叠在一起
		if screen._hover != null:
			screen._hover.set("_hover_unit", null)
			screen._hover.call("hide_card")
	screen._refresh()


## 点「一条线」（不是某个格子 —— KARDS 的落点是线，不是座位）。
func _on_lane_clicked(line: String) -> void:
	if not bool(screen.turn_ctl.call("input_allowed", screen.battle.snapshot())):
		return
	if str(screen.play_ctl.call("state")) == "card_selected":
		screen.play_ctl.call("cancel")
		screen.hand_ctl.call("clear_selection")
		screen._pin_card(null)
		screen._refresh()
		return
	var sel: Unit = screen.board_ctl.get("selected")
	if sel == null:
		return
	var sheet := screen._sheet_with_legal(screen.battle.snapshot())
	var moves: Array = (sheet.get("legal_moves", {}) as Dictionary).get(sel, [])
	for m in moves:
		if typeof(m) == TYPE_ARRAY and m.size() == 2 and str(m[0]) == line:
			screen._move(sel, line, int(m[1]))
			break
	screen.board_ctl.call("cancel")
	screen._refresh()


## 右键场上单位 → 打开详情浮层（与手牌右键同一个 CardDetail）。

## 右键点按单位（没拖动）= 释放「不需要目标」的技能。
## 用户约定：无目标技能右键点按释放，有目标技能右键拖到目标上释放。
func _on_unit_right_clicked(u: Unit) -> void:
	# 等目标期间右键单位 = 放弃这次指定（不吞掉这次右键的详情/技能行为，清完再走原路）。
	if screen._multi_card != null:
		screen._abort_targeting("multi_target_cleared")
		screen._refresh()
	if u == null or u.owner != "player":
		return
	if not bool(screen.turn_ctl.call("input_allowed", screen.battle.snapshot())):
		return
	var sk := screen._hq_skill_of(u) if u.is_hq else screen._skill_of(u)
	if sk.is_empty():
		if not u.is_hq:
			screen._detail.call("show_card", str(u.id))
		return
	var scope := str(sk.get("scope", ""))
	if scope in ["enemy_unit", "friendly_unit", "ally_unit"]:
		screen._hint.text = UiText.t("skill_need_drag")
		return
	if not bool(sk.get("ready", false)):
		screen._hint.text = UiText.tf("skill_not_ready", [str(sk.get("name", "")), int(sk.get("cost", 0))])
		return
	if u.is_hq:
		screen._cast_hq_skill(str(sk.get("id", "")), null)
	else:
		var before := screen._fx_state()
		if screen.battle.use_unit_active(u, str(sk.get("id", "")), null):
			screen._animate(before, screen._fx_state(), u)
			screen._skill_flash(u)
		screen._refresh()
