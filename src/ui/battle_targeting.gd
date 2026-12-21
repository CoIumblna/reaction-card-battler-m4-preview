extends RefCounted
## battle_targeting.gd —— BattleScreen 的「拖拽状态机（手牌/单位 drag）+ 落点判据 + 伤害预览」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 拖拽与目标指定：手牌/单位 drag started/moved/released、落点合法性（_drag_valid / _drag_valid_for）、
## 伤害预览与预测（_predict_*）、_on_blank_clicked 取消当前手势。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_targeting = BattleTargeting.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


# ================================================================ 拖拽（KARDS 式，只有一套机制）
#
# 四种来源，一个状态机：
#   手牌左键拖 → 部署（拖到我方支援线）/ 施放指令（拖到敌方单位）
#   场上左键拖 → 移动（拖到前线）/ 攻击（拖到敌人）
#   场上右键拖 → 释放该单位的主动技能（每个单位最多一个）
#
# 拖拽期间由 drag_layer 画红色箭头；落点是否合法由 _drag_valid() 统一判，
# 不合法箭头变灰、松手即取消。**不合法绝不产生任何效果**（这是上一版技能
# 「点了没反应」的根因：按钮回调里 core 静默 return false，界面没提示）。

## 手牌开始拖（左键）。
func _on_card_drag_started(index: int, global_pos: Vector2, _button: int) -> void:
	# 正在挑目标时又去拖别的牌：先放弃这次指定（否则 begin() 会把悬停箭头掐掉，
	# 旧的等待态又留在原地，两套状态打架）。
	if screen._deploy_pending or screen._multi_card != null:
		screen._abort_targeting("multi_target_cleared")
	if screen._await_style != "":
		return
	if not bool(screen.turn_ctl.call("input_allowed", screen.battle.snapshot())):
		return
	var sheet := screen.battle.snapshot()
	if bool(screen.hand_ctl.call("is_mulligan_visible", sheet)):
		return
	var hand: Array = sheet.get("hand", [])
	if index < 0 or index >= hand.size():
		return
	var card: Card = hand[index]
	if card == null:
		return
	screen._drag_kind = "card"
	screen._drag_card = card
	screen._drag_unit = null
	# 【两种手感，按 KARDS 分】
	#   · 单位/无目标指令/场地/反制：卡完整跟鼠标走，不画箭头（光标恒在卡中央，
	#     箭头起点终点重合只会变成一根穿卡红线）。
	#   · **指向型指令**：卡从手牌里稍微弹出后**保持不动**，改由红/灰箭头跟随鼠标
	#     指向合法/非法目标（用户明确要求）。箭头起点是这张卡的下沿。
	if card.type == "order" and screen._card_is_targeted(card):
		# 【必须喂给 controller】play_controller 的合法目标表来自 sheet 的
		# legal_targets；不 click_card 一次，它的 selected_card 恒 null，
		# 后面松手时的 click_target() 只会返回 {"action":"none"} ——
		# 这就是「指向性指令永远选不中目标」的真因（测试直接调 _play 绕过了它）。
		screen.play_ctl.call("click_card", screen._sheet_with_targets(sheet), card)
		screen._drag_layer.call("begin", global_pos, false)
		screen._hand_view.call("pin_drag_anchored", index)
		screen._drag_layer.visible = true
		# 第一次指向的手势说明：按住拖动、松手选定（第 2 个目标起改成悬停点击）。
		screen._gesture_tip("multi_target_hold_tip")
	else:
		screen._drag_layer.visible = false
	screen._refresh()


