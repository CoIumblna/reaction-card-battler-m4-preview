extends RefCounted
## battle_multi_target.gd —— BattleScreen 的「多目标指定（部署多目标 / 指令多目标 / 钳击搭档）与悬停箭头模式」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 多目标指定：指向性部署（_resolve_deploy_pick / _deploy_* / _finish_deploy_multi）、指令多目标（_collect_multi_target / _clear_multi / _order_effect_name）、
## 钳击搭档（_resolve_pincer_pick）、放弃指定（_abort_targeting）、悬停箭头模式（_enter_hover_mode / _hover_poll / _gesture_tip / _multi_hint）。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_multi = BattleMultiTarget.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


## 指向性部署：玩家点中目标 → 结算部署特效 → 收起箭头。
##
## 【多目标】用户原话要求「分开进行指定」。所以这里不再一次判定就完事，
## 而是每点一下交给 board_controller 记一笔：
##   · 还不够（target_collected）→ 箭头保持、提示切到「第 i+1/N 个」、继续等
##   · 凑齐了（resolve_deploy）→ 才真的调 core
## N == 1 时第一次点击就返回 resolve_deploy，与老路径完全一致。
func _resolve_deploy_pick(target: Unit) -> void:
	if not screen._deploy_pending or screen.battle == null:
		return
	var sheet := screen._sheet_with_targets(screen.battle.snapshot())
	sheet["legal_deploy_targets"] = screen._deploy_legal_targets()
	var resp: Dictionary = screen.board_ctl.call("accept_deploy_target", sheet, target)
	var act := str(resp.get("action", "none"))
	if act == "none":
		# 非法目标：不能把等待态吃掉，也不能把「正在指定」的提示顶掉。
		# 用 _say 而不是直接写 _hint —— _refresh() 会把 _target_hint 贴回去，
		# 直接写等于没写（这条老 bug 在本轮一起修）。
		screen._say(screen.U("deploy_invalid_target"))
		screen._refresh()
		return
	if act == "target_collected":
		var idx := int(resp.get("index", 1))
		var total := int(resp.get("total", 1))
		# 【不能把玩家卡住】下一轮那条特效可能一个合法目标都没有（对方空场 /
		# 我方没有别的单位）。这时没有东西可点，直接把已收的目标交给 core 收摊，
		# 否则玩家会看到一个永远红不起来的箭头、点哪儿都没反应。
		if screen._deploy_legal_targets().is_empty():
			screen._finish_deploy_multi(resp.get("target", target))
			return
		screen._deploy_pending = true
		screen._drag_kind = "deploy_target"
		screen._target_hint = screen._multi_hint(screen._deploy_effect_name(idx + 1), idx + 1, total)
		# 收到一个就清掉上一轮的短反馈，让「正在指定」立刻可见。
		screen._say_text = ""
		# 起点不重新算（新单位没动），只用悬停模式把箭头续上。
		screen._enter_hover_mode(screen._hover_src if screen._hover_src != Vector2.ZERO else screen._deploy_arrow_src())
		screen._refresh()
		return
	var before := screen._fx_state()
	# 【core 缺口】Battle 目前只有 resolve_deploy_target(Unit)：它把 pending 里那批
	# 特效**全部**按这一个目标结算一次，没有「第 i 条特效用第 i 个目标」的接口，
	# 而且它内部还用 effects[0] 的 scope 校验目标 —— 所以 N > 1 时第 2 个目标
	# （scope 往往不同）会被 core 判非法。
	# 这里做前向兼容：core 一旦补上 resolve_deploy_targets(Array)，这一行自动切过去，
	# 界面代码不用再动。缺口清单写在报告里。
	var collected: Array = resp.get("targets", [])
	if collected.is_empty():
		collected = [resp.get("target", target)]
	var ok: bool = false
	if screen.battle.has_method("resolve_deploy_targets"):
		ok = bool(screen.battle.call("resolve_deploy_targets", collected))
	else:
		ok = screen.battle.resolve_deploy_target(collected[0])
	if ok:
		screen._deploy_pending = false
		screen._drag_kind = ""
		screen._target_hint = ""
		if screen._hint != null:
			screen._hint.tooltip_text = ""
		screen.board_ctl.call("clear_deploy_targets")
		screen._drag_layer.call("end")
		screen._drag_layer.visible = false
		screen._animate(before, screen._fx_state(), target)
		screen._hint.text = ""
	else:
		screen._hint.text = screen.U("deploy_invalid_target")
	screen._refresh()


