extends SceneTree
## 词条自检：17 种词条逐个验证「真的有效果」。
##
## 【为什么需要这个文件】
## 词条是「数据表里写了、卡面也印了，但代码里可能一次都没调用」的高危区 ——
## 这次就踩到两个：警戒（22 张卡在用，battle.gd 里零调用）和动员（只有谓词没接线）。
## 卡面说有效果、实际没效果，比词条少几种更糟：玩家会以为自己在打配合，其实在白打。
##
## 用法：godot --headless --path . --script res://tools/keyword_check.gd
## 每一项都只用一个最小场景验证「机制存在」，不测数值（数值归 balance_sim 管）。

var _checks := 0
var _fails := 0
var _table: ReactionTable


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
	print(("  [ok]   " if cond else "  [FAIL] ") + msg)


func _battle(seed_value: int = 7):
	var b := Battle.new()
	if _table == null:
		_table = ReactionTable.new()
		_table.load_from_file("res://data/tables/reactions.json")
	var p := Unit.from_dict({"id": "p", "name": "P", "hp": 60})
	var e := Unit.from_dict({"id": "e", "name": "E", "hp": 60})
	var enemies: Array[Unit] = [e]
	var deck: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	b.setup(p, enemies, deck, _table, seed_value)
	b.ai_sides = {"player": false, "enemy": false}
	b.energy = 20
	b.enemy_energy = 20
	return b


func _u(uid: String, hp: int, atk: int, kws: Array, owner: String = "player", cls: String = "infantry") -> Unit:
	return Unit.from_dict({
		"id": uid, "name": uid, "hp": hp, "attack": atk, "owner": owner,
		"keywords": kws, "unit_class": cls, "operation_cost": 1,
	})


func _initialize() -> void:
	print("========== 词条机制自检（17 种） ==========")
	_k_blitz()
	_k_guard()
	_k_smokescreen()
	_k_fury()
	_k_ambush()
	_k_heavy_armor()
	_k_shock()
	_k_bond()
	_k_alpine()
	_k_pincer()
	_k_intel()
	_k_covert()
	_k_salvage()
	_k_mobilize()
	_k_veteran()
	_k_overwatch()
	_k_entrench()
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [_checks, _fails])
	# preflight / run_tests 都靠这一行判定，缺了会被当成「没过」
	print("PASS" if _fails == 0 else "FAIL")
	quit(1 if _fails > 0 else 0)


func _k_blitz() -> void:
	var b = _battle()
	var u := _u("blitz", 4, 2, ["blitz"])
	b.board.place(u, "player_support", 1)
	u.has_moved = true
	u.has_attacked = true
	u.reset_actions()
	_ok(u.can_move() and u.can_attack(), "[闪击] 进场当回合就能移动与攻击")


func _k_guard() -> void:
	var b = _battle()
	var g := _u("guard", 6, 1, ["guard"])
	var soft := _u("soft", 3, 1, [])
	b.board.place(g, "player_support", 1)
	b.board.place(soft, "player_support", 2)
	var foe := _u("foe", 5, 3, [], "enemy")
	b.board.place(foe, "front", 2)
	# 打 soft 应该被 guard 挡住（攻击能到 front 与 player_support，guard 在同线相邻）
	_ok(not b.attack_unit(foe, soft), "[护卫] 相邻友军受保护，必须先打护卫")
	_ok(b.attack_unit(foe, g), "[护卫] 直接打护卫是允许的")


func _k_smokescreen() -> void:
	var b = _battle()
	var s := _u("smoke", 5, 2, ["smokescreen"], "enemy")
	b.board.place(s, "enemy_support", 2)
	var atk := _u("atk", 5, 3, [])
	b.board.place(atk, "front", 2)
	# turn 还是 0 → _turn_of("enemy") <= 1，应被拒
	_ok(not b.attack_unit(atk, s), "[烟幕] 第一个己方回合内不能被攻击")


func _k_fury() -> void:
	var b = _battle()
	# 注意：core 里同一条线的单位互相打不到（_line_span_to 只认相邻线 + 空军），
	# 所以靶子必须放到相邻的敌方支援线。
	var f := _u("fury", 8, 2, ["fury"])
	b.board.place(f, "front", 1)
	var t1 := _u("t1", 6, 1, [], "enemy")
	var t2 := _u("t2", 6, 1, [], "enemy")
	b.board.place(t1, "enemy_support", 1)
	b.board.place(t2, "enemy_support", 2)
	_ok(b.attack_unit(f, t1), "[狂怒] 第一次攻击成功")
	_ok(f.can_attack(), "[狂怒] 攻击一次后仍能再攻击")
	_ok(b.attack_unit(f, t2), "[狂怒] 第二次攻击也成功")
	_ok(not f.can_attack(), "[狂怒] 两次之后不能再攻击（has_attacked=%s can=%s hp=%d）" % [str(f.has_attacked), str(f.can_attack()), f.hp])


