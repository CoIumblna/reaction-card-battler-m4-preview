extends RefCounted
## battle_fx_state.gd —— BattleScreen 的「演出快照 / 坐标换算 / 合法集合与指向查询」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 演出快照与查询：_fx_state（值快照）、_units_in、_unit_fx_pos、_to_fx / _to_fx_rect、_mouse_global、
## _stat_attack_of（注入给 board_view 的实际攻击力）、_sheet_with_* 与 _legal_*_map、棋盘行走表。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_fx = BattleFxState.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


func _legal_moves_map(sheet: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var lines: Dictionary = sheet.get("lines", {})
	for line in lines.keys():
		var arr = lines[line]
		if typeof(arr) != TYPE_ARRAY:
			continue
		for u in arr:
			if u is Unit and u.owner == "player" and not u.is_hq:
				out[u] = screen.battle.legal_moves(u)
	return out


func _legal_attacks_map(sheet: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var lines: Dictionary = sheet.get("lines", {})
	for line in lines.keys():
		var arr = lines[line]
		if typeof(arr) != TYPE_ARRAY:
			continue
		for u in arr:
			if u is Unit and u.owner == "player" and not u.is_hq:
				out[u] = screen.battle.legal_attacks(u)
	return out


func _layout_lines() -> Array:
	return ["enemy_support", "front", "player_support"]


func _units_of_line(lines: Dictionary, line: String) -> Array:
	var out: Array = []
	for u in (lines.get(line, []) as Array):
		if u is Unit:
			out.append(u)
	return out


func _to_fx_rect(r: Rect2) -> Rect2:
	if screen._fx_layer == null:
		return r
	return Rect2(r.position - screen._fx_layer.global_position, r.size)


## 棋盘坐标（全局）→ 演出层坐标。
func _to_fx(p: Vector2) -> Vector2:
	if screen._fx_layer == null:
		return p
	return p - screen._fx_layer.global_position


## 演出用的「值快照」：snapshot() 里的 Unit 是活的（board.unit_at 直接返回对象），
## 两帧之间同一个对象读到的 hp 已经变了，所以这里必须把数值抄出来。
func _fx_state() -> Dictionary:
	var sheet := screen.battle.snapshot()
	var hp: Dictionary = {}
	var sh: Dictionary = {}
	var atk: Dictionary = {}
	var aura: Dictionary = {}
	var lines: Dictionary = sheet.get("lines", {})
	for line in lines.keys():
		var arr: Array = lines[line]
		for x in arr:
			if x is Unit:
				hp[x] = int((x as Unit).hp)
				sh[x] = int((x as Unit).shield)
				# 元素附着也进快照：附着是「新加了一层元素」这种状态变化，
				# 和血量/护盾无关，光靠数值对账抓不到 —— 不抄它附着就完全没有演出。
				var els: Array = []
				for a in (x as Unit).auras:
					var el := str(a.get("element", ""))
					if el != "" and el != "none":
						els.append(el)
				aura[x] = els
				# KARDS：攻击力变化也要飘字（buff 绿 / debuff 红）。
				# 必须用 stat_of 的实际值，不能用 u.attack —— 否则卡面写着的数
				# 和飘出来的差值不是同一个坐标系（用户报的「攻击力显示和实际不符」）。
				atk[x] = screen._stat_attack_of(x as Unit)
	return {
		"lines": lines,
		"hp": hp,
		"shield": sh,
		"attack": atk,
		"aura": aura,
		# 【抽牌动画需要】手牌张数也抄进快照：两张快照一比就知道「这一批多抽了几张」。
		# 单位/血量对账抓不到「手牌变化」，所以之前抽牌完全没有演出 ——
		# 玩家看到的就是「牌库数字跳了一下，手里凭空多一张牌」。
		"hand_n": (sheet.get("hand", []) as Array).size(),
		"log_lines": (sheet.get("log_lines", []) as Array).duplicate(),
		# 整份 sheet 也带上：_animate 需要 order 表来算「单位将会出现在哪」
		# （unit_center_sheet 不依赖 board_view 是否已 refresh）。
		"sheet": sheet,
	}


## 快照里所有非空单位（展平三条线）。
func _units_in(lines: Dictionary) -> Array:
	var out: Array = []
	for line in lines.keys():
		var arr: Array = lines[line]
		for x in arr:
			if x is Unit:
				out.append(x)
	return out


## 单位在演出层坐标系里的中心；取不到就退回棋盘中心（宁可能偏，也不要不显示）。
## 单位此刻的**实际攻击力**（含 buff / 光环 / 常态特效 / 国家加成）。
## board_view 通过注入的 Callable 调它来显示数值 —— 显示与结算必须同源。
func _stat_attack_of(u: Unit) -> int:
	if screen.battle == null or u == null:
		return 0
	return int(screen.battle.stat_of(u, "attack"))


func _mouse_global() -> Vector2:
	return screen.get_global_mouse_position() if screen.is_inside_tree() else Vector2(640, 400)


## 单位在特效层坐标系里的位置。
## 参数可以是 lines（旧调用）或整份 fx_state（新调用）：传 fx_state 时优先走
## `unit_center_sheet` —— 它用快照的 order 表算，不要求 board_view 已经 refresh 过。
## 【为什么必须这样】_animate() 是在 _refresh() 之前调的，新单位还没进 board_view 的
## _order，旧路径只能返回 ZERO 再兜底成 (640,400) —— 那是我方支援线（总部行）的正中，
## 于是「所有部署特效都炸在我方总部上」。用户 m34445 报的就是这个。
func _unit_fx_pos(u: Unit, lines: Variant) -> Vector2:
	var sheet: Dictionary = {}
	var ln: Dictionary = {}
	if lines is Dictionary:
		var d: Dictionary = lines
		if d.has("lines") and d.has("sheet"):
			sheet = d.get("sheet", {})
			ln = d.get("lines", {})
		else:
			ln = d
	var p := Vector2.ZERO
	if not sheet.is_empty():
		p = screen._board_view.call("unit_center_sheet", sheet, u)
	if p == Vector2.ZERO:
		p = screen._board_view.call("unit_center", u, ln)
	if p == Vector2.ZERO:
		return Vector2(640, 400)
	return screen._to_fx(p)


## sheet + legal_targets（手牌卡 → 可打目标）。
func _sheet_with_targets(sheet: Dictionary) -> Dictionary:
	var out := sheet.duplicate()
	var table: Dictionary = {}
	for card in out.get("hand", []):
		table[card] = screen.battle.legal_targets(card)
	out["legal_targets"] = table
	return out


## sheet + legal_moves / legal_attacks。
func _sheet_with_legal(sheet: Dictionary) -> Dictionary:
	var out := sheet.duplicate()
	out["legal_moves"] = screen._legal_moves_map(sheet)
	out["legal_attacks"] = screen._legal_attacks_map(sheet)
	return out