# ================================================================ 多目标指向（悬停 + 点击）
#
# 两种手势、一个箭头：
#   · 指令卡**第 1 个**目标：按住拖动就开始画（drag_layer.begin），松手选定
#   · 部署 / 指令**第 2 个起**：松手之后卡已落桌，鼠标一动就画（begin_hover），
#     左键点一下选定
# 差别只在「谁在驱动 update_to()」：前者是 drag_moved 信号，后者是 _process 轮询。
# 箭头层本身只有 begin / begin_hover / update_to / end 四个入口，长得一模一样。

## 这次部署要指定几个目标。>0 用外部的，==0 表示自动推。
func _deploy_target_n() -> int:
	if screen.deploy_target_count > 0:
		return screen.deploy_target_count
	# 只有「指向某个单位」的特效才需要玩家点；damage(all_enemy) 之类不要。
	# 复用 _deploy_effect_scopes()，两处判据不许出现第二份（会漂移）。
	return maxi(1, screen._deploy_effect_scopes().size())


## 这次指令要指定几个目标。
##   · 默认（order_target_count == 1）→ 按这张卡的 effect 树自动推：core 的
##     order_target_slots(card) 有几个槽就选几个（enemy 侧 + friendly 侧 → 2；
##     同 scope 的多段只算 1；不需要指向的卡 → 1，走旧的单目标/无目标路径）。
##   · 外部显式设过 >1（测试 / 脚本 / 教程：set_order_target_count(2)）→ 仍按设的值。
##     老测试 ui_multi_target_arrow_test.gd 的 B 段就是靠这条：它给一张单槽伤害指令
##     硬设 2 个目标，仍要能进入「第 2 个起点击」的等待态并打完。
func _order_target_n(card: Card = null) -> int:
	var explicit: int = maxi(1, screen.order_target_count)
	if explicit > 1:
		return explicit
	if card == null:
		card = screen._drag_card if screen._drag_card != null else screen._multi_card
	if card == null or card.type != "order" or screen.battle == null:
		return 1
	return maxi(1, _order_slots(card).size())


## 指令卡的目标槽（单一真源在 core：Battle.order_target_slots）。
## 返回 [{"scope","name","hq_unsafe"}]，按描述顺序（scope 首次出现）。
func _order_slots(card: Card) -> Array:
	if card == null or screen.battle == null:
		return []
	if not screen.battle.has_method("order_target_slots"):
		return []
	var s = screen.battle.call("order_target_slots", card)
	return s as Array if s is Array else []


## 第 slot_idx 个槽（越界夹到最后一个：显式 set_order_target_count 超过槽数时沿用唯一槽）。
func _order_slot_at(card: Card, slot_idx: int) -> Dictionary:
	var slots := _order_slots(card)
	if slots.is_empty():
		return {}
	var k: int = clampi(slot_idx, 0, slots.size() - 1)
	var v = slots[k]
	return v as Dictionary if v is Dictionary else {}


## 指令卡第 slot_idx 个槽的合法目标（core 按该槽 scope 的合法集：活着 + 阵营 + HQ 禁区）。
## 旧实现用 play_ctl.highlight()（core.legal_targets，只看 card.target）→ 第 2 个槽
## （另一侧 scope）的合法集整个是错的。现在两个槽各用 core 的 order_slot_targets。
func _order_slot_legal_targets(card: Card, slot_idx: int = 0) -> Array:
	var out: Array = []
	if card == null or screen.battle == null:
		return out
	var slots := _order_slots(card)
	if slots.is_empty():
		return out
	if not screen.battle.has_method("order_slot_targets"):
		return out
	# 先夹到有效槽再问 core：显式 set_order_target_count 超过槽数时（老测试的 2 目标单槽卡）
	# 第 2 轮仍沿用唯一那个槽的 scope，不能拿越界的 1 号槽去问（core 会返回空集）。
	var k: int = clampi(slot_idx, 0, slots.size() - 1)
	var arr = screen.battle.call("order_slot_targets", card, k)
	if arr is Array:
		out = (arr as Array).duplicate()
	return out


## 把「当前槽的合法目标」塞进 sheet["legal_targets"][card]，交给 play_controller 校验/记账。
## controller 只认 sheet 给的那份集合；多 scope 指令每个槽的合法集不同，
## 不能再用只按 card.target 算的旧表（否则第 2 个槽点对了也会被判非法）。
func _order_slot_sheet(card: Card, slot_idx: int = 0) -> Dictionary:
	var sheet := screen._sheet_with_targets(screen.battle.snapshot())
	var table: Dictionary = sheet.get("legal_targets", {}) as Dictionary
	table[card] = _order_slot_legal_targets(card, slot_idx)
	sheet["legal_targets"] = table
	return sheet


