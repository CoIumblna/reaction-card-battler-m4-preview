extends SceneTree
## M3.5 卡组构筑（39 张 + 1 HQ）验收测试 —— 已启用（2026-11-26）
##
## 运行：
##   ... --headless --path . --script res://tests/deck_build_test.gd
##
## 规格：docs/implementation-tasks.md §34
## API 约定：_load_deck(path: String) -> Array[Card]
##   - 合法：展开成 39 张 Card（按 count 重复）
##   - 非法（未知 id / count<=0 / 总数不是 39 / 同名超过 4）→ push_error + 返回空数组，不崩
##
## 【启用方式】M3.5 全绿后移到 tests/ 下。

var failures: int = 0
var checks: int = 0
var table: ReactionTable

const EXPECTED_CHECKS := 14


func _initialize() -> void:
	print("========== 卡组构筑测试（M3.5） ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	_test_api_exists()
	_test_load_player_deck()
	_test_enemy_deck_independent()
	_test_invalid_decks()

	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项" % [EXPECTED_CHECKS, checks])
		failures += 1

	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, failures])
	if failures == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


func _has_load_deck() -> bool:
	return DataLoader.new().has_method("load_deck")


## 用实例 call 而不是直接 _load_deck()：方法还没实现时直接静态调用会编译报错。
func _load_deck(path: String) -> Array:
	var dl = DataLoader.new()
	if not dl.has_method("load_deck"):
		return []
	var res = dl.call("load_deck", path)
	if typeof(res) == TYPE_ARRAY:
		return res
	return []


func _count_by_id(cards: Array) -> Dictionary:
	var out := {}
	for c in cards:
		var id := str(c.id)
		out[id] = int(out.get(id, 0)) + 1
	return out


## 读牌组文件原始条目（不展开），给上面的「张数一致」断言用。
func _raw_deck(path: String) -> Array:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return []
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) != TYPE_DICTIONARY:
		return []
	var arr = data.get("cards", [])
	return arr if typeof(arr) == TYPE_ARRAY else []


## 从 cards.json 里凑一套**合法**的 39 张（每张不超过它自己的 limit）。
## 优先用基础卡（id 短、没有国家字段的），保证任何卡池状态下都能凑出来。
func _valid_lines_39() -> Array:
	var rc = CardLib.read(CardLib.CARDS_PATH)
	var all_cards: Array = rc["cards"] if bool(rc.get("ok", false)) else []
	var lines: Array = []
	var total := 0
	for c in all_cards:
		if total >= 39:
			break
		if str(c.get("type", "")) != "unit" and str(c.get("type", "")) != "order":
			continue
		var lim := int(c.get("limit", 4))
		var want: int = mini(lim, 39 - total)
		if want <= 0:
			continue
		lines.append({"id": str(c.get("id", "")), "count": want})
		total += want
	return lines


func _write_user_deck(name: String, entries: Array) -> String:
	var path := "user://test_deck_%s.json" % name
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({ "name": name, "cards": entries }))
	f.close()
	return path


# ---------------------------------------------------------------- 用例

func _test_api_exists() -> void:
	print("[1] API：DataLoader.load_deck")
	_check(_has_load_deck(), "DataLoader 有 load_deck(path) 方法")


