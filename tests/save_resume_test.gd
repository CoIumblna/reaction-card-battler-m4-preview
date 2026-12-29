extends "res://tests/lib/test_base.gd"
## 第三十七轮 · 自动存档 → 主菜单继续 → 回到上一回合的战场：验收测试
##
## 运行：
##   & $env:GODOT --headless --path . --script res://tests/save_resume_test.gd
##
## 覆盖：
##   [1] 真实建局（Battle.new → setup → set_nation → start_battle → begin_first_turn → 打几回合）
##       → SaveState.capture → JSON 往返 / SaveSystem.save_game(9101) → load_game(9101)
##   [2] 新 Battle 同样 setup → SaveState.apply → 逐项比对（turn / energy / HQ / 手牌 / 牌库 /
##       三条线座位与单位全字段 / fields / equips / counters / grave / 国情 / rng / AI 配置…）
##   [3] 还原后还能继续动：snapshot / end_player_turn / ai_step 跑完 / 再打一张合法单位牌
##   [4] 异态：Unit 全部可变字段 / 钳击链接 / 待指定部署 / 待抉择 / 共存表 / 改过费的卡
##   [5] 静态接线：menu_screen / battle_screen / game_state
##
## 槽位用 9101（不碰真正的 slot 1），测完清理。

const SaveState := preload("res://src/core/save_state.gd")
const SLOT := 9101
const PLAYER_DECK := "res://data/decks/deck_03.json"
const ENEMY_DECK := "res://data/decks/enemy_deck.json"
const SEED := 20261229

var table: ReactionTable

## 全绿时应执行的数量（改断言时同步改这里；_finish() 会核对）。
const EXPECTED_CHECKS := 84


func _initialize() -> void:
	print("========== 第三十七轮 自动存档 / 继续 测试 ==========")
	SaveSystem.delete_save(SLOT)
	GameState.reset()
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	_test_resume_roundtrip()
	_test_exotic_state()
	_test_static_wiring()

	SaveSystem.delete_save(SLOT)
	GameState.reset()
	_finish()


# ---------------------------------------------------------------- 造物 / 小工具

## 与 battle_screen._new_battle() 同构的真实建局（同一套牌组 / 总部 / 国家 / 种子）。
func _build_battle(seed_value: int = SEED) -> Battle:
	var b := Battle.new()
	var phq: Dictionary = DataLoader.load_deck_hq(PLAYER_DECK)
	var ehq: Dictionary = DataLoader.load_deck_hq(ENEMY_DECK)
	var me := Unit.from_dict({"id": "player", "name": "测试玩家", "hp": 60, "attack": 0, "owner": "player"})
	var foe := Unit.from_dict({"id": "enemy", "name": "测试敌人", "hp": 9999, "attack": 0, "owner": "enemy"})
	var foes: Array[Unit] = [foe]
	b.setup(me, foes, DataLoader.load_deck(PLAYER_DECK), table, seed_value, phq, ehq, DataLoader.load_deck(ENEMY_DECK))
	var p_nation := DataLoader.load_deck_nation(PLAYER_DECK)
	if p_nation == "":
		p_nation = str(phq.get("nation", ""))
	b.set_nation("player", p_nation)
	b.set_nation("enemy", "mondstadt")
	b.ai_sides = {"player": false, "enemy": true}
	b.defer_deploy_for = "player"
	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	return b


func _ids(cards) -> Array:
	var out: Array = []
	if cards == null:
		return out
	for c in cards:
		out.append(c.id if c is Card else "<not-card>")
	return out


func _unit_eq(a: Unit, b: Unit) -> bool:
	if a == null or b == null:
		return a == b
	return JSON.stringify(SaveState.unit_to_dict(a), "", true) == JSON.stringify(SaveState.unit_to_dict(b), "", true)


func _json_eq(a, b) -> bool:
	return JSON.stringify(_norm(a), "", true) == JSON.stringify(_norm(b), "", true)


## JSON 读回来的整数是 float（3.0），和内存里的 int（3）做 JSON 字符串比较前先归一成 int。
## 只用于测试比较，不参与存档还原（还原走 SaveState.apply 里的 int() 转换）。
func _norm(v):
	match typeof(v):
		TYPE_FLOAT:
			if is_finite(v) and v == floor(v) and absf(v) < 9.0e15:
				return int(v)
			return v
		TYPE_DICTIONARY:
			var out: Dictionary = {}
			for k in (v as Dictionary).keys():
				out[str(k)] = _norm(v[k])
			return out
		TYPE_ARRAY:
			var arr: Array = []
			for x in (v as Array):
				arr.append(_norm(x))
			return arr
	return v


