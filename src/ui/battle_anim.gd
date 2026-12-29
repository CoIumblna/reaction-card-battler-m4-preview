extends RefCounted
## battle_anim.gd —— BattleScreen 的「动作落地与动画对账（_play / _attack / _move / _animate）」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 动作落地与动画对账：_play / _play_order_fx / _order_fx_kind / _move / _attack / _animate / _fx_state 对账、
## 反应名表 _load_reaction_names、回合横幅、技能形态判定。动作顺序仍是「拍 before → core 改数据 → 拍 after → 对账出动画」。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_anim = BattleAnim.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


## 回合归属变了就滑一个横幅出来（KARDS 里是「你的回合 / 对手回合」那种大提示）。
func _check_turn_banner(sheet: Dictionary) -> void:
	var owner := str(sheet.get("turn_owner", ""))
	var turn_no := int(sheet.get("turn", 0))
	if owner == "" or bool(sheet.get("is_over", false)):
		return
	if owner == screen._last_turn_owner and turn_no == screen._banner_shown_turn:
		return
	screen._last_turn_owner = owner
	screen._banner_shown_turn = turn_no
	if screen._fx_layer == null:
		return
	# 第一帧（开局）不播，避免一进战斗就糊一条横幅
	if turn_no <= 1 and not bool(sheet.get("opening_phase", false)):
		return
	# demo 模式下双方都自动打，横幅会一张接一张糊满屏幕
	if screen._demo:
		return
	if owner == "player":
		screen._fx_layer.call("banner", UiText.t("fx_turn_player"), UiTheme.OK)
	else:
		screen._fx_layer.call("banner", UiText.t("fx_turn_enemy"), UiTheme.ERR)


## 反应名表：{反应名字符串: 反应名字符串}，只为了在日志里认出「蒸发/超载」这些词。
## 从数据表读，界面里不出现任何反应名 —— 加/改反应不用动界面。
func _load_reaction_names() -> void:
	screen._reaction_names.clear()
	var d: Dictionary = DataLoader.load_json("res://data/tables/reactions.json")
	var rs = d.get("reactions", {})
	if typeof(rs) != TYPE_DICTIONARY:
		return
	for key in rs.keys():
		var one = rs[key]
		if typeof(one) != TYPE_DICTIONARY:
			continue
		var nm := str(one.get("name", ""))
		if nm != "":
			screen._reaction_names[nm] = nm


# ================================================================ 动作落地
#
# 所有动作都是这个顺序：**先拍 before → 让 core 改数据 → 拍 after → 拿两份对账出动画**。
# 动画永远在数据落地之后，所以被打断/关掉也不会留下半截状态。