func _k_ambush() -> void:
	var b = _battle()
	var a := _u("amb", 6, 4, ["ambush"])
	var foe := _u("foe", 10, 2, [], "enemy")
	b.board.place(a, "player_support", 1)
	b.board.place(foe, "front", 1)
	var hp0: int = foe.hp
	b.attack_unit(foe, a)
	_ok(foe.hp < hp0, "[伏击] 被攻击时先反伤（%d → %d）" % [hp0, foe.hp])


func _k_heavy_armor() -> void:
	var b = _battle()
	var t := _u("tank", 10, 1, ["heavy_armor:2"])
	var foe := _u("foe", 10, 5, [], "enemy")
	b.board.place(t, "player_support", 1)
	b.board.place(foe, "front", 1)
	var hp0: int = t.hp
	b.attack_unit(foe, t)
	var lost: int = hp0 - t.hp
	_ok(lost > 0 and lost < 5, "[重甲 2] 受到 5 点只掉 %d 点（减免生效）" % lost)


func _k_shock() -> void:
	var b = _battle()
	var s := _u("shock", 8, 3, ["shock"])
	var foe := _u("foe", 10, 4, [], "enemy")
	b.board.place(s, "front", 1)
	b.board.place(foe, "front", 2)
	var hp0: int = s.hp
	b.attack_unit(s, foe)
	_ok(s.hp == hp0, "[震慑] 被它攻击的单位不会反击（攻方血量不变）")


func _k_bond() -> void:
	var b = _battle()
	var a := _u("a", 5, 2, ["bond"], "player", "tank")
	var c := _u("c", 5, 2, [], "player", "tank")
	b.board.place(a, "player_support", 1)
	var before := b.stat_of(a, "attack")
	b.board.place(c, "player_support", 2)
	var after := b.stat_of(a, "attack")
	_ok(after == before + 1, "[羁绊] 每多一个同兵科友军攻击力 +1（%d → %d）" % [before, after])


func _k_alpine() -> void:
	var b = _battle()
	var a := _u("alp", 5, 2, ["alpine"])
	b.board.place(a, "player_support", 1)
	var base: int = b.stat_of(a, "attack")
	b.board.move("player_support", 1, "front", 1)
	var front: int = b.stat_of(a, "attack")
	_ok(front == base + 2, "[山地] 在前线时攻击力 +2（%d → %d）" % [base, front])


func _k_pincer() -> void:
	# 【新语义（第二十一轮重做）】钳击不再是「左右都有友军就 +2」的站位奖励，
	# 而是 KARDS 式「部署时指定一个友方单位当搭档，两者共享 X；任一方离场即同时失效」。
	# 旧断言检查的是已经被删掉的站位逻辑，永远不可能绿 —— 这里改成验新语义。
	# 逐条细节（X 取发起方、离场归零、AI 自动挑搭档、cancel）在 tests/pincer_test.gd。
	var b = _battle()
	var p := _u("pin", 5, 2, ["pincer"])
	var mate := _u("mate", 5, 1, [])
	# support 线的 0 号格永远是总部，普通单位从 1 号格起放（放 0 号格会被 HQ 顶掉、
	# 于是 units_on_board 里查不到这个单位，_link_pincer 的「必须在场上」检查会拒绝）。
	b.board.place(p, "player_support", 1)
	b.board.place(mate, "player_support", 2)
	var before := b.stat_of(p, "attack")
	_ok(b.set_pincer_partner_unit(p, mate), "[钳击] 能指定友方单位当搭档")
	var after_p: int = b.stat_of(p, "attack")
	var after_m: int = b.stat_of(mate, "attack")
	_ok(after_p == before + 2, "[钳击] 钳击方获得 +2（%d → %d）" % [before, after_p])
	_ok(after_m == 3, "[钳击] 搭档共享同一个 X（%d → %d）" % [1, after_m])