func _counter_sig(b: Battle) -> Array:
	var out: Array = []
	for owner in ["player", "enemy"]:
		for e in (b.counters.get(owner, []) as Array):
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var c = e.get("card")
			out.append({
				"owner": owner,
				"card": c.id if c is Card else "",
				"effect_id": str(e.get("effect_id", "")),
				"cond": str(e.get("cond", "")),
				"armed_serial": int(e.get("armed_serial", -1)),
			})
	return out


## 按手牌顺序打出手里付得起的单位牌（优先最便宜的），最多 max_plays 张。
func _play_units(b: Battle, max_plays: int) -> int:
	var played := 0
	var guard := 0
	while played < max_plays and guard < 12 and not b.is_over():
		guard += 1
		if str(b.turn_owner) != "player":
			break
		if b.board.first_empty_unit_slot("player_support") == -1:
			break
		var pick: Card = null
		for c in b.hand:
			if c.type != "unit" or c.cost > b.energy:
				continue
			if pick == null or c.cost < pick.cost:
				pick = c
		if pick == null:
			break
		if not b.play_card(pick, b.player):
			break
		played += 1
	return played


## 跑完当前敌方回合（按步 ai_step）直到回到玩家回合 / 分出胜负。
func _run_ai_to_player(b: Battle) -> int:
	var steps := 0
	while str(b.turn_owner) == "enemy" and not b.is_over() and steps < 600:
		steps += 1
		if not b.ai_step():
			break
	return steps


# ================================================================ [1][2][3] 真实对局存读一致

