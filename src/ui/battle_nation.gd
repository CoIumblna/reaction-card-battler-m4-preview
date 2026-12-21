extends RefCounted
## battle_nation.gd —— BattleScreen 的「国情值 / 流派 A·B / 可花档位 / 等点目标的流派技能」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 国情与流派：国情条与 A/B 按键刷新、可花档位按钮（_refresh_payoffs）、悬停/点击处理、等点目标的流派技能（_await_style）。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_nation = BattleNation.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


## 当前玩家主国 id（UI 层需要它来判「这个动作只有某国才有」）。
func _nation_id() -> String:
	var pack = (screen.battle.snapshot().get("nation", {}) as Dictionary).get("player", {})
	if typeof(pack) != TYPE_DICTIONARY:
		return ""
	return str((pack as Dictionary).get("id", ""))


# ================================================================ 国家流派（P1）
## 顶栏两个按键 = 总部的流派 A / B 技能。数据全在 nations.json，
## 这里只做三件事：把「能不能点」画出来、点下去问 core、需要目标就等一次点击。

func _style_skill(state: Dictionary, which: String) -> Dictionary:
	var key := "style_a" if which == "a" else "style_b"
	var sk = state.get(key, {})
	return sk if typeof(sk) == TYPE_DICTIONARY else {}


## 刷新国情条与两个按键的文字/可用性（在 _refresh 里调）。
func _refresh_nation(sheet: Dictionary) -> void:
	if screen._nation_label == null:
		return
	var pack = (sheet.get("nation", {}) as Dictionary).get("player", {})
	var st: Dictionary = pack if typeof(pack) == TYPE_DICTIONARY else {}
	var nid := str(st.get("id", ""))
	if nid == "":
		screen._nation_label.text = ""
		screen._style_a_btn.visible = false
		screen._style_b_btn.visible = false
		screen._refresh_payoffs(sheet, st)
		return
	var names := {"mondstadt": "nation_mondstadt", "liyue": "nation_liyue",
		"inazuma": "nation_inazuma", "sumeru": "nation_sumeru",
		"fontaine": "nation_fontaine", "natlan": "nation_natlan",
		"snezhnaya": "nation_snezhnaya"}
	var disp := screen.U(names.get(nid, "nation_none"))
	screen._nation_label.text = UiText.tf("battle_nation_charge_line", [disp,
		str(st.get("charge_name", "")), int(st.get("charge", 0)), int(st.get("max", 6))])
	# 「知识池」只在须弥出现（别的国家没有这个公共池，按钮摆着只会误导）。
	if screen._akasha_label != null:
		screen._akasha_label.visible = nid == "sumeru"
		if screen._akasha_label.visible:
			screen._akasha_label.text = screen.U("battle_akasha_pool")
	screen._set_style_button(screen._style_a_btn, screen._style_skill(st, "a"))
	screen._set_style_button(screen._style_b_btn, screen._style_skill(st, "b"))
	screen._refresh_payoffs(sheet, st)