## 外部（AI / 教程 / 将来的 core）设置本局的部署目标个数。
## 传 0 = 按 core 的 pending_deploy.effects 自动推。
func set_deploy_target_count(n: int) -> void:
	screen.deploy_target_count = n


func set_order_target_count(n: int) -> void:
	screen.order_target_count = maxi(1, n)


## 箭头起点：刚部署的那个单位的中心（拿不到就退回屏幕中央）。
## 注意必须在 _refresh() 之后取 —— unit_center() 查的是 board_view 的显示序列表。
func _deploy_arrow_src() -> Vector2:
	if screen.battle == null or not screen.battle.has_pending_deploy():
		return Vector2(640.0, 400.0)
	var src: Unit = (screen.battle.pending_deploy as Dictionary).get("unit")
	if src == null:
		return Vector2(640.0, 400.0)
	var p: Vector2 = screen._board_view.call("unit_center", src,
		(screen.battle.snapshot().get("lines", {}) as Dictionary))
	return p if p != Vector2.ZERO else Vector2(640.0, 400.0)


## 部署这一轮该点的目标（第几个 = deploy_got.size()）。
##
## 【为什么不能只用 core 的 pending_deploy_targets()】
## 它只按 `effects[0]` 的 scope 算（见 battle.gd 的注释），而真实数据里有 8 张单位
## 的两条部署特效 scope 不同（例如 a021「冰萤附身」是友军、「霜封」是敌军）。
## 拿 effects[0] 的集合去点第 2 个目标，玩家会看到「敌军永远灰箭头」。
## 所以每一轮按「这一轮那条特效」的 scope 重新算 —— 用的是本文件已有的
## _scope_ok()，和 core 的 legal_targets 是同一套判据，没有新造规则。
func _deploy_effect_scopes() -> Array:
	var out: Array = []
	if screen.battle == null or not screen.battle.has_pending_deploy():
		return out
	for e in ((screen.battle.pending_deploy as Dictionary).get("effects", []) as Array):
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var sc := str((e as Dictionary).get("scope", ""))
		if sc in ["enemy_unit", "friendly_unit", "ally_unit"]:
			out.append(e)
	return out


## 当前轮次（deploy_got.size() 起）对应的那条特效；越界返回 {}。
func _deploy_current_effect() -> Dictionary:
	var effs := screen._deploy_effect_scopes()
	var i: int = int((screen.board_ctl.get("deploy_got") as Array).size())
	if i < 0 or i >= effs.size():
		return {}
	return effs[i]


## 部署的合法目标集合：按当前这条特效的 scope 算，再扣掉已经选过的。
func _deploy_legal_targets() -> Array:
	var out: Array = []
	if screen.battle == null or not screen.battle.has_pending_deploy():
		return out
	var e := screen._deploy_current_effect()
	if e.is_empty():
		return out
	var src: Unit = (screen.battle.pending_deploy as Dictionary).get("unit")
	if src == null:
		return out
	var scope := str(e.get("scope", ""))
	var want_enemy := scope == "enemy_unit"
	var got: Array = screen.board_ctl.get("deploy_got")
	for u in screen.battle.units_on_board("enemy" if want_enemy else "player"):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		if got.has(u):
			continue
		if not screen._scope_ok(scope, u, str(src.owner), e):
			continue
		out.append(u)
	return out


## 指令多目标当前槽还剩哪些合法目标（按当前槽 scope 的合法集，减去已选的）。
func _multi_legal_targets() -> Array:
	var out: Array = []
	if screen._multi_card == null or screen.battle == null:
		return out
	var got: Array = screen.play_ctl.call("targets_collected")
	var idx: int = mini(got.size(), maxi(0, screen._order_target_n(screen._multi_card) - 1))
	var all_t: Array = _order_slot_legal_targets(screen._multi_card, idx)
	for u in all_t:
		if not got.has(u):
			out.append(u)
	return out


## 进入悬停模式：箭头立刻出现，终点由 _hover_poll() 每帧喂。
func _enter_hover_mode(src: Vector2) -> void:
	if screen._drag_layer == null:
		return
	screen._hover_src = src
	screen._drag_layer.call("begin_hover", src)
	screen._drag_layer.visible = true