func _play(card: Card, target: Unit, at_pos: int = -1, targets: Array = []) -> void:
	if card == null:
		return
	screen._pin_card(null)   # 牌已经出去了，牌效预览随之收起
	var before := screen._fx_state()
	# 【第三十七轮】出牌瞬间的飞卡：起点必须赶在 core 改数据 / _refresh 重排手牌之前取，
	# 那一刻手牌节点还停在玩家刚点起 / 拖出的那张牌上（before.sheet.hand 与 _hand_view._cards 同序）。
	var sheet0: Dictionary = before.get("sheet", {})
	var fly_from := _hand_card_fx_pos(card, sheet0.get("hand", []))
	if card.type == "unit":
		screen.battle.play_card(card, screen.battle.player, at_pos)
	else:
		# 【多目标指令】targets 按 order_target_slots(card) 的槽顺序给（target 仍是旧的主目标参数）。
		# 旧调用不传 targets → 空数组 → play_card 走原来的单目标路径，一个字节不变。
		screen.battle.play_card(card, target, at_pos, targets)
	var after := screen._fx_state()
	screen._animate(before, after, target)
	_play_card_fly(card, before, after, fly_from)
	AudioBus.instance().play("card_play")
	# 【A6 特色指令特效】指令卡不再只是「左侧竖一张牌 + 数字飘一下」。
	# 按「元素 + 作用范围」挑一个战场级大特效：全屏轰炸 / 陨石 / 雷暴 / 潮涌 /
	# 地震 / 暴雪 / 通用爆闪。地毯式轰炸是用户点名要的（7 架机影 + 10 颗炸弹）。
	if card.type == "order" or card.type == "counter":
		screen._play_order_fx(card, target)
	# 指向性部署第二段：若 core 留下待选目标，进入「点目标」状态，画箭头等点击。
	if screen.battle.has_pending_deploy():
		# 没有合法目标（敌方空场）时不能卡在等待态：立刻用自动目标结算。
		if (screen.battle.pending_deploy_targets() as Array).is_empty():
			screen.battle.cancel_pending_deploy()
			screen._refresh()
			return
		screen._deploy_pending = true
		screen._drag_kind = "deploy_target"
		var n := screen._deploy_target_n()
		screen.board_ctl.call("begin_deploy_targets", n)
		# 【必须先把新单位排进 board_view 再取坐标】
		# unit_center() 查的是 board_view 内部的显示顺序表，只有 refresh() 之后
		# 才有这个单位；早一步取会拿到 Vector2.ZERO，箭头就不会 begin ——
		# 用户报的「指向性部署看不到红色箭头，但效果能打出」正是这个。
		screen._refresh()
		var src_pos := screen._deploy_arrow_src()
		# 单目标沿用老文案（老行为一个字不改）；多目标才换成「第 i/N 个」。
		if n > 1:
			screen._target_hint = screen._multi_hint(screen._deploy_effect_name(1), 1, n)
			# 手势说明走 tooltip / 战报，**绝不走 _say**：
			# _say 是 2.6 秒的短反馈，会把「正在指定：X（1/3）」这条常驻提示顶掉，
			# 而用户明确要求「每次指定应当提示本次生效的是哪个指向特效」。
			screen._gesture_tip("multi_target_hover_tip")
		else:
			screen._target_hint = screen.U("deploy_pick_target") % screen._deploy_effect_name(1)
		# 【悬停即画】部署是「先松手落桌、再挑目标」，所以此刻根本没有按下状态：
		# 箭头只能进入悬停模式，由 _process 每帧按鼠标位置重画。
		screen._enter_hover_mode(src_pos)
		screen._refresh()
		return
	# 【钳击】部署出来的单位带 pincer 词条 → core 挂起一个「待指定搭档」。
	# 与上面同理：没有可选的搭档就立刻收摊，不能把玩家卡在等待态。
	if screen.battle.has_method("pincer_needs_target") and bool(screen.battle.call("pincer_needs_target", "player")):
		var cands: Array = screen.battle.call("pincer_targets", "player")
		if cands.is_empty():
			screen.battle.call("cancel_pincer")
			screen._refresh()
			return
		screen._pincer_pending = true
		screen._drag_kind = "pincer_target"
		screen._refresh()
		var p_src := screen._deploy_arrow_src()
		screen._target_hint = screen.U("pincer_pick_target")
		screen._gesture_tip("multi_target_hover_tip")
		screen._enter_hover_mode(p_src)
		return
	screen._refresh()


## 这张手牌此刻在屏幕上的「可见中心」（演出层坐标）；找不到对应节点返回 Vector2.ZERO。
##
## 【为什么读 hand_view 的 _cards 而不是给 _play 加参数】
## _play() 的签名被 battle_input / battle_targeting / battle_multi_target / 测试多处调用，不能改；
## hand_view.refresh() 按 sheet.hand 的下标建 _cards（一一对应），所以拿「牌对象在 before 快照
## hand 里的下标」即可反查到出牌前那一张手牌的节点，不改手牌状态、不新增信号。
## 牌面带底边中心缩放 + 扇形旋转 + 悬停/选中抬升，所以直接乘节点自己的全局变换，不手算 offset。
func _hand_card_fx_pos(card: Card, hand: Array) -> Vector2:
	if card == null or screen._hand_view == null or not is_instance_valid(screen._hand_view):
		return Vector2.ZERO
	var idx: int = hand.find(card)
	if idx < 0:
		return Vector2.ZERO
	var nodes = screen._hand_view.get("_cards")
	if typeof(nodes) != TYPE_ARRAY or idx >= (nodes as Array).size():
		return Vector2.ZERO
	var v = (nodes as Array)[idx]
	if not is_instance_valid(v) or not (v is Control):
		return Vector2.ZERO
	var ctl: Control = v as Control
	var local_center := Vector2(CardView.CARD_W * 0.5, CardView.CARD_H * 0.5)
	return screen._to_fx(ctl.get_global_transform() * local_center)