## 场上单位开始拖：左键 = 移动/攻击，右键 = 技能。
func _on_drag_started(unit: Unit, global_pos: Vector2, button: int) -> void:
	# 等目标期间又去拖场上单位 = 玩家改主意了：先放弃这次指定，再照常拖。
	# （不能直接 return —— 会把玩家锁死在「只能点目标」里，见 _abort_targeting）
	if screen._deploy_pending or screen._multi_card != null:
		screen._abort_targeting("multi_target_cleared")
	if not bool(screen.turn_ctl.call("input_allowed", screen.battle.snapshot())):
		return
	if unit == null or unit.owner != "player":
		return
	screen._drag_unit = unit
	screen._drag_card = null
	if button == MOUSE_BUTTON_RIGHT:
		# 总部没有「单位技能」，它有自己的主动技能（hqs.json 的 abilities）。
		# 用户要求删掉顶栏的总部技能按钮 —— 改成和单位技能同一套手势：
		# 无目标 = 右键点按；有目标 = 右键拖到目标上。
		var sk := screen._skill_of(unit) if not unit.is_hq else screen._hq_skill_of(unit)
		if sk.is_empty():
			screen._hint.text = UiText.t("skill_none")
			return
		screen._drag_kind = "skill"
		screen._pending_effect = str(sk.get("id", ""))
		screen._drag_layer.call("begin", global_pos, true)
		var e := screen.battle.effect_engine.get_effect(screen._pending_effect)
		if not bool(sk.get("ready", false)):
			screen._hint.text = UiText.tf("skill_not_ready", [str(sk.get("name", "")), int(sk.get("cost", 0))])
		else:
			screen._hint.text = UiText.tf("skill_hint_text", [str(sk.get("name", "")), str(e.get("desc", ""))])
	else:
		screen._drag_kind = "unit"
		screen.board_ctl.call("select", screen._sheet_with_targets(screen.battle.snapshot()), unit)
		screen._drag_layer.call("begin", global_pos, false)
		screen._refresh()
	screen._drag_layer.visible = true


## 这张指令卡是否需要指向目标（决定拖拽时「卡跟手」还是「卡弹出+箭头跟手」）。
## 与 _drag_valid / _order_needs_target_card 保持同一套判据，避免两处不一致。
## 拖部署卡时计算「让位」提示：线内单位两侧各平移 HINT_SHIFT。
func _update_deploy_hint(global_pos: Vector2) -> void:
	if screen._board_view == null:
		return
	var hint: Dictionary = {}
	if screen._drag_card != null and screen._drag_card.type == "unit":
		var hit: Dictionary = screen._board_view.call("pick_at", global_pos)
		var ln: String = str(hit.get("line", ""))
		# 让位提示按「玩家看到的线」给（拖到前线就在前线让位，虽然实际落到支援线）
		if ln == "player_support" or ln == "front":
			var pv: Dictionary = screen._board_view.call("drop_preview", global_pos, ln)
			if not pv.is_empty():
				var idx: int = int(pv.get("index", 0))
				var rects: Array = pv.get("rects", [])
				var shifts: Dictionary = {}
				for i in range(rects.size()):
					var e: Dictionary = rects[i]
					var u = e.get("unit")
					if u is Unit:
						# 插入点右侧的往右让，左侧的往左让
						shifts[u] = (1.0 if i >= idx else -1.0) * 10.0
				hint = {"line": ln, "index": idx, "shifts": shifts}
	screen._board_view.call("set_deploy_hint", hint)


func _card_is_targeted(card: Card) -> bool:
	if card == null or card.type != "order":
		return false
	if card.effect != "":
		var e := screen.battle.effect_engine.get_effect(card.effect)
		return str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]
	return str(card.target) == "enemy" or str(card.kind) in ["damage", "shield", "heal", "buff"]


func _on_drag_moved(global_pos: Vector2, _button: int) -> void:
	if screen._drag_layer == null or not screen._drag_layer.visible:
		return
	if screen._deploy_pending:
		var hit: Dictionary = screen._board_view.call("pick_at", global_pos)
		var t = hit.get("unit")
		var legal: Array = screen.battle.pending_deploy_targets()
		screen._drag_layer.call("update_to", global_pos, (t is Unit) and legal.has(t))
		return
	# 手牌拖拽：卡跟着鼠标走了，箭头起点也要跟着挪到卡的当前下沿，
	# 否则箭头固定在原位、从卡面中间穿过去（看着像卡被划了一刀）。
	if screen._drag_kind == "card" and screen._hand_view != null:
		var origin = screen._hand_view.call("dragged_card_bottom")
		# 部署让位提示：单位卡悬停在支援线上 → 该线单位向两侧让开一点
		screen._update_deploy_hint(global_pos)
		# 拿不到有效起点（没在拖 / 卡已被回收）就不要动 —— 设成 (0,0) 会让
		# 箭头从屏幕左上角斜着飞过来，比不跟随更难看。
		if typeof(origin) == TYPE_VECTOR2 and (origin as Vector2) != Vector2.ZERO:
			screen._drag_layer.call("set_from", origin)
	screen._drag_layer.call("update_to", global_pos, screen._drag_valid(global_pos))
	screen._update_damage_preview(global_pos)