func _test_resume_roundtrip() -> void:
	print("[1] 真实对局：capture → 落盘 → 读档 → 新 Battle → apply")
	SaveSystem.delete_save(SLOT)
	var b := _build_battle(SEED)
	var played := 0
	# 真实打 5 个玩家回合：每回合把付得起的单位牌打出去，然后结束回合让 AI 跑完。
	for i in range(5):
		if b.is_over():
			break
		played += _play_units(b, 2)
		if i < 4 and not b.is_over():
			b.end_turn()
	_check(not b.is_over() and str(b.turn_owner) == "player" and int(b.turn) >= 2,
		"[1] 真实对局打到玩家回合（turn=%d，已出牌 %d 张，手牌 %d，场上前线单位 %d）" % [
			int(b.turn), played, b.hand.size(), b.board.ordered_units_in("front").size()])

	# 在真实对局上补几类「一个回合内不一定自然出现」的可恢复状态，确保每个存档字段都被走到。
	# （全部走公开字段 / 公开方法；不改数据表。）
	b.add_equip("player", {"id": "eq_probe", "name": "存档探针装备", "unit_class": "infantry", "attack": 1, "defense": 2})
	b.fields["player"].append({"id": "f_probe", "name": "存档探针场地", "abilities": [], "turns": 3})
	b.fields["enemy"].append({"id": "f_probe2", "name": "敌方探针场地", "abilities": [], "turns": 1})
	b.grave.append({"owner": "player", "card": {"id": "probe_grave", "name": "墓地探针", "type": "unit", "cost": 1}, "name": "墓地探针"})
	var counter_card := Card.from_dict({"id": "probe_counter_card", "name": "探针反制", "type": "counter", "effect": "probe"})
	b.counters["player"].append({"card": counter_card, "effect_id": "probe_counter", "cond": "enemy_order", "armed_serial": 7})
	b.nation_charge["player"] = 3
	b.nation_claimed["player"].append(1)
	b.active_used["player"].append("probe_skill")
	b.draw_blocked["enemy"] = 1
	b.insight["player"] = 1
	b.akasha_rare["player"] = true
	b.draw_count["player"] = 2
	b.discard_count["player"] = 1
	b.mulligan_used = true
	b.team_blessings["player"].append("lunar")
	b.board.PLAYER_HQ.shield = 5
	b.board.PLAYER_HQ.hp = maxi(1, int(b.board.PLAYER_HQ.hp) - 1)
	b.board.ENEMY_HQ.shield = 2
	b.board.ENEMY_HQ.hp = maxi(1, int(b.board.ENEMY_HQ.hp) - 1)
	# 给场上第一个玩家非总部单位挂上 aura / buff / 一次性特效记录（Unit 运行期字段）。
	var probe_unit: Unit = null
	for line in Board.LINES:
		for u in b.board.units_in(line):
			if probe_unit == null and u != null and u.owner == "player" and not u.is_hq:
				probe_unit = u
	if probe_unit != null:
		probe_unit.shield = 3
		probe_unit.add_or_refresh_aura("fire", 1.5, 2)
		probe_unit.add_buff(Buff.make("rally", 2, 2))
		probe_unit.fired_effects.append("probe_fired")
		probe_unit.taunt = 1
		probe_unit.bulwark = 1
		probe_unit.bulwark_enabled = true

	var state: Dictionary = SaveState.capture(b)
	var has_all := true
	for k in SaveSystem.REQUIRED_KEYS:
		if not state.has(k):
			has_all = false
	_check(has_all, "[1] capture 带全 SaveSystem.REQUIRED_KEYS（%s）" % str(SaveSystem.REQUIRED_KEYS))
	var hand_ids: Array = state.get("hand", [])
	var hand_is_str := true
	for hid in hand_ids:
		if typeof(hid) != TYPE_STRING:
			hand_is_str = false
	_check(hand_is_str and hand_ids == _ids(b.hand), "[1] state.hand 是 Card id 字符串数组且顺序与手牌一致（%s）" % str(hand_ids))
	_check(state.get("deck", []) == _ids(b.deck), "[1] state.deck 是 Card id 字符串数组且顺序与牌库一致（%d 张）" % _ids(b.deck).size())
	_check(probe_unit != null and probe_unit.shield == 3 and probe_unit.auras.size() == 1 and probe_unit.buffs.size() == 1 and probe_unit.fired_effects.has("probe_fired") and probe_unit.taunt == 1 and probe_unit.bulwark == 1,
		"[1] 现场有一个玩家非总部单位被挂上运行期状态（shield / aura / buff / fired_effects / taunt / bulwark）")

	state["meta"] = {"deck_path": PLAYER_DECK, "level_index": 2, "seed": SEED}
	# 直接 JSON 往返（不经文件）：数字变 float 后仍能 apply。
	var direct = JSON.parse_string(JSON.stringify(state))
	_check(typeof(direct) == TYPE_DICTIONARY, "[1] capture 结果可 JSON.stringify → JSON.parse 往返")
	var b_direct := _build_battle(SEED)
	var direct_ok: bool = SaveState.apply(b_direct, direct)
	_check(direct_ok and int(b_direct.turn) == int(b.turn) and _ids(b_direct.hand) == _ids(b.hand),
		"[1] JSON 往返后的字典仍可 apply（turn / 手牌顺序一致）")

	var saved: bool = SaveSystem.save_game(state, SLOT)
	_check(saved, "[1] SaveSystem.save_game(state, %d) 返回 true" % SLOT)
	_check(SaveSystem.has_save(SLOT), "[1] has_save(%d) 为 true" % SLOT)
	var loaded: Dictionary = SaveSystem.load_game(SLOT)
	_check(not loaded.is_empty(), "[1] SaveSystem.load_game(%d) 读回非空" % SLOT)
	_check(typeof(loaded.get("turn", null)) == TYPE_INT and int(loaded.get("turn", -1)) == int(b.turn),
		"[1] 读回的 turn 归一成 int 且与存档一致（%d）" % int(loaded.get("turn", -1)))
	var lm = loaded.get("meta", {})
	var meta_ok: bool = typeof(lm) == TYPE_DICTIONARY \
		and str(lm.get("deck_path", "")) == PLAYER_DECK \
		and int(lm.get("level_index", -1)) == 2 \
		and int(lm.get("seed", -1)) == SEED
	_check(meta_ok, "[1] meta（deck_path / level_index / seed）经真实文件往返原样读回")

	print("[2] 新 Battle 同样 setup → SaveState.apply → 逐项比对")
	var b2 := _build_battle(SEED)
	var applied: bool = SaveState.apply(b2, loaded)
	_check(applied, "[2] SaveState.apply(b2, loaded) 返回 true")

	_check(int(b2.turn) == int(b.turn), "[2] turn：%d == %d" % [int(b2.turn), int(b.turn)])
	_check(int(b2.energy) == int(b.energy), "[2] energy：%d == %d" % [int(b2.energy), int(b.energy)])
	_check(int(b2.max_energy) == int(b.max_energy), "[2] max_energy：%d == %d" % [int(b2.max_energy), int(b.max_energy)])
	_check(int(b2.enemy_energy) == int(b.enemy_energy) and int(b2.enemy_max_energy) == int(b.enemy_max_energy),
		"[2] enemy_energy / enemy_max_energy：%d/%d == %d/%d" % [int(b2.enemy_energy), int(b2.enemy_max_energy), int(b.enemy_energy), int(b.enemy_max_energy)])
	_check(int(b2.board.PLAYER_HQ.hp) == int(b.board.PLAYER_HQ.hp),
		"[2] 我方 HQ hp：%d == %d" % [int(b2.board.PLAYER_HQ.hp), int(b.board.PLAYER_HQ.hp)])
	_check(int(b2.board.ENEMY_HQ.hp) == int(b.board.ENEMY_HQ.hp),
		"[2] 敌方 HQ hp：%d == %d" % [int(b2.board.ENEMY_HQ.hp), int(b.board.ENEMY_HQ.hp)])
	_check(_unit_eq(b2.board.PLAYER_HQ, b.board.PLAYER_HQ),
		"[2] 我方总部整份 Unit 一致（hp/max_hp/shield/auras/abilities…，读回后 shield=%d）" % int(b2.board.PLAYER_HQ.shield))
	_check(_unit_eq(b2.board.ENEMY_HQ, b.board.ENEMY_HQ),
		"[2] 敌方总部整份 Unit 一致（shield=%d）" % int(b2.board.ENEMY_HQ.shield))
	_check(_ids(b2.hand) == _ids(b.hand), "[2] hand 张数 + id 顺序一致（%d 张：%s）" % [b.hand.size(), str(_ids(b2.hand))])
	_check(_ids(b2.deck) == _ids(b.deck), "[2] deck 张数 + id 顺序一致（%d 张）" % b.deck.size())
	_check(_ids(b2.enemy_hand) == _ids(b.enemy_hand), "[2] enemy_hand 张数 + id 顺序一致（%d 张）" % b.enemy_hand.size())
	_check(_ids(b2.enemy_deck) == _ids(b.enemy_deck), "[2] enemy_deck 张数 + id 顺序一致（%d 张）" % b.enemy_deck.size())
	_check(_ids(b2.discard) == _ids(b.discard) and _ids(b2.enemy_discard) == _ids(b.enemy_discard),
		"[2] discard / enemy_discard 张数 + id 顺序一致（%d / %d 张）" % [b.discard.size(), b.enemy_discard.size()])

	var unit_diff: Array = []
	for line in Board.LINES:
		for i in range(Board.SLOT_COUNT):
			var ua: Unit = b.board.unit_at(str(line), i)
			var ub: Unit = b2.board.unit_at(str(line), i)
			if ua == null and ub == null:
				continue
			if ua == null or ub == null:
				unit_diff.append("%s[%d] 空位不一致" % [str(line), i])
				continue
			if not _unit_eq(ua, ub):
				unit_diff.append("%s[%d] %s 字段不一致" % [str(line), i, ua.id])
	_check(unit_diff.is_empty(), "[2] 三条线每个座位的单位逐字段一致（id / hp / attack / shield / auras / buffs / 行动标记…）%s" % (
		"" if unit_diff.is_empty() else "差异：" + str(unit_diff)))
	for line in Board.LINES:
		var ids_a: Array = []
		var ids_b: Array = []
		for i in range(Board.SLOT_COUNT):
			var ua2: Unit = b.board.unit_at(str(line), i)
			var ub2: Unit = b2.board.unit_at(str(line), i)
			ids_a.append(ua2.id if ua2 != null else "<empty>")
			ids_b.append(ub2.id if ub2 != null else "<empty>")
		_check(ids_a == ids_b, "[2] %s 五个座位的 id 与顺序一致：%s" % [str(line), str(ids_a)])

	_check(_json_eq(b2.fields, b.fields), "[2] fields（双方场地 id/name/abilities/turns）一致（%d 条）" % (b.fields["player"].size() + b.fields["enemy"].size()))
	_check(_json_eq(b2.equips, b.equips), "[2] equips（制式装备）一致（%d 件）" % (b.equips["player"].size() + b.equips["enemy"].size()))
	_check(_json_eq(_counter_sig(b2), _counter_sig(b)), "[2] counters（card id / effect_id / cond / armed_serial）一致")
	_check(_json_eq(b2.grave, b.grave), "[2] grave 一致（%d 条）" % b.grave.size())
	_check(_json_eq(b2.nation_id, b.nation_id) and _json_eq(b2.nation_charge, b.nation_charge) and _json_eq(b2.nation_claimed, b.nation_claimed),
		"[2] nation_id / nation_charge（%d）/ nation_claimed 一致" % int(b2.nation_charge.get("player", 0)))
	_check(str(b2.turn_owner) == str(b.turn_owner), "[2] turn_owner 一致（%s）" % str(b2.turn_owner))
	_check(int(b2.turn_serial) == int(b.turn_serial), "[2] turn_serial 一致（%d）" % int(b2.turn_serial))
	_check(bool(b2.opening_phase) == bool(b.opening_phase), "[2] opening_phase 一致（%s）" % str(bool(b2.opening_phase)))
	_check(str(b2.first_move) == str(b.first_move), "[2] first_move 一致（%s）" % str(b2.first_move))
	_check(_json_eq(b2.draw_blocked, b.draw_blocked) and _json_eq(b2.active_used, b.active_used),
		"[2] draw_blocked / active_used 一致（active_used=%s）" % str(b2.active_used.get("player", [])))
	_check(_json_eq(b2.insight, b.insight) and _json_eq(b2.akasha_rare, b.akasha_rare), "[2] insight / akasha_rare 一致")
	_check(_json_eq(b2.draw_count, b.draw_count) and _json_eq(b2.discard_count, b.discard_count), "[2] draw_count / discard_count 一致")
	_check(int(b2.fatigue_cnt) == int(b.fatigue_cnt) and int(b2.enemy_fatigue_cnt) == int(b.enemy_fatigue_cnt), "[2] fatigue_cnt / enemy_fatigue_cnt 一致")
	_check(int(b2.enemy_turns_taken) == int(b.enemy_turns_taken) and bool(b2.mulligan_used) == bool(b.mulligan_used) and bool(b2.enemy_mulligan_used) == bool(b.enemy_mulligan_used),
		"[2] enemy_turns_taken / mulligan_used / enemy_mulligan_used 一致（%d / %s / %s）" % [int(b2.enemy_turns_taken), str(bool(b2.mulligan_used)), str(bool(b2.enemy_mulligan_used))])
	_check(_json_eq(b2.team_blessings, b.team_blessings), "[2] team_blessings 一致（%s）" % str(b2.team_blessings.get("player", [])))
	_check(int(b2.rng.seed) == int(b.rng.seed) and int(b2.rng.state) == int(b.rng.state), "[2] rng seed + state 一致（64 位十进制字符串存读）")
	_check(int(b2.rng.randi()) == int(b.rng.randi()), "[2] rng 状态一致：还原后下一个随机数相同")
	_check(int(b2.ai_seed) == int(b.ai_seed) and is_equal_approx(float(b2.ai_noise), float(b.ai_noise)), "[2] ai_seed / ai_noise 一致")
	_check(_json_eq(b2.ai_profiles, b.ai_profiles) and _json_eq(b2.ai_sides, b.ai_sides), "[2] ai_profiles / ai_sides 一致")
	_check(b2.log_lines == b.log_lines and b2.get_log() == b.get_log(), "[2] log_lines 一致（%d 行，get_log() 可续上）" % b.log_lines.size())
	_check(b2.player != null and _unit_eq(b2.player, b.player) and b2.enemies.size() == b.enemies.size() and _unit_eq(b2.enemies[0], b.enemies[0]),
		"[2] 化身（player / enemies[0]）整份 Unit 一致")

	print("[3] 还原后还能继续动")
	var snap_before: Dictionary = b2.snapshot()
	_check(snap_before.has("hand") and snap_before.has("lines") and (snap_before.get("hand", []) as Array).size() == b2.hand.size(),
		"[3] 还原后 snapshot() 正常，手牌张数一致（%d）" % b2.hand.size())
	_check(not bool(snap_before.get("is_over", true)) and not bool(snap_before.get("opening_phase", true)),
		"[3] 还原后不在换牌阶段 / 对局未结束")
	var before_turn: int = int(b2.turn)
	b2.end_player_turn()
	_check(str(b2.turn_owner) == "enemy", "[3] 还原后 end_player_turn() 生效：turn_owner=enemy")
	var steps := _run_ai_to_player(b2)
	_check(b2.is_over() or (str(b2.turn_owner) == "player" and int(b2.turn) == before_turn + 1),
		"[3] 还原后 AI 按步跑完并回到下一个玩家回合（turn %d → %d，ai_step %d 次）" % [before_turn, int(b2.turn), steps])
	var played_after := 0
	if not b2.is_over() and str(b2.turn_owner) == "player":
		played_after = _play_units(b2, 1)
	_check(b2.is_over() or played_after >= 1, "[3] 还原后还能打出合法单位牌（出牌 %d 张，energy=%d，手牌 %d）" % [played_after, int(b2.energy), b2.hand.size()])