## 每帧按鼠标位置重画箭头（只在「等目标」的两种状态下工作）。
func _hover_poll() -> void:
	if screen._drag_layer == null or screen._board_view == null:
		return
	if not screen._deploy_pending and screen._multi_card == null and not screen._pincer_pending:
		return
	if not bool(screen._drag_layer.call("is_active")):
		return
	var gp := screen._mouse_global()
	var hit: Dictionary = screen._board_view.call("pick_at", gp)
	var t = hit.get("unit")
	var target: Unit = t if t is Unit else null
	# 钳击等搭档时，合法集合是 core 给的 pincer_targets
	var legal: Array = []
	if screen._pincer_pending:
		legal = screen.battle.call("pincer_targets", "player")
	elif screen._deploy_pending:
		legal = screen._deploy_legal_targets()
	else:
		legal = screen._multi_legal_targets()
	screen._drag_layer.call("update_to", gp, target != null and legal.has(target))
	# 悬浮伤害预览（A7）复用同一条鼠标位置，玩家能边挑边看要掉多少血。
	screen._update_damage_preview(gp)


## 手势说明：挂到提示行的 tooltip 上（鼠标停一下就能看到），不进 _hint.text。
## 讲清「这一次该按住还是该悬停」，但不抢「正在指定：X（i/N）」这条常驻提示的位置。
func _gesture_tip(key: String) -> void:
	if screen._hint == null:
		return
	screen._hint.tooltip_text = screen.U(key)


## 部署多目标收摊（凑齐 / 下一轮没得选两种情况共用）。
func _finish_deploy_multi(last_target) -> void:
	if screen.battle == null:
		return
	var before := screen._fx_state()
	var collected: Array = screen.board_ctl.get("deploy_got")
	if collected.is_empty() and last_target is Unit:
		collected = [last_target]
	var ok: bool = false
	if screen.battle.has_method("resolve_deploy_targets"):
		ok = bool(screen.battle.call("resolve_deploy_targets", collected))
	elif not collected.is_empty():
		ok = screen.battle.resolve_deploy_target(collected[0])
	screen._deploy_pending = false
	screen._drag_kind = ""
	screen._target_hint = ""
	if screen._hint != null:
		screen._hint.tooltip_text = ""
	screen.board_ctl.call("clear_deploy_targets")
	if screen._drag_layer != null:
		screen._drag_layer.call("end")
		screen._drag_layer.visible = false
	if not ok:
		# core 拒了（多目标目前只认 effects[0] 的 scope，见上面的缺口说明）：
		# 必须让它把 pending 落定，否则 core 里永远留着一份 pending_deploy，
		# 之后任何一次拖拽都会被「还有待选目标」的判断搅乱。
		screen.battle.cancel_pending_deploy()
	screen._animate(before, screen._fx_state(), last_target if last_target is Unit else null)
	screen._refresh()
	if not ok:
		screen._say(screen.U("deploy_invalid_target"))