## 【A7 悬浮伤害预览】鼠标指到哪个目标，就在它头上画「圆形扣血 / 骷髅」。
##
## 用户原话：「攻击时鼠标悬浮到目标上，要在攻守双方卡牌上显示圆形扣血提示，
## 如果是击杀就显示骷髅头像」。
##
## 三种来源都要覆盖（用户说的「攻守双方」）：
##   · 场上单位拖过去攻击 → 预测攻击者造成 / 承受的伤害
##   · 手牌指令卡拖到目标上 → 预测这张指令的伤害（damage / chain / execute 类）
##   · 指向性部署等待点目标 → 预测第一条部署特效的伤害
func _update_damage_preview(global_pos: Vector2) -> void:
	if screen._fx_layer == null:
		return
	screen._fx_layer.call("clear_damage_previews")
	if screen.battle == null:
		return
	var hit: Dictionary = screen._board_view.call("pick_at", global_pos)
	var t = hit.get("unit")
	var target: Unit = t if t is Unit else null
	if target == null:
		return

	# ---- 1) 场上单位拖去攻击
	if screen._drag_kind == "unit" and screen._drag_unit != null:
		var atk: Unit = screen._drag_unit
		var dmg: int = screen._predict_attack_damage(atk, target)
		if dmg >= 0:
			var lethal: bool = (not target.is_hq) and target.hp - dmg <= 0
			screen._fx_layer.call("damage_preview", screen._unit_fx_pos(target, screen._fx_state()), dmg, lethal, false)
			# 守方反击：只在「对方还活着且不是总部」时才有意义
			if not target.is_hq and not lethal and not screen._no_counter_between(atk, target):
				var back: int = screen._predict_attack_damage(target, atk)
				if back > 0:
					screen._fx_layer.call("damage_preview", screen._unit_fx_pos(atk, screen._fx_state()), back,
						atk.hp - back <= 0, true)
		return

	# ---- 2) 指令卡拖到目标
	if screen._drag_kind == "card" and screen._drag_card != null and screen._drag_card.type != "unit":
		var d: int = screen._predict_order_damage(screen._drag_card, target)
		if d > 0:
			screen._fx_layer.call("damage_preview", screen._unit_fx_pos(target, screen._fx_state()), d,
				(not target.is_hq) and target.hp - d <= 0, false)
		return

	# ---- 2.5) 钳击等搭档（同一种手势）
	if screen._pincer_pending:
		return
	# ---- 3) 指向性部署等目标
	if screen._deploy_pending:
		var pd: Dictionary = screen.battle.pending_deploy if screen.battle.pending_deploy != null else {}
		for e in (pd.get("effects", []) as Array):
			var kind := str((e as Dictionary).get("kind", ""))
			if kind in ["damage", "chain", "execute"]:
				var d2: int = int((e as Dictionary).get("value", 0))
				if kind == "execute":
					d2 = maxi(d2, target.hp)
				if d2 > 0:
					screen._fx_layer.call("damage_preview", screen._unit_fx_pos(target, screen._fx_state()), d2,
						(not target.is_hq) and target.hp - d2 <= 0, false)
				break


## 预测「atk 打 target」实际掉多少血（走 core 的 compute_damage，含防御/反应/免疫）。
## 返回 -1 表示这次攻击根本打不出去。
func _predict_attack_damage(atk: Unit, target: Unit) -> int:
	if atk == null or target == null or screen.battle == null:
		return -1
	if atk.owner == target.owner:
		return -1
	if target.smoke and not atk.has_keyword("pierce_smoke"):
		return -1
	if target.is_covert() and not atk.ignores_target():
		return -1
	if target.has_taunt() == false:
		pass
	var dam: Dictionary = screen.battle.compute_damage(int(screen.battle.stat_of(atk, "attack")), str(atk.element), target)
	if bool(dam.get("immune", false)):
		return 0
	var d := int(dam.get("damage", 0))
	var red := screen.battle.effect_engine.damage_reduction(target)
	if red > 0:
		d = maxi(0, d - red)
	return d