# ================================================================ [4] 异态：全字段 Unit / 引用映射

func _test_exotic_state() -> void:
	print("[4] 异态：Unit 全字段 / 钳击 / 待指定部署 / 共存表 / 改过费的卡 / 待抉择 / 反制卡")
	var b := _build_battle(424242)
	var u1 := Unit.from_dict({
		"id": "probe_a", "name": "探针甲", "hp": 9, "attack": 3, "shield": 1,
		"element": "fire", "owner": "player", "unit_class": "infantry",
		"operation_cost": 2, "keywords": ["guard"], "abilities": ["probe_ab"], "immunities": ["hydro"],
	})
	u1.hp = 5
	u1.max_hp = 9
	u1.shield = 4
	u1.attack = 6
	u1.base_attack = 3
	u1.has_moved = true
	u1.has_attacked = true
	u1.attack_count = 2
	u1.auras.append({"element": "hydro", "amount": 1.5, "duration": 2, "innate": false})
	u1.auras.append({"element": "cryo", "amount": 2.0, "duration": 0, "innate": true})
	u1.innate_template.append({"element": "cryo", "amount": 2.0, "duration": 0, "innate": true})
	u1.innate_timer = 1
	u1.keywords.append("fury")
	u1.abilities.append("probe_ab2")
	u1.fired_effects.append("probe_once")
	u1.smoke = true
	u1.bulwark = 1
	u1.advocate = 2
	u1.marked = 3
	u1.damage_taken = 4
	u1.bulwark_progress = 3
	u1.bulwark_enabled = true
	u1.bulwark_gained = true
	u1.nightsoul = 2
	u1.reborn_once = true
	u1.taunt = 2
	u1.reflect = 1
	u1.reflect_used = true
	u1.reaction_tier = "lunar"
	u1.buffs.append(Buff.make("rally", 2, 3))
	u1.buffs.append(Buff.make("no_counter", 1, 1))
	var placed_a: bool = b.board.place(u1, "front", 0)
	var u2 := Unit.from_dict({"id": "probe_b", "name": "探针乙", "hp": 4, "attack": 2, "owner": "player", "unit_class": "archer"})
	var placed_b: bool = b.board.place(u2, "player_support", 1)
	_check(placed_a and placed_b, "[4] 探针甲 / 探针乙放进 front:0 / player_support:1")

	var spec := {"kind": "stat_mod", "stat": "attack", "value": 2}
	b.pincer_links[u1.get_instance_id()] = u2
	b.pincer_links[u2.get_instance_id()] = u1
	b.pincer_specs[u1.get_instance_id()] = spec.duplicate(true)
	b.pincer_specs[u2.get_instance_id()] = spec.duplicate(true)
	b.pincer_pending["player"] = u2
	b.pending_deploy = {"unit": u1, "effects": [{"kind": "damage", "value": 1, "scope": "enemy_unit", "name": "探针"}]}
	b.coexist_settled[u1.get_instance_id()] = ["鉴定"]
	b.counters["player"].append({
		"card": Card.from_dict({"id": "probe_counter_card", "name": "探针反制", "type": "counter", "effect": "probe"}),
		"effect_id": "probe_counter", "cond": "enemy_order", "armed_serial": 7,
	})
	b.pending_choice = {
		"owner": "player",
		"source_card": Card.from_dict({"id": "probe_choice", "name": "探针抉择", "type": "order", "effect": "probe"}),
		"options": [{"label": "探针选项", "add_card": "footman"}],
	}
	b._last_order_card = {"id": "probe_order", "name": "探针指令", "type": "order", "cost": 3}
	# 改过费的卡（模拟「镜像」复制对手指令后 cost=0）：普通卡只存 id，改过的卡要带完整字段。
	var altered: Card = null
	for c in b.hand:
		if c != null and c.cost > 0:
			altered = c
			break
	var altered_idx: int = b.hand.find(altered)
	if altered != null:
		altered.cost = 0

	var state: Dictionary = SaveState.capture(b)
	var ovs: Array = state.get("hand_override", [])
	var ov_ok: bool = altered_idx >= 0 and altered_idx < ovs.size() and typeof(ovs[altered_idx]) == TYPE_DICTIONARY
	var normal_null: bool = ovs.size() == b.hand.size() and ovs.size() >= 2 and ovs[(altered_idx + 1) % ovs.size()] == null
	_check(ov_ok and normal_null, "[4] 改过费的卡进了 hand_override（完整字典），普通卡对应位置是 null（只存 id）")
	var parsed = JSON.parse_string(JSON.stringify(state))
	_check(typeof(parsed) == TYPE_DICTIONARY and parsed.has("hand_override") and parsed.has("board") and parsed.has("rng"),
		"[4] 异态存档（含 override / board / rng / pincer…）可 JSON 往返")
	var b2 := _build_battle(424242)
	var applied2: bool = SaveState.apply(b2, parsed)
	_check(applied2, "[4] JSON 往返后的异态存档 apply 返回 true")

	var r1: Unit = b2.board.unit_at("front", 0)
	var r2: Unit = b2.board.unit_at("player_support", 1)
	_check(r1 != null and r2 != null and r1.id == "probe_a" and r2.id == "probe_b", "[4] 探针单位回到原座位（front:0 / player_support:1）")
	_check(r1 != null and _json_eq(SaveState.unit_to_dict(r1), SaveState.unit_to_dict(u1)),
		"[4] 探针甲 Unit 全字段经 JSON 往返逐项一致（%d 个键）" % SaveState.unit_to_dict(u1).size())
	_check(r1 != null and r1.buffs.size() == 2 and r1.buffs[0].kind == "rally" and r1.buffs[0].stacks == 3 and r1.buffs[0].duration == 2 and r1.buffs[1].kind == "no_counter" and r1.buffs[1].stacks == 1 and r1.buffs[1].duration == 1,
		"[4] buffs 的 kind / stacks / duration 逐项还原（rally×3(2) + no_counter×1(1)）")
	_check(r1 != null and r1.auras.size() == 2 and is_equal_approx(float(r1.auras[0].get("amount", 0.0)), 1.5) and int(r1.auras[0].get("duration", 0)) == 2 and not bool(r1.auras[0].get("innate", true)) and bool(r1.auras[1].get("innate", false)) and r1.innate_template.size() == 1 and r1.innate_timer == 1,
		"[4] auras（float amount / duration / innate 盾）+ innate_template + innate_timer 还原")
	_check(r1 != null and r1.has_moved and r1.has_attacked and r1.attack_count == 2 and r1.fired_effects.has("probe_once") and r1.smoke and r1.bulwark == 1 and r1.advocate == 2 and r1.marked == 3 and r1.damage_taken == 4 and r1.bulwark_progress == 3 and r1.bulwark_enabled and r1.bulwark_gained and r1.nightsoul == 2 and r1.reborn_once and r1.taunt == 2 and r1.reflect == 1 and r1.reflect_used and r1.reaction_tier == "lunar" and r1.base_attack == 3 and r1.shield == 4 and r1.hp == 5 and r1.max_hp == 9 and r1.attack == 6,
		"[4] 行动标记 / 状态标记 / 反应档位 / base_attack / hp / attack / shield 逐项还原")

	_check(r1 != null and r2 != null and b2.pincer_links.get(r1.get_instance_id(), null) == r2 and b2.pincer_links.get(r2.get_instance_id(), null) == r1,
		"[4] 钳击双向链接指向还原后的新 Unit 对象（不是旧 instance_id）")
	_check(r1 != null and _json_eq(b2.pincer_active(r1), spec), "[4] pincer_specs 跟着新 instance_id 还原，pincer_active() 生效")
	_check(r2 != null and b2.pincer_pending.get("player", null) == r2, "[4] pincer_pending 映射回新 Unit")
	var pd_eff: Array = b2.pending_deploy.get("effects", [])
	_check(r1 != null and b2.pending_deploy.get("unit", null) == r1 and pd_eff.size() == 1 and int((pd_eff[0] as Dictionary).get("value", 0)) == 1 and b2.has_pending_deploy(),
		"[4] pending_deploy（单位引用 + effects）还原")
	_check(r1 != null and b2.coexist_settled.has(r1.get_instance_id()) and (b2.coexist_settled.get(r1.get_instance_id(), []) as Array) == ["鉴定"],
		"[4] coexist_settled 的 instance_id 键重映射到新 Unit")
	var c2: Array = b2.counters.get("player", [])
	_check(c2.size() == 1 and str((c2[0] as Dictionary).get("effect_id", "")) == "probe_counter" and (c2[0] as Dictionary).get("card") is Card and ((c2[0] as Dictionary).get("card") as Card).id == "probe_counter_card" and int((c2[0] as Dictionary).get("armed_serial", -1)) == 7,
		"[4] counters 里的 Card 重建为 Card 对象（id / effect_id / cond / armed_serial 一致）")
	var restored_choice_card: Card = null
	if b2.pending_choice.get("source_card") is Card:
		restored_choice_card = b2.pending_choice["source_card"]
	_check(b2.choice_pending() and b2.choice_owner() == "player" and restored_choice_card != null and restored_choice_card.id == "probe_choice" and (b2.pending_choice.get("options", []) as Array).size() == 1,
		"[4] pending_choice（source_card 重建为 Card + options）还原")
	_check(altered != null and altered_idx >= 0 and altered_idx < b2.hand.size() and b2.hand[altered_idx].id == altered.id and b2.hand[altered_idx].cost == 0,
		"[4] 改过费的卡（cost=0）经 hand_override 还原、id 不变（%s）" % (altered.id if altered != null else "?"))
	_check(_json_eq(b2._last_order_card, b._last_order_card), "[4] _last_order_card（镜像原型）还原")
	# 还原后的待抉择要能真的点下去：手牌 +1，选项里写的是真实卡 id。
	var hand_before: int = b2.hand.size()
	var choice_done: bool = b2.resolve_choice(0)
	_check(choice_done and not b2.choice_pending() and b2.hand.size() == hand_before + 1 and b2.hand[b2.hand.size() - 1].id == "footman",
		"[4] 还原后的待抉择可正常 resolve_choice(0)：手牌 +1（footman）")