func _k_intel() -> void:
	var b = _battle()
	var card := Card.from_dict({
		"id": "spy", "name": "斥候", "type": "unit", "cost": 1,
		"attack": 1, "defense": 2, "unit_class": "infantry",
		"keywords": ["intel"], "count": 1,
	})
	b.hand.append(card)
	var before: int = b.log_lines.size()
	b.play_card(card, b.player)
	var txt := "\n".join(b.log_lines.slice(before))
	_ok(txt.find("情报") >= 0, "[情报] 进场时战报里出现对手牌库顶信息")


func _k_covert() -> void:
	var b = _battle()
	var c := _u("cov", 5, 2, ["covert"], "enemy")
	b.board.place(c, "enemy_support", 1)
	var atk := _u("atk", 5, 3, [])
	b.board.place(atk, "front", 1)
	_ok(not b.attack_unit(atk, c), "[隐蔽] 步兵不能主动选它为攻击目标")
	# 炮兵无视隐蔽
	var arty := _u("arty", 5, 3, [], "player", "artillery")
	b.board.place(arty, "front", 3)
	_ok(b.attack_unit(arty, c), "[隐蔽] 炮兵（无视目标限制）可以打它")


func _k_salvage() -> void:
	var b = _battle()
	var s := _u("salv", 1, 1, ["salvage"])
	var foe := _u("foe", 10, 9, [], "enemy")
	b.board.place(s, "front", 1)
	b.board.place(foe, "enemy_support", 1)
	var hand0: int = b.hand.size()
	b.attack_unit(foe, s)
	_ok(b.hand.size() == hand0 + 1, "[回收] 阵亡时抽 1 张（手牌 %d → %d）" % [hand0, b.hand.size()])


func _k_mobilize() -> void:
	var b = _battle()
	var nb := _u("nb", 6, 2, [])
	b.board.place(nb, "player_support", 1)
	var card := Card.from_dict({
		"id": "mob", "name": "动员兵", "type": "unit", "cost": 1,
		"attack": 1, "defense": 2, "unit_class": "infantry",
		"keywords": ["mobilize"], "count": 1,
	})
	b.hand.append(card)
	var atk0: int = nb.attack
	b.play_card(card, b.player)
	_ok(nb.attack == atk0 + 1, "[动员] 进场时相邻友军攻击力 +1（%d → %d）" % [atk0, nb.attack])


func _k_veteran() -> void:
	var b = _battle()
	var v := _u("vet", 8, 2, ["veteran"])
	b.board.place(v, "front", 1)
	var foe := _u("foe", 20, 1, [], "enemy")
	b.board.place(foe, "enemy_support", 1)
	var atk0: int = v.attack
	var hp0: int = v.max_hp
	b.attack_unit(v, foe)
	_ok(v.attack == atk0 + 1 and v.max_hp == hp0 + 1,
		"[老兵] 首次造成伤害后攻防各 +1（攻 %d → %d，最大生命 %d → %d）" % [atk0, v.attack, hp0, v.max_hp])


func _k_overwatch() -> void:
	var b = _battle()
	var w := _u("watch", 10, 3, ["overwatch"], "enemy")
	b.board.place(w, "enemy_support", 2)
	var mv := _u("mv", 10, 2, [])
	b.board.place(mv, "player_support", 1)
	var hp0: int = mv.hp
	b.move_unit(mv, "front", 1)
	_ok(mv.hp == hp0 - 2, "[警戒] 移动进射程后挨 2 点（%d → %d）" % [hp0, mv.hp])
	# 反例：没有警戒就不该挨
	var b2 = _battle()
	var plain := _u("plain", 10, 3, [], "enemy")
	b2.board.place(plain, "enemy_support", 2)
	var mv2 := _u("mv2", 10, 2, [])
	b2.board.place(mv2, "player_support", 1)
	var hp2: int = mv2.hp
	b2.move_unit(mv2, "front", 1)
	_ok(mv2.hp == hp2, "[警戒] 没有警戒的单位不会造成伤害（反例）")


func _k_entrench() -> void:
	var b = _battle()
	var e := _u("ent", 5, 2, ["entrench_kw"])
	b.board.place(e, "player_support", 1)
	_ok(not e.can_move(), "[固守] 不能移动")
	var base: int = b.stat_of(e, "defense")
	var foe := _u("foe", 10, 6, [], "enemy")
	b.board.place(foe, "front", 1)
	var hp0: int = e.hp
	b.attack_unit(foe, e)
	_ok(hp0 - e.hp < 6, "[固守] 防御 +2 生效（受到 6 点只掉 %d 点，stat=%d）" % [hp0 - e.hp, base])