## 预测一张指令卡打在 target 上的伤害（取它第一条 damage/chain 类特效）。
func _predict_order_damage(card: Card, target: Unit) -> int:
	if card == null or target == null or screen.battle == null:
		return -1
	for aid in card.abilities:
		var e: Dictionary = screen.battle.effect_engine.get_effect(str(aid))
		var scope := str(e.get("scope", ""))
		if scope == "enemy_unit" and target.owner != "player":
			continue
		if scope == "friendly_unit" and target.owner == "player":
			continue
		var kind := str(e.get("kind", ""))
		if kind in ["damage", "chain"]:
			return int(e.get("value", 0))
		if kind == "execute":
			return maxi(int(e.get("value", 0)), target.hp)
	return -1


## 这一对攻击/反击会不会被「无反击」规则挡住（守方不还手）。
func _no_counter_between(atk: Unit, target: Unit) -> bool:
	if atk == null or target == null:
		return true
	if target.no_counter_once():
		return true
	if atk.has_keyword("covert"):
		return true
	return false


## 这张指令卡需不需要指定单位目标（界面用它决定「拖到空白处松手能不能打出去」）。
## 与 core 的 Battle._order_needs_target 是同一套规则，这里只是包一层：
## UI 不能直接调 core 的私有方法，也不想把规则抄第二遍。
func _order_needs_target_card(card: Card) -> bool:
	if card == null:
		return false
	if str(card.effect) == "":
		return not (str(card.kind) in ["draw", "energy"])
	var e := screen.battle.effect_engine.get_effect(card.effect)
	if e.is_empty():
		return true
	return str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]


## 落点合法性：唯一判据。红箭头 = 能落，灰箭头 = 松手也没事发生。
func _drag_valid(global_pos: Vector2) -> bool:
	var hit: Dictionary = screen._board_view.call("pick_at", global_pos)
	var line: String = str(hit.get("line", ""))
	var t = hit.get("unit")
	var tu: Unit = t if t is Unit else null

	if screen._drag_kind == "card":
		if screen._drag_card == null:
			return false
		if screen._drag_card.type == "counter":
			# 反制牌没有落点：拖出一定距离松手就算「发动」，拖回手牌区算「关闭」。
			# 这里只判「能不能发」（费用 + 槽位），松手时再按位置决定发/关。
			return screen._drag_card.cost <= screen._energy_now()
		if screen._drag_card.type == "unit":
			# 【落点几乎全屏合法】单位卡拖到棋盘任意一条线松手都算部署，
			# 实际落位统一进我方支援线（KARDS 也是「拖到桌面下半区即部署」）。
			# 之前只认 player_support 一条带子，拖到最显眼的前线反而判非法，
			# 用户体感就是「拖上去了没反应」。
			# 【敌方线不算合法落点】单位只能部署在自己半场。
			# round13 为了放宽「判定区太小」把 enemy_support 也放行了，
			# 结果拖到自己一半之外的敌方线上松手也会部署 —— 视觉上像「越界投放」。
			# 前线（front）保留：它是可争夺的中间带，玩家拖到中间线部署符合直觉。
			if line in ["player_support", "front"]:
				# 【满员线判非法】core 会把单位塞进 player_support，满了就拒绝。
				# 以前 UI 不知道容量，照样给绿箭头/让位提示，松手静默失败 ——
				# 用户体感就是「单位拖上去没反应」。这里按 core 的同一目标线判。
				if screen._board_view.call("line_is_full", "player_support"):
					return false
				return screen._drag_card.cost <= screen._energy_now()
			# 线之间的空隙 / 支援线与手牌区之间的空隙也算
			if line == "" and global_pos.y >= screen.BOARD_Y * 0.5 and global_pos.y < screen.HAND_Y:
				if screen._board_view.call("line_is_full", "player_support"):
					return false
				return screen._drag_card.cost <= screen._energy_now()
			return false
		if screen._drag_card.type == "field":
			# 场地牌不指定目标：拖到桌面任意处松手就铺（代价只是能量 + 一个槽）
			return screen._drag_card.cost <= screen._energy_now()
		if screen._drag_card.effect != "":
			var e := screen.battle.effect_engine.get_effect(screen._drag_card.effect)
			var sc := str(e.get("scope", ""))
			if sc in ["enemy_unit", "friendly_unit", "ally_unit"]:
				return screen._scope_ok(sc, tu, "player", e)
			return true
		# 老式指令卡（没有 effect）：draw / energy 不需要目标，拖到哪儿都合法；
		# damage / shield / heal / buff 必须拖到单位上。
		if str(screen._drag_card.kind) in ["draw", "energy"]:
			return screen._drag_card.cost <= screen._energy_now()
		# 老式指令卡：只需有个敌方单位
		return tu != null and tu.owner != "player"

	if screen._drag_kind == "unit":
		if screen._drag_unit == null:
			return false
		if tu != null and tu.owner == "enemy":
			return screen._can_attack(screen._drag_unit, tu)
		return line == "front" and screen._can_move_to_front(screen._drag_unit)

	if screen._drag_kind == "skill":
		var sk := screen._hq_skill_of(screen._drag_unit) if screen._drag_unit.is_hq else screen._skill_of(screen._drag_unit)
		if sk.is_empty() or not bool(sk.get("ready", false)):
			return false
		var e2 := screen.battle.effect_engine.get_effect(str(sk.get("id", "")))
		var sc2 := str(e2.get("scope", ""))
		if not (sc2 in ["enemy_unit", "friendly_unit", "ally_unit"]):
			return true      # 不需要目标的技能：拖出去松手就放
		return screen._scope_ok(sc2, tu, "player", e2)

	return false