# ================================================================ [5] 静态接线

func _test_static_wiring() -> void:
	print("[5] 静态接线：menu_screen / battle_screen / game_state / save_state")
	var menu_src := FileAccess.get_file_as_string("res://src/ui/menu_screen.gd")
	var battle_src := FileAccess.get_file_as_string("res://src/ui/battle_screen.gd")
	var gs_src := FileAccess.get_file_as_string("res://src/ui/game_state.gd")
	_check(ResourceLoader.exists("res://src/core/save_state.gd"), "[5] src/core/save_state.gd 存在")
	_check(menu_src.contains("SaveSystem.load_game") and menu_src.contains("GameState.resume_state = st"),
		"[5] menu_screen._on_continue 用 SaveSystem.load_game 并把结果交给 GameState.resume_state")
	_check(menu_src.contains("if st.is_empty():") and menu_src.contains("GameState.tutorial_deck = \"\""),
		"[5] menu_screen 空档直接 return，并清教学标记")
	_check(battle_src.contains("GameState.resume_state") and battle_src.contains("SaveState.apply(battle, resumed)"),
		"[5] battle_screen 读取 GameState.resume_state 并 SaveState.apply 回建好的 Battle")
	_check(battle_src.contains("SaveState.capture(battle)") and battle_src.contains("SaveSystem.save_game(st, 1)"),
		"[5] battle_screen 在玩家回合自动 SaveState.capture → SaveSystem.save_game(槽 1)")
	_check(battle_src.contains("SaveSystem.delete_save(1)") and battle_src.contains("_saved_turn = -1"),
		"[5] battle_screen 对局结束 delete_save(1) 并重置 _saved_turn")
	_check(battle_src.contains("func _on_restart") and battle_src.contains("_saved_turn"),
		"[5] battle_screen._on_restart / 新局路径有 _saved_turn 记账")
	_check(gs_src.contains("static var resume_state: Dictionary = {}") and gs_src.contains("resume_state = {}"),
		"[5] GameState 有 static var resume_state 且 reset() 清空")
	var scr = load("res://src/core/save_state.gd")
	var api_ok: bool = scr != null and scr.has_method("capture") and scr.has_method("apply") and scr.has_method("unit_to_dict") and scr.has_method("unit_from_dict")
	_check(api_ok, "[5] save_state.gd 提供 capture / apply / unit_to_dict / unit_from_dict 四个静态入口")