## 【第三十七轮】出牌成功那一刻的飞卡：把 fx_layer.card_fly 从 mechanic_lab 接进真对局。
##
##   · 起点：_hand_card_fx_pos（出牌前那张手牌节点的可见中心）；拿不到（还没 refresh 出手牌排布）
##     才退到手牌区中心（HAND_Y / HAND_H）。
##   · 落点按牌型分流，一次出牌只飞一张，不跟现有演出叠在同一条路上：
##       - 单位卡 → after 快照里新上场的那个单位（同 id、owner=player）的棋盘落点；
##         小卡影先飞过去，_animate 的 card_drop / deploy_nation 接着在落点做落地 + 国家特效。
##       - 指令 / 场地卡 → 指令展示窗中心（battle_cast._animate_cast_in 滑入的那个 CAST_* 区域）；
##         战场上的效果仍由 order_fx 负责，飞影只走「手牌 → 展示窗」这一路，不重复轰炸战场。
##   · 条件：core 真的把这张牌打出去了（before.hand 有、after.hand 没有）；出牌失败 / 牌不在手牌里 /
##     动画关闭（fx.is_enabled() 为 false）/ 取不到落点 → 不播。
## 不 await、不写 core、不改数据：只读两份快照、手牌节点坐标和 CAST 常量，立刻返回。
func _play_card_fly(card: Card, before: Dictionary, after: Dictionary, fly_from: Vector2) -> void:
	if card == null or screen._fx_layer == null:
		return
	if not bool(screen.fx.call("is_enabled")):
		return
	var bsheet: Dictionary = before.get("sheet", {})
	var asheet: Dictionary = after.get("sheet", {})
	var bhand: Array = bsheet.get("hand", [])
	var ahand: Array = asheet.get("hand", [])
	if not bhand.has(card) or ahand.has(card):
		return
	var col: Color = UiTheme.element_color(str(card.element))
	if fly_from == Vector2.ZERO:
		# 兜底：拿不到手牌节点（例如 _play 被直接调用、手牌排布还没 refresh）→ 手牌区中心。
		fly_from = screen._to_fx(Vector2(640.0, screen.HAND_Y + screen.HAND_H * 0.5))
	var fly_to := Vector2.ZERO
	if card.type == "unit":
		var before_units: Array = screen._units_in(before.get("lines", {}))
		var fallback := Vector2.ZERO
		for au in screen._units_in(after.get("lines", {})):
			if au.is_hq or before_units.has(au):
				continue
			if fallback == Vector2.ZERO:
				fallback = screen._unit_fx_pos(au, after)
			if str(au.id) == str(card.id) and au.owner == "player":
				fly_to = screen._unit_fx_pos(au, after)
				break
		if fly_to == Vector2.ZERO:
			fly_to = fallback
	elif card.type == "order" or card.type == "field":
		# 展示窗中心：与 battle_layout 建窗 / battle_cast._animate_cast_in 用同一组 CAST_* 常量。
		fly_to = screen._to_fx(Vector2(
			screen.CAST_X + screen.CAST_W * 0.5,
			screen.CAST_Y + screen.CAST_H * 0.5))
	if fly_to == Vector2.ZERO or fly_to.distance_to(fly_from) < 1.0:
		return
	screen._fx_layer.call("card_fly", fly_from, fly_to, col)