## scope 与目标的匹配（enemy_unit / friendly_unit / ally_unit 三种要指人）。
##
## 【总部能不能当目标，必须问 core，不能一刀切】
## 旧版这里无条件 `target.is_hq → false`，于是**指向总部的箭头永远是灰的**，
## 但 core 的 `legal_targets()` 会把总部一并返回 —— 两边判据漂移。
## 实际情况分两种，只有 core 分得清：
##   · 合法：蒙德总部「千风万福」(hq_mondstadt) 就是给自己总部加身材，
##     kind=stat_mod / scope=friendly_unit / 目标 = 己方总部；
##   · 非法：`_kind_is_hq_unsafe()` 那三个位移类（bounce / recall / push_back）
##     会把总部从棋盘上摘掉 → 死局（core 有专门注释）。
## 所以这里把判据交回 core（`hq_target_forbidden`），**单一真源仍在 core**。
## effect 为空（老式指令卡 / 无 effect 字段）时按宽松处理：那种卡没有 kind，
## core 侧也不会拿它去位移总部，拦下来只会造成「灰箭头但 core 认合法」。
func _scope_ok(scope: String, target: Unit, owner: String, effect: Dictionary = {}) -> bool:
	if target == null or target.hp <= 0:
		return false
	if target.is_hq:
		return not bool(screen.battle.call("hq_target_forbidden", effect, target))
	if scope == "enemy_unit":
		return target.owner != owner
	return target.owner == owner


func _energy_now() -> int:
	return int(screen.battle.snapshot().get("energy", 0))


func _can_move_to_front(u: Unit) -> bool:
	var moves: Array = screen.battle.legal_moves(u)
	for m in moves:
		if typeof(m) == TYPE_ARRAY and m.size() == 2 and str(m[0]) == "front":
			return true
	return false


func _can_attack(a: Unit, t: Unit) -> bool:
	return screen.battle.legal_attacks(a).has(t)