## 国情值「可花档位」按钮区（消耗式国情值的唯一出口）。
##
## 【为什么必须复用节点】这个函数被 _refresh 牵着**每帧**跑一遍：AI 每一步、
## 每次日志增长、每帧状态变化都会进来。在里面 new()/queue_free() 按钮的话，
## 一是每帧生成/销毁十几个控件（帧时间抖动），二是玩家刚按下去、还没有抬手
## 的那个按钮会被 free 掉 —— 鼠标松开时目标已经不在，点击直接丢失。
## 所以节点在 _build 里一次建好（PAYOFF_SLOTS 个），这里只改
## text / disabled / visible。
func _refresh_payoffs(sheet: Dictionary, st: Dictionary) -> void:
	if screen._payoff_grid == null:
		return
	var opts = st.get("payoffs", [])
	if typeof(opts) != TYPE_ARRAY:
		opts = []
	# 不是自己回合（AI 在动 / 已经结束）时，档位键一律灰掉：
	# 花点数是即时结算的动作，让它在对手回合生效会打乱回合制。
	# 用 _refresh 已经算好的 sheet 判，不再额外打一次 snapshot()。
	var allowed: bool = bool(screen.turn_ctl.call("input_allowed", sheet))
	var shown := 0
	for i in range(screen._payoff_btns.size()):
		var btn: Button = screen._payoff_btns[i]
		var p = opts[i] if i < opts.size() else null
		if typeof(p) != TYPE_DICTIONARY:
			btn.visible = false
			continue
		var th := int(p.get("threshold", 0))
		var nm := str(p.get("name", ""))
		var times := int(p.get("times", 0))
		var afford := bool(p.get("affordable", false))
		# 文字：名字 + 花费点数；已经花过 N 次的档位在末尾补 ×N。
		# 两个模板都放在 ui_text.json 里 —— 这里的 × 也是文案，不能写死。
		if times > 0:
			btn.text = UiText.tf("battle_nation_payoff_label_times", [nm, th, times])
		else:
			btn.text = UiText.tf("battle_nation_payoff_label", [nm, th])
		btn.disabled = not (afford and allowed)
		# 攒不够时整体压暗一档，让「哪一档现在能花」在一堆灰键里也一眼看得出。
		btn.modulate = Color(1, 1, 1, 1) if afford else Color(0.62, 0.62, 0.62, 1)
		# 悬停要用的数据挂到节点上，_on_payoff_hover 就不必每次再翻快照。
		btn.set_meta("threshold", th)
		btn.set_meta("payoff_name", nm)
		btn.set_meta("payoff_desc", str(p.get("desc", "")))
		btn.set_meta("affordable", afford)
		btn.tooltip_text = str(p.get("desc", ""))
		btn.visible = true
		shown += 1
	screen._payoff_grid.visible = shown > 0


## 悬停某个档位键 → 把这一档的说明贴到提示行（和 _on_style_hover 同一套写法）。
## 攒不够时给的是「还差点数」而不是干巴巴的禁用 —— 玩家才知道还要攒几下。
func _on_payoff_hover(btn: Button) -> void:
	if btn == null or not btn.has_meta("threshold"):
		return
	var nm := str(btn.get_meta("payoff_name", ""))
	var desc := str(btn.get_meta("payoff_desc", ""))
	var th := int(btn.get_meta("threshold", 0))
	if bool(btn.get_meta("affordable", false)):
		screen._hint.text = UiText.tf("battle_nation_payoff_hint", [nm, th, desc])
		return
	var cur := 0
	if screen.battle != null:
		var pack = (screen.battle.snapshot().get("nation", {}) as Dictionary).get("player", {})
		if typeof(pack) == TYPE_DICTIONARY:
			cur = int((pack as Dictionary).get("charge", 0))
	screen._hint.text = UiText.tf("battle_nation_payoff_lack", [nm, th, cur])


## 点档位键 → 花点数（core 的 use_nation_payoff 是唯一出口），然后重画。
##
## 【为什么必须区分三种失败】core 的 use_nation_payoff 在「一个目标都没打到」时
## 会全额退款（点数还原、claimed 回滚）并返回 false —— 典型例子是枫丹的
## 「有罪判决」只有在敌方单位被打上「立案」(unit.marked > 0) 时才成立。
## 这时候若还按「点数不够」去提示，玩家会以为是点数问题；更糟的是若顺手把
## 界面按「已花掉」重画，玩家会看到点数没扣但按钮状态错乱。所以这里按
## 真实原因分三路提示，且失败一律以 battle.snapshot() 为准重画（core 已经
## 把账回滚好了，界面跟着快照走就不会说谎）。
func _on_payoff_pressed(btn: Button) -> void:
	if btn == null or screen.battle == null or not btn.has_meta("threshold"):
		return
	var th := int(btn.get_meta("threshold", 0))
	var nm := str(btn.get_meta("payoff_name", ""))
	if not bool(screen.turn_ctl.call("input_allowed", screen.battle.snapshot())):
		# 出手权在对面时按钮本来就 disabled，这里只是兜底（键盘/程序触发）。
		screen._say(UiText.tf("battle_nation_payoff_not_turn", [nm]))
		screen._refresh()
		return
	var before := screen._fx_state()
	var ok := screen.battle.use_nation_payoff("player", th)
	if not ok:
		# 失败原因只可能是「点数不够」或「没有合法目标」（core 已退款回滚）。
		# 用当前点数判断是哪一种，别把「白打一次」说成「点数不够」。
		# 对局已结束时只说结果面板，不在这里补话（_refresh 会处理）。
		var cur := screen._nation_charge_now()
		if cur < th:
			screen._say(UiText.tf("battle_nation_payoff_lack", [nm, th, cur]))
		elif not screen.battle.is_over():
			screen._say(UiText.tf("battle_nation_payoff_no_target", [nm]))
		screen._refresh()
		return
	screen._animate(before, screen._fx_state())
	var hq_pos: Vector2 = screen._board_view.call("hq_center", "player_support")
	if hq_pos != Vector2.ZERO and screen._fx_layer != null:
		screen._fx_layer.call("skill", screen._to_fx(hq_pos), UiTheme.ACCENT)
	screen._say(UiText.tf("battle_nation_payoff_used", [nm, th]))
	screen._refresh()