## 指令卡的战场级特效。矩形取「敌方三条阵线的包围盒」（AOE）或目标单位所在格。
func _play_order_fx(card: Card, target: Unit) -> void:
	if screen._fx_layer == null or card == null:
		return
	var kind := screen._order_fx_kind(card)
	if kind == "":
		return
	var col: Color = UiTheme.element_color(str(card.element))
	var rect := Rect2()
	# 先看这条指令是不是打全场的（scope 里有 all_enemy / all_friendly）
	var eng := EffectEngine.new()
	eng.load_from_file()
	var aoe := false
	for aid in card.abilities:
		var e: Dictionary = eng.get_effect(str(aid))
		if str(e.get("scope", "")) in ["all_enemy", "all_friendly"]:
			aoe = true
			break
	if aoe:
		var sheet := screen.battle.snapshot()
		var lines: Dictionary = sheet.get("lines", {})
		var minp := Vector2(1e9, 1e9)
		var maxp := Vector2(-1e9, -1e9)
		for line in screen._layout_lines():
			for u in screen._units_of_line(lines, str(line)):
				if u == null or u.is_hq:
					continue
				var p: Vector2 = screen._unit_fx_pos(u, {"sheet": sheet, "lines": lines})
				if p == Vector2.ZERO:
					continue
				minp = Vector2(minf(minp.x, p.x), minf(minp.y, p.y))
				maxp = Vector2(maxf(maxp.x, p.x), maxf(maxp.y, p.y))
		if minp.x < 1e8:
			rect = Rect2(minp - Vector2(70, 60), (maxp - minp) + Vector2(140, 120))
	if rect.size.x < 4.0 and target != null:
		var tp: Vector2 = screen._unit_fx_pos(target, screen._fx_state())
		if tp != Vector2.ZERO:
			rect = Rect2(tp - Vector2(90, 70), Vector2(180, 140))
	screen._fx_layer.call("order_fx", screen._to_fx_rect(rect), kind, col)


## 指令 → 战场特效形态。判定顺序：名字点名（轰炸）> 元素 > 通用。
##
## 【为什么带国家前缀】用户要求「特效要有国家特色」，而 fx_layer 的 6 种 order 形态
## 是按元素分的（火=陨石、雷=雷暴…），同一个元素在七国长得一模一样。
## 现在返回 "<nation>:<shape>"：shape 决定「放什么动作」，nation 决定「用哪国的形状语言」。
## fx_layer.order_fx() 会先剥掉冒号前半段、按 shape 挑动作，再用 nation 换形状。
## nation 为空（无国籍卡）/ 不在七国内时退回纯 shape，行为和以前完全一样。
const ORDER_NATIONS := ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]

func _order_fx_kind(card: Card) -> String:
	var shape := "generic"
	# 【为什么不再按卡名 contains「轰炸/地毯」判定】
	# 那是一条中文字符串字面量，`tools/ui_check.ps1` [3] 会判红（UI 里不许硬编码中文），
	# 而且它只认得卡名带这两个词的卡 —— 数据里其实**一张都没有**
	# （"轰炸机"是单位卡 bomber，不是指令）。真正该触发地毯式轰炸的是
	# **「对所有敌方单位造成伤害」这一类**：数据里 9 张（o003 / o062 / ao112 / ao204 /
	# ao210 / nx08 / nx15 / nx23 / nx28）。改成读数值判据，既过 lint 又覆盖全部 9 张。
	if screen._is_all_enemy_damage(card):
		shape = "carpet_bomb"
	else:
		match str(card.element):
			"fire":
				shape = "meteor"
			"lightning":
				shape = "storm"
			"water":
				shape = "tide"
			"geo":
				shape = "quake"
			"ice":
				shape = "blizzard"
			"wind", "dendro":
				shape = "storm"
	var nat := str(card.nation)
	if ORDER_NATIONS.has(nat):
		return nat + ":" + shape
	return shape