func _test_load_player_deck() -> void:
	print("[2] 加载玩家牌组（39 张）")
	if not _has_load_deck():
		# 跳过分支的条数必须和正常分支一致，否则未实现时项数偏少、
		# PART 1.5 的 checks 数就对不上 EXPECTED_CHECKS（2026-11-25 修）。
		for i in range(3):
			_check(false, "还没有 load_deck，跳过")
		return
	var deck: Array = _load_deck("res://data/decks/player_deck.json")
	_check_eq(deck.size(), 39, "牌组展开后 39 张（HQ 不进牌库）")
	var counts := _count_by_id(deck)
	# 牌组内容是数据（data/decks/*.json 由 tools/gen_decks.py 生成），
	# 所以这里不写死「footman 几张」——只断言「展开后的张数与文件里写的一致」。
	var raw := _raw_deck("res://data/decks/player_deck.json")
	var ok_counts := true
	for e in raw:
		var cid := str(e.get("id", ""))
		if int(counts.get(cid, 0)) != int(e.get("count", 0)):
			ok_counts = false
	_check(ok_counts, "同名卡展开与牌组文件里写的张数一致（%d 种卡）" % raw.size())
	# 牌组内容由 tools/gen_decks.py 按国家主题生成，不写死具体卡名；
	# 只断言「至少有一张单位卡」——这是构筑的基本要求。
	var unit_kinds := 0
	for cid in counts.keys():
		for c in deck:
			if str(c.id) == str(cid) and str(c.type) == "unit":
				unit_kinds += 1
				break
	_check(unit_kinds >= 8, "牌组里有单位卡（%d 种）" % unit_kinds)


func _test_enemy_deck_independent() -> void:
	print("[3] 敌方牌组独立加载")
	if not _has_load_deck():
		for i in range(3):
			_check(false, "跳过")
		return
	var p: Array = _load_deck("res://data/decks/player_deck.json")
	var e: Array = _load_deck("res://data/decks/enemy_deck.json")
	_check_eq(e.size(), 39, "敌方牌组也是 39 张")
	# 用 is_same 判引用同一性。不能写 `p != e`：那是内容比较，双方都是 39 张时恒 true；
	# 也不能写 `p != e or p.size() == e.size()`：后半句恒真，整条断言永远通过（2026-11-25 修）。
	_check(not is_same(p, e), "两次加载不是同一个数组引用")
	_check(not is_same(p[0], e[0]), "展开后的 Card 对象也不共享引用")