## 多槽指令：收下第 1 个目标（拖拽松手 / 「点牌→点目标」两条路共用）。
## 返回 true = 已接住：还没凑齐就进入「第 2 个起悬停点击」等待态；凑齐/收摊则已出牌。
## 返回 false = 没接（不是多槽卡 / 第 1 个目标不在槽 0 的合法集里 / 状态机没同步上），
##            调用方交回原来的单目标路径处理。
func _order_multi_first(card: Card, first_target: Unit, from_point: Vector2 = Vector2.ZERO) -> bool:
	if card == null or first_target == null or screen.battle == null:
		return false
	var nt := _order_target_n(card)
	if nt <= 1:
		return false
	var sheet_m := _order_slot_sheet(card, 0)
	if not bool(screen.play_ctl.call("begin_targets", sheet_m, card, nt)):
		screen.play_ctl.call("click_card", sheet_m, card)
		if not bool(screen.play_ctl.call("begin_targets", sheet_m, card, nt)):
			return false
	var rm: Dictionary = screen.play_ctl.call("accept_target", sheet_m, first_target)
	var act := str(rm.get("action", "none"))
	if act == "none":
		# 第 1 个目标不在槽 0 的合法集里（点错阵营）：交回调用方（旧路径会给出「非法目标」的样子，
		# 或者兜底判一次 legal_targets），这里不留半截等待态。
		screen.play_ctl.call("cancel")
		return false
	if act == "play_card":
		# 只有 nt == 1 才会第一次就凑齐，而上面已经挡掉了；保底按已收集目标出牌。
		var tg: Array = rm.get("targets", [first_target])
		if tg.is_empty():
			tg = [first_target]
		screen._clear_multi()
		screen._play(card, first_target, -1, tg)
		screen.play_ctl.call("notify_played")
		screen.hand_ctl.call("clear_selection")
		screen._refresh()
		return true
	# target_collected：还差至少一个目标 → 进入悬停点击等待态
	screen._multi_card = card
	screen._drag_card = card
	screen._drag_kind = "order_target"
	screen.hand_ctl.call("clear_selection")
	screen._board_view.call("set_deploy_hint", {})
	var got0: Array = screen.play_ctl.call("targets_collected")
	# 【别把人晾在灰箭头上】下一轮那个槽可能一个合法目标都没有（例如我/敌方场上
	# 没有可指向的人）。这时没有东西可点，直接把已收集的目标交给 core 收摊，
	# 缺的槽由 core 走自动目标 —— 不能停在永远灰的箭头上。
	if got0.size() < nt and _multi_legal_targets().is_empty():
		screen._clear_multi()
		screen._play(card, first_target, -1, got0)
		screen.play_ctl.call("notify_played")
		screen.hand_ctl.call("clear_selection")
		screen._pin_card(null)
		screen._refresh()
		return true
	var im := int(rm.get("index", 1))
	var tm := int(rm.get("total", 1))
	screen._target_hint = screen._multi_hint(screen._order_effect_name(card, im + 1), im + 1, tm)
	screen._say_text = ""
	screen._gesture_tip("multi_target_hover_tip")
	screen._enter_hover_mode(from_point)
	screen._refresh()
	return true


## 指令多目标：收下一个目标（第 2 个起，左键点击）。
func _collect_multi_target(target: Unit) -> void:
	var card := screen._multi_card
	if card == null or screen.battle == null:
		screen._clear_multi()
		return
	# 当前要收的是第几个槽 = 已收集数（0 起；越界由 _order_slot_at 夹到最后一个）。
	var got_before: Array = screen.play_ctl.call("targets_collected")
	var slot_idx: int = got_before.size()
	var sheet := _order_slot_sheet(card, slot_idx)
	var r: Dictionary = screen.play_ctl.call("accept_target", sheet, target)
	var act := str(r.get("action", "none"))
	if act == "none":
		screen._say(screen.U("deploy_invalid_target"))
		screen._refresh()
		return
	if act == "target_collected":
		var idx := int(r.get("index", 1))
		var total := int(r.get("total", 1))
		# 下一轮没有合法目标 → 按已收集的目标收摊（缺的槽 core 走自动目标）。
		if idx < total and screen._multi_legal_targets().is_empty():
			var got: Array = screen.play_ctl.call("targets_collected")
			var first: Unit = null
			if not got.is_empty() and got[0] is Unit:
				first = got[0]
			screen._clear_multi()
			if first != null:
				screen._play(card, first, -1, got)
				screen.play_ctl.call("notify_played")
				screen.hand_ctl.call("clear_selection")
			screen._refresh()
			return
		screen._target_hint = screen._multi_hint(screen._order_effect_name(card, idx + 1), idx + 1, total)
		screen._say_text = ""
		screen._enter_hover_mode(screen._hover_src if screen._hover_src != Vector2.ZERO else screen._drag_layer.call("from_point"))
		screen._refresh()
		return
	# 凑齐了：把按槽顺序收集到的全部目标交给 core（targets[i] → 第 i 个槽的 scope）。
	var targets: Array = r.get("targets", [])
	if targets.is_empty():
		targets = [target]
	var first_t: Unit = target
	if targets[0] is Unit:
		first_t = targets[0]
	screen._clear_multi()
	screen._play(card, first_t, -1, targets)
	screen.play_ctl.call("notify_played")
	screen.hand_ctl.call("clear_selection")
	screen._refresh()


## 收尾：清掉「指令多目标」的全部中间态（不动 core，因为还没出牌）。
func _clear_multi() -> void:
	screen._multi_card = null
	screen._target_hint = ""
	if screen._hint != null:
		screen._hint.tooltip_text = ""
	if screen._drag_kind == "order_target":
		screen._drag_kind = ""
		screen._drag_card = null
	if screen._drag_layer != null:
		screen._drag_layer.call("end")
		screen._drag_layer.visible = false
	screen.play_ctl.call("cancel")