## 这张指令卡是不是「地毯式轰炸」型（对所有敌方单位造成伤害）。
## 判据：卡片挂的效果里有一条 scope == "all_enemy" 且 kind 属于伤害类。
## 这样新加同类卡不用改代码，也不会因为卡名没含特定词而漏掉。
func _is_all_enemy_damage(card: Card) -> bool:
	if card == null or screen.battle == null:
		return false
	for aid in card.abilities:
		var e: Dictionary = screen.battle.effect_engine.get_effect(str(aid))
		if e.is_empty():
			continue
		var sc := str(e.get("scope", ""))
		var kd := str(e.get("kind", ""))
		if (sc == "all_enemy" or sc == "all_units_enemy") \
				and kd in ["damage", "special_damage", "chain"]:
			return true
	# card.effect 是「新卡池统一走特效引擎」的入口，老卡可能只写 kind/power
	if card.effect != "":
		var e2: Dictionary = screen.battle.effect_engine.get_effect(card.effect)
		if str(e2.get("scope", "")) in ["all_enemy", "all_units_enemy"] \
				and str(e2.get("kind", "")) in ["damage", "special_damage", "chain"]:
			return true
	return false


func _move(u: Unit, line: String, index: int) -> void:
	if u == null:
		return
	var before := screen._fx_state()
	# 起点用「当前已渲染」的位置（这时 board_view 还没刷新，取到的就是旧位置）。
	var from: Vector2 = screen._board_view.call("unit_center", u, (before.get("lines", {}) as Dictionary))
	screen.battle.move_unit(u, line, index)
	var after := screen._fx_state()
	screen._animate(before, after, u)
	# 【bug 修复 · 移动没有拖尾】
	# 这里原来用 unit_center(u, after.lines) —— 但 unit_center 读的是 board_view._order，
	# 而 _refresh() 是在本函数返回之后才调用的。所以那一刻 _order 还是旧的，
	# 取回来的 to 与 from 是同一个点 → move_trail 里 `ln < 4.0` 直接 return，
	# 玩家看到的就是「单位瞬移，没有移动动画」。
	# 改用 unit_center_sheet(after.sheet, u)：它按快照的 order 表 + 纯布局公式算，
	# 不依赖 board_view 是否已刷新（部署特效那边早就改成同一套了）。
	var to: Vector2 = screen._board_view.call("unit_center_sheet",
		(after.get("sheet", {}) as Dictionary), u)
	if from != Vector2.ZERO and to != Vector2.ZERO:
		screen._fx_layer.call("move_trail", screen._to_fx(from), screen._to_fx(to))


func _attack(a: Unit, t: Unit) -> void:
	if a == null or t == null:
		return
	var before := screen._fx_state()
	var from: Vector2 = screen._board_view.call("unit_center", a, (before.get("lines", {}) as Dictionary))
	var to: Vector2 = screen._board_view.call("unit_center", t, (before.get("lines", {}) as Dictionary))
	screen.battle.attack_unit(a, t)
	screen._animate(before, screen._fx_state(), t)
	if from != Vector2.ZERO and to != Vector2.ZERO:
		var col: Color = UiTheme.element_color(str(a.element))
		var style := screen._attack_style_of(a)
		var caster: String = str(a.id)
		# 【A5 攻击特效】先播「按兵种决定的通用攻击形态」
		# （步兵斩击 / 坦克炮击 / 炮兵重击 / 战斗机突刺 / 轰炸机投弹 / 法师法术），
		# 再叠一层「角色专属彩蛋」（只有 g027/g039/a051/a011/g026/g005/g024 七张有）。
		# 之前所有攻击都是同一个白色 slash，看不出是谁在打、用什么打。
		screen._fx_layer.call("attack_style", screen._to_fx(from), screen._to_fx(to), style, col, caster)
		var dir: Vector2 = to - from
		# 攻击者本体朝目标冲一下再弹回（单位牌自己的动作；之前只有刀光在动）。
		if dir.length() > 1.0:
			screen._board_view.call("lunge", a, dir.normalized() * 20.0)
		screen._fx_layer.call("attack_signature", screen._to_fx(to), dir, caster, col)
		# 【第三十六轮·动画补齐】狂怒（fury）的第二次攻击 → combo（星形连击光环）。
		# combo 此前也只被 mechanic_lab 调过，真对局永远不出现。
		# attack_count 是 core 的出手计数：第 1 次 =1，狂怒第 2 次 =2。
		if int(a.attack_count) >= 2:
			screen._fx_layer.call("combo", screen._to_fx(to), int(a.attack_count))
		# 【音效也跟着「怎么打」分家】
		# 原来所有攻击都只播 damage（= 挨打的声音），玩家听到的永远是「被打」，
		# 听不出是谁在用什么打。刀刃类用 attack_slash（清脆划切），
		# 钝器/炮弹/法术/突刺用 attack_hit（闷重命中）。两个 wav 早就躺在
		# assets/audio 里，却一直没有调用点 —— 这就是它们「存在但没声音」的原因。
		AudioBus.instance().play("attack_slash" if style == "slash" else "attack_hit")