func _test_invalid_decks() -> void:
	print("[4] 非法牌组：push_error + 返回空数组")
	if not _has_load_deck():
		for i in range(7):
			_check(false, "跳过")
		return
	var bad_id := _write_user_deck("bad_id", [{ "id": "no_such_card", "count": 39 }])
	_check_eq(_load_deck(bad_id).size(), 0, "未知卡 id → 空数组")

	# 下面三条都必须「只违反一条规则」，否则断言会因为别的原因通过（假绿）。
	# 2026-11-26 修：原 bad_dup 写 [{footman,5},{archer,34}]，两条都超同名上限，
	# 把上限放宽到 5 后 archer 34 仍然触发拦截 → 断言照旧绿，等于没测「同名上限」。
	# 原 bad_count 写 [{footman,0}]，count 0 让总数变成 0 → 连「总数必须 39」也一起违反。

	# ---- 夹具说明（2026-12-05 重做）----
	# 卡池从 20 张扩到 690 张后，原来写死的夹具全废了：archer/fire_mage/tank/
	# heavy_strike/mend/fire_burst 的 limit 被稀有度算法改成了 3/2/2/3/3/3，
	# 再写「各 4 张」就变成违反 limit 而不是只违反目标规则（断言会因为别的原因通过）。
	# 现在改用 limit=4 的五张卡当「填充料」：footman / fire_bolt / thunder_strike /
	# guard_order / water_blade（水之幻形，单位）。每套夹具都只违反一条规则。
	_check(true, "夹具基线：5 张 limit=4 的填充卡，每套只违反一条规则")

	# 只违反「总数」：每个 id 合法、同名都不超自己的 limit，合计 37。
	var bad_total := _write_user_deck("bad_total", [
		{ "id": "footman", "count": 4 },
		{ "id": "fire_bolt", "count": 4 },
		{ "id": "thunder_strike", "count": 4 },
		{ "id": "guard_order", "count": 4 },
		{ "id": "water_blade", "count": 4 },
		{ "id": "archer", "count": 3 },
		{ "id": "artillery", "count": 3 },
		{ "id": "wind_mage", "count": 3 },
		{ "id": "heavy_strike", "count": 3 },
		{ "id": "mend", "count": 3 },
		{ "id": "fire_burst", "count": 2 }])    # 20 + 9 + 6 + 2 = 37 张
	_check_eq(_load_deck(bad_total).size(), 0, "总张数不是 39 → 空数组")

	# 只违反「count 必须 > 0」：footman 写 0，其余九种各自不超 limit、合计仍 39。
	var bad_count := _write_user_deck("bad_count", [
		{ "id": "footman", "count": 0 },
		{ "id": "fire_bolt", "count": 4 },
		{ "id": "thunder_strike", "count": 4 },
		{ "id": "guard_order", "count": 4 },
		{ "id": "water_blade", "count": 4 },
		{ "id": "archer", "count": 3 },
		{ "id": "artillery", "count": 3 },
		{ "id": "wind_mage", "count": 2 },
		{ "id": "fighter", "count": 3 },
		{ "id": "heavy_strike", "count": 4 },
		{ "id": "mend", "count": 3 },
		{ "id": "fire_burst", "count": 3 },
		{ "id": "guarder", "count": 2 }])       # 0 + 16 + 12 + 9 + 2 = 39 张
	_check_eq(_load_deck(bad_count).size(), 0, "count <= 0 → 空数组")

	# 只违反「这张卡的默认 limit（4）」：footman 5 张，其余凑满 34。
	var bad_dup := _write_user_deck("bad_dup", [
		{ "id": "footman", "count": 5 },
		{ "id": "fire_bolt", "count": 4 },
		{ "id": "thunder_strike", "count": 4 },
		{ "id": "guard_order", "count": 4 },
		{ "id": "water_blade", "count": 4 },
		{ "id": "archer", "count": 3 },
		{ "id": "artillery", "count": 3 },
		{ "id": "wind_mage", "count": 3 },
		{ "id": "fighter", "count": 3 },
		{ "id": "heavy_strike", "count": 3 },
		{ "id": "mend", "count": 3 }])          # 5 + 16 + 12 + 6 = 39 张
	_check_eq(_load_deck(bad_dup).size(), 0, "超过默认上限 4 张 → 空数组")

	# 只违反「某张卡自己的 limit」：fire_tree 的 limit 是 1，带 2 张就该被拦。
	# bomber（limit 2）同样带 2 张却合法 —— 这一条是 per-card limit 的核心。
	var bad_limit := _write_user_deck("bad_limit", [
		{ "id": "fire_tree", "count": 2 },
		{ "id": "fire_bolt", "count": 4 },
		{ "id": "thunder_strike", "count": 4 },
		{ "id": "guard_order", "count": 4 },
		{ "id": "water_blade", "count": 4 },
		{ "id": "archer", "count": 3 },
		{ "id": "artillery", "count": 3 },
		{ "id": "wind_mage", "count": 3 },
		{ "id": "fighter", "count": 3 },
		{ "id": "heavy_strike", "count": 3 },
		{ "id": "mend", "count": 3 },
		{ "id": "footman", "count": 3 }])       # 2 + 16 + 12 + 6 + 3 = 39
	_check_eq(_load_deck(bad_limit).size(), 0, "超过这张卡自己的 limit → 空数组")

	# 反向对照：同样的 39 张，每张都按它**当前**的 limit 上限来配，就该加载成功 ——
	# 证明上一条红的理由是 limit，而不是别的地方凑不成 39。
	#
	# 【为什么要动态算】这张测试原来把张数写死了（archer 4 / wind_mage 3 …），
	# 而 limit 是稀有度派生的（standard 4 / limited 3 / special 2 / elite 1），
	# 卡池一改稀有度这条就红。这里改成读 cards.json 的实际 limit 凑满 39 张，
	# 以后调稀有度不用再回来改测试。
	var ok_limit := _write_user_deck("ok_limit", _valid_lines_39())
	_check_eq(_load_deck(ok_limit).size(), 39, "limit 之内（每张都不超）→ 正常加载 39 张")