## 手牌松手。
func _on_card_drag_released(index: int, global_pos: Vector2, _button: int) -> void:
	# 【注意顺序】不能无条件 end：部署指向型单位卡后若进入「点目标」等待态，
	# _play 内部会重新 begin 箭头 —— 这里先 end 会把它立刻掐灭（用户报的
	# 「指向性部署看不到红箭头，但效果能打出」）。所以 end 提到类型分流之后，
	# 只在非等待态执行（见函数尾部）。
	# 先判合法再清状态：_drag_valid() 依赖 _drag_kind / _drag_card，
	# 清早了它只会返回 false（上一版「拖上去没反应」就是这个顺序写反）。
	if screen._fx_layer != null:
		screen._fx_layer.call("clear_damage_previews")
	var valid := screen._drag_valid(global_pos)
	var kind := screen._drag_kind
	var card := screen._drag_card
	screen._drag_kind = ""
	screen._drag_card = null
	if kind != "card" or card == null:
		screen._refresh()
		return
	var hit: Dictionary = screen._board_view.call("pick_at", global_pos)
	var t = hit.get("unit")
	# 满员是「看得见的合法区但放不下」，和「这里放不了」要分开提示，
	# 否则玩家会以为是自己拖歪了。
	# 【注意】不能在这里直接写 _hint.text —— 函数末尾的 _refresh() 会把提示
	# 重置成「点手牌出牌…」的常态文案，写早了等于没写（实测 [12] 就是这条）。
	var lane_full_hit: bool = card.type == "unit" and not valid \
		and bool(screen._board_view.call("line_is_full", "player_support"))
	if card.type == "counter":
		# 松手位置决定：还在手牌区（y 偏下）→ 关闭；否则 → 发动。
		# 用户要求「向上拖动控制开和关」，所以判据是纵向位置。
		if global_pos.y < screen.HAND_Y:
			if screen.battle.play_counter(card, "player"):
				screen._say(UiText.tf("counter_armed", [card.display_name, card.cost]))
			else:
				var sheet0 := screen.battle.snapshot()
				var n := int((sheet0.get("counter_count", {}) as Dictionary).get("player", 0))
				if n >= int(sheet0.get("counter_slots", 3)):
					screen._say(UiText.tf("counter_full", [n, int(sheet0.get("counter_slots", 3))]))
				else:
					screen._say(UiText.tf("counter_no_energy", [card.display_name, card.cost]))
		else:
			# 拖回手牌区 = 取消（仅自己的回合 + 全额返还）
			if screen.battle.disarm_counter(card, "player"):
				screen._say(UiText.tf("counter_disarmed", [card.display_name]))
			else:
				screen._say(UiText.t("drag_invalid"))
		screen._drag_card = null
		screen.hand_ctl.call("clear_selection")
		screen._pin_card(null)
		screen._refresh()
		return
	if card.type == "unit" or card.type == "field":
		if valid:
			var drop_pos: int = -1
			if card.type == "unit":
				# 不管松手在哪条线，插位都按我方支援线的横向位置算 ——
				# 玩家拖到前线中部时，单位会插到支援线中间，符合直觉。
				var ln2 := "player_support"
				var di: int = int(screen._board_view.call("drop_index", global_pos, ln2))
				if di >= 0:
					drop_pos = di
			screen._play(card, null, drop_pos)
			# 场地牌没有落点，靠左侧展示栏告诉玩家「已经铺上了」。
			if card.type == "field":
				screen._show_cast(card)
	elif card.type == "order" and valid and not (t is Unit) and not screen._order_needs_target_card(card):
		# 【无目标指令】抽牌 / 获得指挥点 / 全场治疗 这类卡拖到桌面空白处松手即可。
		# 之前这里只认「拖到单位上」，于是这类卡在界面上**永远打不出去**
		# （core 修好了、UI 仍然卡着 —— 两层各有一道门）。
		screen._play(card, null)
		screen.hand_ctl.call("clear_selection")
		screen._pin_card(null)
		screen._refresh()
		return
	elif valid and t is Unit:
		# 【多目标指令】N > 1 时这一下「松手」只是**第 1 个目标**，不立刻出牌：
		# 记下之后进入悬停模式，第 2 个起改成「移动鼠标画箭头 + 左键点击」。
		# 用户原话：「指令第一次指向的时候，箭头绘画应该是按住的时候开始绘画，
		# 松手选定，第二次及以后指向就应该是与单位部署的方式相同」。
		var nt := screen._order_target_n()
		if nt > 1:
			var sheet_m := screen._sheet_with_targets(screen.battle.snapshot())
			if not bool(screen.play_ctl.call("begin_targets", sheet_m, card, nt)):
				screen.play_ctl.call("click_card", sheet_m, card)
				screen.play_ctl.call("begin_targets", sheet_m, card, nt)
			var rm: Dictionary = screen.play_ctl.call("accept_target", sheet_m, t)
			if str(rm.get("action", "")) == "target_collected":
				# 【别把人晾在灰箭头上】收下一个之后场上已经没有别的合法目标时，
				# 继续等下去箭头永远是灰的、点哪都不生效。按已收到的目标收摊。
				screen._multi_card = card
				if screen._multi_legal_targets().is_empty():
					var got0: Array = screen.play_ctl.call("targets_collected")
					screen._multi_card = null
					screen._drag_kind = ""
					screen._drag_card = null
					screen._target_hint = ""
					if screen._hint != null:
						screen._hint.tooltip_text = ""
					screen._drag_layer.call("end")
					screen._drag_layer.visible = false
					screen.play_ctl.call("notify_played")
					screen.hand_ctl.call("clear_selection")
					screen._pin_card(null)
					screen._board_view.call("set_deploy_hint", {})
					var first0: Unit = null
					if not got0.is_empty() and got0[0] is Unit:
						first0 = got0[0]
					if first0 != null:
						screen._play(card, first0)
					screen._refresh()
					return
				var im := int(rm.get("index", 1))
				var tm := int(rm.get("total", 1))
				screen._drag_card = card
				screen._drag_kind = "order_target"
				screen._target_hint = screen._multi_hint(screen._order_effect_name(card, im + 1), im + 1, tm)
				screen._say_text = ""
				screen._gesture_tip("multi_target_hover_tip")
				# 箭头从松手前那一刻的起点续上（_drag_layer 记着最后一次 set_from）。
				screen._enter_hover_mode(screen._drag_layer.call("from_point"))
				screen.hand_ctl.call("clear_selection")
				screen._board_view.call("set_deploy_hint", {})
				screen._refresh()
				return
		var sheet := screen._sheet_with_targets(screen.battle.snapshot())
		var resp: Dictionary = screen.play_ctl.call("click_target", sheet, t)
		var played := false
		if str(resp.get("action", "")) == "play_card":
			screen._play(resp.get("card", null), resp.get("target", null))
			screen.play_ctl.call("notify_played")
			played = true
		if not played:
			# 兜底：controller 状态没同步上时，直接按 core 的合法集合判 ——
			# 松手在合法目标上就该出牌，不能因为 UI 状态机漏了一步而静默失败。
			var legal: Array = screen.battle.legal_targets(card)
			if legal.has(t):
				screen._play(card, t)
				screen.play_ctl.call("notify_played")
	# 指向性部署等待态：箭头保持（_play 里已重新 begin），不能 end。
	if not screen.battle.has_pending_deploy():
		screen._drag_layer.call("end")
		screen._drag_layer.visible = false
	screen.board_ctl.call("cancel")
	screen.hand_ctl.call("clear_selection")
	screen._pin_card(null)
	if screen._board_view != null:
		screen._board_view.call("set_deploy_hint", {})
	screen._refresh()
	# 【必须放在 _refresh 之后】_refresh 会重写 hint 文案，任何「松手后的提示」
	# 都要晚于它写，否则立刻被常态文案盖掉。
	if lane_full_hit:
		screen._say(UiText.t("lane_full"))