## 这个单位攻击时该用哪种形态。判定优先级：角色专属 > 兵种。
## 返回值必须是 fx_layer.attack_style 认的 7 种之一，未知回落 slash。
func _attack_style_of(u: Unit) -> String:
	if u == null:
		return "slash"
	# 角色彩蛋已经在 attack_signature 里单独播，这里的形态只看「用什么武器打」。
	match str(u.unit_class):
		"tank":
			return "blunt"      # 炮弹/车体撞击：闷重
		"artillery":
			return "blunt"      # 炮击
		"bomber":
			return "blunt"
		"fighter":
			return "thrust"     # 机炮/俯冲：细长直线
	var el := str(u.element)
	match el:
		"fire", "water", "lightning", "ice", "wind", "geo", "dendro":
			# 有元素 = 用神之眼施法打，不是拿剑砍
			return "magic"
	return "slash"


## 两份快照对账，把「血量掉了多少 / 谁死了 / 谁新上场 / 触发了什么反应」变成动画。
## 全部按 sheet 里的数据算，不读任何 core 内部状态。
## 某单位的国家 id（从 snapshot 的 nation 包反查）。
## snapshot["nation"] = {"player": {...}, "enemy": {...}}；包里是牌组主国，不是单位字段 ——
## 但部署动画按「谁部署的」分组就够用：玩家侧用玩家主国，敌方侧用敌方主国。
func _nation_of(u: Unit) -> String:
	if u == null:
		return ""
	var sheet: Dictionary = screen.battle.snapshot() if screen.battle != null else {}
	var np = sheet.get("nation", {})
	if typeof(np) != TYPE_DICTIONARY:
		return ""
	var side = "player" if u.owner == "player" else "enemy"
	var d = (np as Dictionary).get(side, {})
	if typeof(d) != TYPE_DICTIONARY:
		return ""
	return str((d as Dictionary).get("id", ""))