## 放弃当前的目标指定（玩家去拖别的牌 / 拖场上单位、或点空白）。
##
## 【为什么要放弃而不是「一律不接」】等待目标期间如果把手势全部吞掉，玩家就
## 被锁在「只能点目标」这一种操作里：想反悔、想先做别的，都没有出口
## （tools/drag_check.gd 的 [7] 就是这么红的：上一步的指向性部署还没选完，
## 后面每一次拖动都被挡）。这里改成「另起一个手势 = 放弃这次指定」，
## 与拖回手牌取消的口径一致，并且会明确告诉玩家。
func _abort_targeting(notice_key: String = "") -> void:
	var had: bool = screen._deploy_pending or screen._multi_card != null or screen._pincer_pending
	screen._deploy_pending = false
	if screen._pincer_pending:
		screen._pincer_pending = false
		if screen.battle != null and screen.battle.has_method("cancel_pincer"):
			screen.battle.call("cancel_pincer")
	if screen._multi_card != null or screen._drag_kind == "order_target":
		screen._clear_multi()
	else:
		screen.board_ctl.call("clear_deploy_targets")
		if screen.battle != null and screen.battle.has_pending_deploy():
			screen.battle.cancel_pending_deploy()
	screen._multi_card = null
	screen._target_hint = ""
	if screen._hint != null:
		screen._hint.tooltip_text = ""
	if screen._drag_layer != null:
		screen._drag_layer.call("end")
		screen._drag_layer.visible = false
	if screen._drag_kind == "deploy_target":
		screen._drag_kind = ""
	if had and notice_key != "":
		screen._say(screen.U(notice_key))


## 【钳击】玩家点了一个候选搭档。
## 合法就建链并收摊；不合法（点错了不是候选的单位）就只提示一句、
## 保持等待态 —— 点错不应该把整个钳击机会没掉。
func _resolve_pincer_pick(u: Unit) -> void:
	if screen.battle == null or u == null:
		return
	var cands: Array = screen.battle.call("pincer_targets", "player")
	if not cands.has(u):
		screen._say(screen.U("pincer_invalid_target"))
		screen._refresh()
		return
	var pu = screen.battle.call("pincer_pending_unit", "player")
	var ok: bool = false
	if pu != null and screen.battle.has_method("set_pincer_partner_unit"):
		ok = bool(screen.battle.call("set_pincer_partner_unit", pu, u))
	if not ok:
		screen._say(screen.U("pincer_invalid_target"))
		screen._refresh()
		return
	screen._pincer_pending = false
	screen._drag_kind = ""
	screen._target_hint = ""
	if screen._hint != null:
		screen._hint.tooltip_text = ""
	if screen._drag_layer != null:
		screen._drag_layer.call("end")
		screen._drag_layer.visible = false
	screen._say(screen.U("pincer_linked"))
	screen._refresh()


## 「正在指定：<特效名>（第 i/N 个目标）」—— 每次都告诉玩家本轮生效的是哪条特效。
func _multi_hint(effect_name: String, index: int, total: int) -> String:
	return UiText.tf("multi_target_pick", [effect_name, index, total])


## 部署 pending 里第 i 条（1 起）需要指向的特效名；越界退回第一条/空串。
func _deploy_effect_name(i: int) -> String:
	if screen.battle == null or not screen.battle.has_pending_deploy():
		return ""
	var effs: Array = (screen.battle.pending_deploy as Dictionary).get("effects", [])
	var names: Array = []
	for e in effs:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		if str((e as Dictionary).get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]:
			names.append(str((e as Dictionary).get("name", "")))
	if names.is_empty():
		return ""
	var k: int = clampi(i - 1, 0, names.size() - 1)
	return str(names[k])


## 指令卡第 i 个槽（1 起）的特效名。
## 【旧实现的坑】它只遍历 card.abilities —— 而新卡池的指令卡 abilities 是空的，
## 效果 id 在 card.effect 里，且第二段在 also 子效果里（多数连 name 都没写）。
## 现在直接取 core 的 order_target_slots：每个槽的名字（自己 name → 主效果 name → 卡名）。
## 越界夹到最后一个（显式 set_order_target_count 超过槽数的老测试仍拿到同一个名字）。
func _order_effect_name(card: Card, i: int) -> String:
	if card == null:
		return ""
	var slots := _order_slots(card)
	if slots.is_empty():
		return card.display_name
	var k: int = clampi(i - 1, 0, slots.size() - 1)
	var nm := str((slots[k] as Dictionary).get("name", ""))
	return nm if nm != "" else card.display_name