## 场上松手（移动 / 攻击 / 技能三选一，由 _drag_kind 决定）。
func _on_drag_released(global_pos: Vector2, _button: int) -> void:
	if screen._deploy_pending or screen._multi_card != null:
		return
	if screen._fx_layer != null:
		screen._fx_layer.call("clear_damage_previews")
	screen._drag_layer.call("end")
	screen._drag_layer.visible = false
	var kind := screen._drag_kind
	var u := screen._drag_unit
	var eid := screen._pending_effect
	screen._drag_kind = ""
	screen._drag_unit = null
	screen._pending_effect = ""
	if u == null:
		screen.board_ctl.call("cancel")
		screen._refresh()
		return

	var valid := screen._drag_valid_for(kind, u, eid, global_pos)
	var hit: Dictionary = screen._board_view.call("pick_at", global_pos)
	var line: String = str(hit.get("line", ""))
	var t = hit.get("unit")
	var tu: Unit = t if t is Unit else null

	# 【提示要延后写】函数末尾的 _refresh() 会把 hint 重写成常态文案，
	# 所以这里只记「该说什么」，等 _refresh 之后统一落地（见函数尾部）。
	var say: String = ""
	if not valid:
		say = UiText.t("drag_invalid")
	else:
		match kind:
			"skill":
				if u.is_hq:
					screen._cast_hq_skill(eid, tu)
				else:
					var before := screen._fx_state()
					if screen.battle.use_unit_active(u, eid, tu):
						screen._animate(before, screen._fx_state(), tu)
						screen._skill_flash(u)
			"unit":
				if tu != null and tu.owner == "enemy":
					screen._attack(u, tu)
				elif global_pos.y >= screen.HAND_Y:
					# 蒙德回手：单位回手牌，下一次部署会重放 on_deploy。
					if screen.battle.recall_unit(u, "player"):
						say = UiText.tf("recall_done", [u.display_name])
				elif line == "front":
					var moves: Array = screen.battle.legal_moves(u)
					for m in moves:
						if typeof(m) == TYPE_ARRAY and m.size() == 2 and str(m[0]) == "front":
							screen._move(u, str(m[0]), int(m[1]))
							break
	screen.board_ctl.call("cancel")
	screen._refresh()
	if say != "":
		screen._say(say)