func _animate(before: Dictionary, after: Dictionary, focus: Unit = null) -> void:
	if screen._fx_layer == null or not bool(screen.fx.call("is_enabled")):
		return
	var bl: Dictionary = before.get("lines", {})
	var al: Dictionary = after.get("lines", {})
	var bhp: Dictionary = before.get("hp", {})
	var bsh: Dictionary = before.get("shield", {})
	var ahp: Dictionary = after.get("hp", {})
	var ash: Dictionary = after.get("shield", {})
	var batk: Dictionary = before.get("attack", {})
	var aatk: Dictionary = after.get("attack", {})
	var baura: Dictionary = before.get("aura", {})
	var aaura: Dictionary = after.get("aura", {})

	# ---- 按「单位身份」对账，不按格子下标。
	# 战线现在是居中排布、没有固定格子，用坐落下标取坐标会把数字飘到错的地方。
	var before_units: Array = screen._units_in(bl)
	var after_units: Array = screen._units_in(al)

	for au in after_units:
		var pos: Vector2 = screen._unit_fx_pos(au, after)
		if not before_units.has(au):
			# 新上场的单位：从手牌区飞过来；按国家给专属部署动画
			# （fx_layer.deploy_nation 里未知国家走通用落点，不会崩）。
			if not au.is_hq:
				var nid: String = str(screen._nation_of(au))
				# KARDS 手感：先「卡由大变小落到桌上」，落定后再放国家特效。
				# 两段是串行演出（用户 m32923：「先落地再释放特效」），
				# CARD_LAND_TIME 必须与 fx_layer.card_drop 的下落时长一致。
				screen._fx_layer.call("card_drop", pos, UiTheme.element_color(str(au.element)))
				if nid != "":
					screen._fx_layer.call("deploy_nation", Vector2(640, 700), pos, nid,
						UiTheme.element_color(str(au.element)), screen.CARD_LAND_TIME)
					AudioBus.instance().play("deploy")
			continue
		var dhp: int = int(bhp.get(au, ahp.get(au, 0))) - int(ahp.get(au, 0))
		if dhp > 0:
			# 【第三十六轮·动画补齐】三条演出入口此前在真对局里从没被调用过
			# （只有 tools/mechanic_lab.gd 调过）：总部挨打没有 hq_hit 的大演出、
			# 致命一击没有 special_damage 的「暴击」大数字。这里按情形分流：
			#   · 总部 → hq_hit（白闪+大环+裂纹，比普通 damage 重一档）
			#   · 这一下会把单位打死 → special_damage（白闪→双层大环→裂纹→大号红字）
			#   · 其余 → 普通 damage
			if au.is_hq:
				screen._fx_layer.call("hq_hit", pos)
			elif int(ahp.get(au, 0)) <= 0:
				screen._fx_layer.call("special_damage", pos, dhp)
			else:
				screen._fx_layer.call("damage", pos, dhp)
			# 受击者本体左右抖一下（单位牌本体的动作，之前只有数字在动）。
			if not au.is_hq:
				screen._board_view.call("hit_shake", au)
			AudioBus.instance().play("damage")
			if au.is_hq:
				# 总部挨打要更重：hq_hit 之外再压一层 hq_hit 音色（两条不同音色，
				# 玩家能从声音分辨「掉的是单位还是总部」）。
				AudioBus.instance().play("hq_hit")
		elif dhp < 0:
			# 回血 / 上限提升也要飘绿字（原来只处理掉血，治疗完全没提示）
			screen._fx_layer.call("heal", pos, -dhp)
			AudioBus.instance().play("heal")
		var dsh: int = int(ash.get(au, 0)) - int(bsh.get(au, 0))
		if dsh > 0:
			screen._fx_layer.call("shield", pos, dsh)
			AudioBus.instance().play("shield")
		elif dsh < 0:
			# 护盾被打破：飘灰蓝字，不叫「伤害」（那部分不是掉血）
			screen._fx_layer.call("shield_break", pos, -dsh)
			AudioBus.instance().play("shield_break")
		# KARDS 数字颜色规范：降低 = 红，升高 = 绿（用户 m32575）。
		# 血量：dhp>0 是掉血 → 红；攻击：batk>aatk 是被削 → 红，aatk>batk 是 buff → 绿。
		var datk: int = int(aatk.get(au, batk.get(au, 0))) - int(batk.get(au, 0))
		if datk != 0:
			screen._fx_layer.call("stat_change", pos, datk)
		# ---- 元素附着：新出现了一层附着 → 该元素色的「吸附脉冲」+ 一圈元素碎屑。
		# 【为什么需要】附着是纯状态变化，血量/护盾/攻击都不动，前面所有对账分支
		# 全都命中不了 —— 之前玩家打完一张挂元素的牌，场上单位毫无反应，
		# 只有卡面下方凭空多出一个小图标（用户 m34445「元素机制看不出发生什么」）。
		# 同一回合叠第二层同元素（量增加但元素集合不变）不重播，避免刷屏；
		# 真正的「反应」由下面独立的分支播（reaction 名 + 爆炸）。
		var prev_els: Array = baura.get(au, [])
		for el in (aaura.get(au, []) as Array):
			if prev_els.has(el):
				continue
			var ec: Color = UiTheme.element_color(str(el))
			screen._fx_layer.call("attach", pos, ec)
			# 元素碎屑（fx_layer.element_burst）顺手有了真实调用点：
			# 附着那一下要「有东西飞出来」，单一个光环读起来太素。
			screen._fx_layer.call("element_burst", pos, str(el), 8)
		if not (aaura.get(au, []) as Array).is_empty() \
			and (baura.get(au, []) as Array).is_empty():
			AudioBus.instance().play("shield")

	# ---- 阵亡：旧快照里有、新快照里没有
	for bu in before_units:
		if bu.is_hq or after_units.has(bu):
			continue
		var p2: Vector2 = screen._unit_fx_pos(bu, before)
		# 【第三十六轮·动画补齐】阵亡单位已经从 after.lines 被 _sweep_dead 摘掉，
		# 上面的逐单位对账（按 after_units 遍历）永远轮不到它 —— 致死的那一下
		# 以前只有一蓬烟，连伤害数字都没有。这里按「死前血量」补一记 special_damage
		# （白闪 → 双层大环 → 裂纹 → 大号红字），再落 death。
		var lethal: int = int(bhp.get(bu, 0))
		if lethal > 0:
			screen._fx_layer.call("special_damage", p2, lethal)
		screen._fx_layer.call("death", p2)
		AudioBus.instance().play("death")

	# ---- 抽牌：手牌张数变多 → 从牌库位置飞一张卡到手牌区。
	# 放在「反应」之前，因为下面 new_lines 为空时会 return，抽牌不该被那条早退吃掉。
	var bhand: int = int(before.get("hand_n", -1))
	var ahand: int = int(after.get("hand_n", -1))
	if bhand >= 0 and ahand > bhand:
		var got := ahand - bhand
		var from_p := Vector2(1150, 44)
		if screen._deck_label != null and is_instance_valid(screen._deck_label):
			from_p = screen._deck_label.global_position + screen._deck_label.size * 0.5
		var to_p := Vector2(640, screen.HAND_Y + 70.0)
		# 一次抽多张就横着摊开几个落点，避免所有卡影叠在同一个像素上。
		for k in range(mini(got, 5)):
			var off := float(k) * 54.0 - float(mini(got, 5) - 1) * 27.0
			screen._fx_layer.call("card_draw", screen._to_fx(from_p),
				screen._to_fx(to_p + Vector2(off, 0)), UiTheme.ACCENT)
		AudioBus.instance().play("card_play")

	# ---- 反应：日志增量里找 reaction 名字（名字来自数据表，不写死）
	var new_lines: Array = []
	var all_lines: Array = after.get("log_lines", [])
	var old_n: int = (before.get("log_lines", []) as Array).size()
	for i in range(old_n, all_lines.size()):
		new_lines.append(str(all_lines[i]))
	if new_lines.is_empty():
		return
	var react_name: String = screen._reaction_name_in(new_lines)
	if react_name != "":
		var p3: Vector2 = Vector2(640, 400)
		if focus != null:
			var fp: Vector2 = screen._unit_fx_pos(focus, after)
			if fp != Vector2.ZERO:
				p3 = fp
		screen._fx_layer.call("reaction", p3, react_name, Color(1.0, 0.80, 0.36))
		AudioBus.instance().play("reaction")


## 这一批新日志里有没有出现某个反应名？（名字表从 data 读，不写死在界面里）
func _reaction_name_in(lines: Array) -> String:
	for key in screen._reaction_names.keys():
		for l in lines:
			if str(l).contains(str(key)):
				return str(screen._reaction_names[key])
	return ""