## 当前国情点数（提示文案里要显示「现在只有几点」）。
func _nation_charge_now() -> int:
	if screen.battle == null:
		return 0
	var pack = (screen.battle.snapshot().get("nation", {}) as Dictionary).get("player", {})
	if typeof(pack) != TYPE_DICTIONARY:
		return 0
	return int((pack as Dictionary).get("charge", 0))


func _set_style_button(btn: Button, sk: Dictionary) -> void:
	if sk.is_empty():
		btn.visible = false
		return
	btn.visible = true
	var ready := bool(sk.get("ready", false))
	btn.disabled = not ready and not bool(screen.turn_ctl.call("input_allowed", screen.battle.snapshot()))
	btn.text = UiText.tf("battle_nation_style_fmt", [str(sk.get("name", "")),
		int(sk.get("cost", 0))])
	btn.tooltip_text = str(sk.get("desc", ""))
	btn.modulate = Color(1, 1, 1, 1) if ready else Color(0.62, 0.62, 0.62, 1)


func _on_style_hover(btn: Button) -> void:
	if btn == null or screen.battle == null:
		return
	var sheet := screen.battle.snapshot()
	var pack = (sheet.get("nation", {}) as Dictionary).get("player", {})
	var sk := screen._style_skill(pack if typeof(pack) == TYPE_DICTIONARY else {},
		"a" if btn == screen._style_a_btn else "b")
	if sk.is_empty():
		return
	if bool(sk.get("ready", false)):
		screen._hint.text = UiText.tf("skill_hint_text", [str(sk.get("name", "")), str(sk.get("desc", ""))])
	else:
		screen._hint.text = UiText.tf("skill_not_ready", [str(sk.get("name", "")), int(sk.get("cost", 0))])


func _on_style_a() -> void:
	screen._try_style("a")


func _on_style_b() -> void:
	screen._try_style("b")


## 点流派按键：可用就直接发（不需要目标的），需要目标就进入「等你点一个人」。
func _try_style(which: String) -> void:
	if screen.battle == null or not bool(screen.turn_ctl.call("input_allowed", screen.battle.snapshot())):
		return
	var sheet := screen.battle.snapshot()
	var pack = (sheet.get("nation", {}) as Dictionary).get("player", {})
	var sk := screen._style_skill(pack if typeof(pack) == TYPE_DICTIONARY else {}, which)
	if sk.is_empty():
		return
	var eid := str(sk.get("id", ""))
	if not bool(sk.get("ready", false)):
		screen._hint.text = UiText.tf("skill_not_ready", [str(sk.get("name", "")), int(sk.get("cost", 0))])
		return
	if bool(sk.get("needs_target", false)):
		screen._await_style = eid
		screen._hint.text = UiText.t("skill_pick_target")
		return
	screen._cast_hq_skill(eid, null)


## 等待点目标的流派技能：在 _on_unit_clicked 开头先问一句。
## 返回 true 表示这次点击已经被流派技能吃掉了，不要再走选中/攻击逻辑。
func _consume_await_style(u: Unit) -> bool:
	if screen._await_style == "":
		return false
	var eid := screen._await_style
	screen._await_style = ""
	if u == null:
		screen._refresh()
		return true
	var e := screen.battle.effect_engine.get_effect(eid)
	var scope := str(e.get("scope", ""))
	if scope == "enemy_unit" and u.owner != "enemy":
		screen._hint.text = UiText.t("skill_pick_target")
		return true
	if scope != "enemy_unit" and u.owner != "player":
		screen._hint.text = UiText.t("skill_pick_target")
		return true
	screen._cast_hq_skill(eid, u)
	return true