## 松手时的合法性（独立成函数，因为松手前状态已被清掉）。
func _drag_valid_for(kind: String, u: Unit, eid: String, global_pos: Vector2) -> bool:
	var hit: Dictionary = screen._board_view.call("pick_at", global_pos)
	var line: String = str(hit.get("line", ""))
	var t = hit.get("unit")
	var tu: Unit = t if t is Unit else null
	if kind == "unit":
		if tu != null and tu.owner == "enemy":
			return screen._can_attack(u, tu)
		# 拖到下方手牌区 = 蒙德「回手」（把单位收回手牌，再部署会重放部署特效）。
		# 只有蒙德有这个动作：别的国家拖到手牌区就是「取消」，不产生任何效果。
		if global_pos.y >= screen.HAND_Y:
			return screen._nation_id() == "mondstadt" and screen.battle.can_recall(u, "player")
		return line == "front" and screen._can_move_to_front(u)
	if kind == "skill":
		var e := screen.battle.effect_engine.get_effect(eid)
		var sc := str(e.get("scope", ""))
		if not (sc in ["enemy_unit", "friendly_unit", "ally_unit"]):
			var sk := screen._hq_skill_of(u) if u.is_hq else screen._skill_of(u)
			return not sk.is_empty() and bool(sk.get("ready", false))
		return screen._scope_ok(sc, tu, u.owner, e)
	return false


func _on_blank_clicked() -> void:
	# 【bug 修复】流派技能「等点目标」必须能取消。
	# 提示行写的是「点空地取消」，但这里以前从不清理 _await_style，
	# 于是点歪一次就永久卡在等待态：后续每次点单位都被 _consume_await_style 吃掉，
	# 玩家看到的就是「这个技能死活开不出来，而且场上也点不动了」。
	if screen._await_style != "":
		screen._await_style = ""
		screen._hint.text = ""
		screen._refresh()
		return
	if screen._deploy_pending:
		# 点空地 = 用自动目标结算（等价于「取消但效果不丢」），和 core 的旧行为一致。
		var before := screen._fx_state()
		screen.battle.cancel_pending_deploy()
		screen._deploy_pending = false
		screen._drag_kind = ""
		screen._target_hint = ""
		screen.board_ctl.call("clear_deploy_targets")
		screen._drag_layer.call("end")
		screen._drag_layer.visible = false
		screen._animate(before, screen._fx_state())
	# 指令多目标：点空地取消剩下的目标（已经收下的也一起丢，不出牌）
	if screen._multi_card != null:
		screen._clear_multi()
		screen._say(screen.U("multi_target_cleared"))
	screen._refresh()
	screen.board_ctl.call("cancel")
	screen.play_ctl.call("cancel")
	screen.hand_ctl.call("clear_selection")
	screen._refresh()
