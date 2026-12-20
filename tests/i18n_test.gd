extends SceneTree
## M6.1 i18n（zh / en）验收测试。
## 运行：--headless --path . --script res://tests/i18n_test.gd
## 覆盖：ui_text 英译齐全 / 卡牌 name_en·desc_en·story_en 齐全 / 特效 desc_en 齐全 /
##       UiText 切语言 / Card.from_dict 与 CardInfo 英文化 / EffectEngine 英文化 / Settings 语言表。

var checks: int = 0
var failures: int = 0
const EXPECTED_CHECKS := 34


func _initialize() -> void:
	print("========== M6.1 i18n（zh / en）测试 ==========")
	DataLoader.language = "zh_CN"
	UiText.set_language("zh_CN")

	# [1] ui_text：texts_en 覆盖全部 key
	var ut: Dictionary = DataLoader.load_json("res://data/tables/ui_text.json")
	var zh: Dictionary = ut.get("texts", {})
	var en: Dictionary = ut.get("texts_en", {})
	var miss: Array = []
	for k in zh.keys():
		if not en.has(k) or str(en[k]).strip_edges() == "":
			miss.append(k)
	_check(miss.is_empty(), "[1] ui_text texts_en 覆盖全部 %d key（缺 %d：%s）" % [zh.size(), miss.size(), str(miss.slice(0, 5))])

	# [2] UiText 切语言
	_check_eq(UiText.t("menu_settings"), str(zh.get("menu_settings", "")), "[2] 默认 zh_CN 下 UiText.t 返回中文")
	UiText.set_language("en")
	_check(UiText.t("menu_settings") != str(zh.get("menu_settings", "")) and UiText.t("menu_settings") != "?",
		"[2] 切 en 后 UiText.t 返回英文（%s）" % UiText.t("menu_settings"))
	UiText.set_language("zh_CN")

	# [3] 卡牌字段齐全
	var cards_d: Dictionary = DataLoader.load_json("res://data/tables/cards.json")
	var cs: Array = cards_d.get("cards", [])
	var miss_c: Array = []
	for c in cs:
		if str(c.get("name_en", "")).strip_edges() == "":
			miss_c.append(str(c.get("id", "")) + ":name")
		if str(c.get("desc", "")).strip_edges() != "" and str(c.get("desc_en", "")).strip_edges() == "":
			miss_c.append(str(c.get("id", "")) + ":desc")
		if str(c.get("story", "")).strip_edges() != "" and str(c.get("story_en", "")).strip_edges() == "":
			miss_c.append(str(c.get("id", "")) + ":story")
	_check(miss_c.is_empty(), "[3] 全部 %d 张卡都有 name_en / desc_en / story_en（缺 %d：%s）" % [cs.size(), miss_c.size(), str(miss_c.slice(0, 5))])

	# [4] 特效 desc_en 齐全
	var ed: Dictionary = DataLoader.load_json("res://data/tables/effects.json")
	var es: Array = ed.get("effects", [])
	var miss_e: Array = []
	for e in es:
		if str(e.get("desc", "")).strip_edges() != "" and str(e.get("desc_en", "")).strip_edges() == "":
			miss_e.append(str(e.get("id", "")))
	_check(miss_e.is_empty(), "[4] 全部 %d 条特效都有 desc_en（缺 %d）" % [es.size(), miss_e.size()])

	# [5] Card.from_dict 按语言取字段
	var first: Dictionary = {}
	for c in cs:
		if str(c.get("type", "")) == "unit" and str(c.get("desc_en", "")).strip_edges() != "":
			first = c
			break
	DataLoader.language = "en"
	var c_en: Card = Card.from_dict(first)
	_check_eq(c_en.display_name, str(first.get("name_en", "")), "[5] en 下 Card.display_name 用 name_en")
	_check_eq(c_en.desc, str(first.get("desc_en", "")), "[5] en 下 Card.desc 用 desc_en")
	DataLoader.language = "zh_CN"
	var c_zh: Card = Card.from_dict(first)
	_check_eq(c_zh.display_name, str(first.get("name", "")), "[5] zh 下 Card.display_name 用中文 name")

	# [6] CardInfo 英文化
	DataLoader.language = "en"
	var ci = load("res://src/ui/card_info.gd").new()
	var info: Dictionary = ci.call("info_of", str(first.get("id", "")))
	_check_eq(str(info.get("name", "")), str(first.get("name_en", "")), "[6] en 下 CardInfo.info_of 返回英文卡名")
	DataLoader.language = "zh_CN"

	# [7] EffectEngine 英文化（en 用 desc_en / zh 用 desc）
	var eid := ""
	for e in es:
		if str(e.get("desc_en", "")).strip_edges() != "":
			eid = str(e.get("id", ""))
			break
	var eng_zh := EffectEngine.new()
	var okz: bool = eng_zh.load_from_file()
	_check(okz, "[7] EffectEngine.load_from_file() 成功")
	DataLoader.language = "en"
	var eng_en := EffectEngine.new()
	eng_en.load_from_file()
	_check_eq(str(eng_en.get_effect(eid).get("desc", "")), str(eng_zh.get_effect(eid).get("desc_en", "")), "[7] en 下 get_effect().desc 用 desc_en")
	DataLoader.language = "zh_CN"
	var eng_zh2 := EffectEngine.new()
	eng_zh2.load_from_file()
	_check_eq(str(eng_zh2.get_effect(eid).get("desc", "")), str(eng_zh.get_effect(eid).get("desc", "")), "[7] zh 下 get_effect().desc 用中文 desc")

	# [8] Settings 语言表 + 切换同步全局
	var sg = load("res://src/ui/settings.gd").new()
	sg.call("load")
	var langs: Array = sg.call("available_languages")
	_check(langs.has("zh_CN") and langs.has("en"), "[8] Settings 可选语言包含 zh_CN 与 en（%s）" % str(langs))
	sg.call("set_language", "en")
	_check_eq(str(sg.get("language")), "en", "[8] set_language(\"en\") 生效")
	_check_eq(DataLoader.language, "en", "[8] set_language 同步 DataLoader.language")
	_check_eq(UiText.language(), "en", "[8] set_language 同步 UiText.language()")
	sg.call("set_language", "zh_CN")
	_check_eq(DataLoader.language, "zh_CN", "[8] 切回 zh_CN 后 DataLoader.language 同步")

	# [9] 特效 name_en 齐全
	var miss_n: Array = []
	for e in es:
		if str(e.get("name", "")).strip_edges() != "" and str(e.get("name_en", "")).strip_edges() == "":
			miss_n.append(str(e.get("id", "")))
	_check(miss_n.is_empty(), "[9] 全部 %d 条特效都有 name_en（缺 %d）" % [es.size(), miss_n.size()])

	# [10] 国家名 / 国情名 / 主题 / payoff 英译
	var dt: Dictionary = DataLoader.load_json("res://data/tables/nations.json")
	var miss_na: Array = []
	for n in (dt.get("nations", []) as Array):
		if str(n.get("name_en", "")).strip_edges() == "" or str(n.get("charge_name_en", "")).strip_edges() == "" or str(n.get("theme_en", "")).strip_edges() == "":
			miss_na.append(str(n.get("id", "")))
		for q in (n.get("payoffs", []) as Array):
			if str(q.get("name_en", "")).strip_edges() == "" or str(q.get("desc_en", "")).strip_edges() == "":
				miss_na.append(str(n.get("id", "")) + ":" + str(q.get("threshold", "")))
	_check(miss_na.is_empty(), "[10] 七国 name_en / charge_name_en / theme_en / payoffs 英译齐全（缺 %d）" % miss_na.size())

	# [11] 总部 name_en / desc_en 齐全
	var ht: Dictionary = DataLoader.load_json("res://data/tables/hqs.json")
	var miss_h: Array = []
	for q in (ht.get("hqs", []) as Array):
		if str(q.get("name_en", "")).strip_edges() == "" or str(q.get("desc_en", "")).strip_edges() == "":
			miss_h.append(str(q.get("id", "")))
	_check(miss_h.is_empty(), "[11] 总部 name_en / desc_en 齐全（缺 %d）" % miss_h.size())

	# [12] 敌人 name_en / desc_en 齐全
	var et: Dictionary = DataLoader.load_json("res://data/tables/enemies.json")
	var miss_en: Array = []
	for q in (et.get("enemies", []) as Array):
		if str(q.get("name_en", "")).strip_edges() == "":
			miss_en.append(str(q.get("id", "")) + ":name")
		if str(q.get("desc", "")).strip_edges() != "" and str(q.get("desc_en", "")).strip_edges() == "":
			miss_en.append(str(q.get("id", "")) + ":desc")
	_check(miss_en.is_empty(), "[12] 敌人 name_en / desc_en 齐全（缺 %d）" % miss_en.size())

	# [13] 状态 name_en 齐全
	var stt: Dictionary = DataLoader.load_json("res://data/tables/statuses.json")
	var miss_st: Array = []
	for k in (stt.get("statuses", {}) as Dictionary).keys():
		if str((stt["statuses"] as Dictionary)[k].get("name_en", "")).strip_edges() == "":
			miss_st.append(str(k))
	_check(miss_st.is_empty(), "[13] 状态 name_en 齐全（缺 %d）" % miss_st.size())

	# [14] 牌组 name_en 齐全
	var miss_d: Array = []
	var dfs: PackedStringArray = DirAccess.get_files_at("res://data/decks")
	for fn in dfs:
		if not str(fn).ends_with(".json"):
			continue
		var dd: Dictionary = DataLoader.load_json("res://data/decks/" + str(fn))
		if str(dd.get("name_en", "")).strip_edges() == "":
			miss_d.append(str(fn))
	_check(miss_d.is_empty(), "[14] 全部牌组都有 name_en（缺 %d：%s）" % [miss_d.size(), str(miss_d.slice(0, 3))])

	# [15] 抉择选项 label_en / desc_en 齐全
	var miss_ch: Array = []
	for c in cs:
		if not (c.get("choice") is Array) or (c.get("choice", []) as Array).is_empty():
			continue
		for o in (c.get("choice", []) as Array):
			if str(o.get("label_en", "")).strip_edges() == "" or str(o.get("desc_en", "")).strip_edges() == "":
				miss_ch.append(str(c.get("id", "")))
	_check(miss_ch.is_empty(), "[15] 抉择选项 label_en / desc_en 齐全（缺 %d）" % miss_ch.size())

	# [16] EffectEngine en 下 name 用 name_en
	DataLoader.language = "en"
	var eng_en2 := EffectEngine.new()
	eng_en2.load_from_file()
	var nm_zh: String = str(eng_zh.get_effect(eid).get("name_en", ""))
	_check(nm_zh != "" and str(eng_en2.get_effect(eid).get("name", "")) == nm_zh,
		"[16] en 下 get_effect().name 用 name_en（%s）" % str(eng_en2.get_effect(eid).get("name", "")))

	# [17] DataLoader.load_hq en 下 name 用 name_en
	var hq_raw: Dictionary = (ht.get("hqs", []) as Array)[0]
	var hq_loc: Dictionary = DataLoader.load_hq(str(hq_raw.get("id", "")))
	_check_eq(str(hq_loc.get("name", "")), str(hq_raw.get("name_en", "")), "[17] en 下 DataLoader.load_hq 返回 name_en")

	# [18] DataLoader.load_enemies en 下 name 用 name_en
	var en_raw: Dictionary = (et.get("enemies", []) as Array)[0]
	var en_loc: Array = DataLoader.load_enemies()
	var en_ok := false
	for u in en_loc:
		if str(u.display_name) == str(en_raw.get("name_en", "")):
			en_ok = true
	_check(en_ok, "[18] en 下 DataLoader.load_enemies 返回 name_en（%s）" % str(en_raw.get("name_en", "")))

	# [19] battle.nation_state / payoff_options en 化
	var cards2: Array = DataLoader.load_cards()
	var deck2: Array = []
	for i in range(39):
		deck2.append(cards2[i % cards2.size()])
	var hqi: Dictionary = DataLoader.load_hq("hq_nat_mondstadt")
	var me: Unit = DataLoader.load_enemies()[0]
	me.owner = "player"
	me.max_hp = 60
	me.hp = 60
	var foe: Unit = DataLoader.load_enemies()[0]
	foe.owner = "enemy"
	foe.max_hp = 30
	foe.hp = 30
	var foes: Array[Unit] = [foe]
	var b = Battle.new()
	b.setup(me, foes, deck2, ReactionTable.new(), 11, hqi, hqi)
	b.set_nation("player", "mondstadt")
	b.set_nation("enemy", "mondstadt")
	var ns: Dictionary = b.nation_state("player")
	var nat_raw: Dictionary = {}
	for n in (dt.get("nations", []) as Array):
		if str(n.get("id", "")) == "mondstadt":
			nat_raw = n
	_check_eq(str(ns.get("name", "")), str(nat_raw.get("name_en", "")), "[19] en 下 nation_state().name 用 name_en")
	_check_eq(str(ns.get("charge_name", "")), str(nat_raw.get("charge_name_en", "")), "[19] en 下 nation_state().charge_name 用 charge_name_en")
	var po: Array = b.payoff_options("player")
	var p0: Dictionary = (nat_raw.get("payoffs", []) as Array)[0]
	_check(po.size() > 0 and str(po[0].get("name", "")) == str(p0.get("name_en", "")) and str(po[0].get("desc", "")) == str(p0.get("desc_en", "")),
		"[20] en 下 payoff_options 的 name/desc 用 *_en（%s）" % str(po[0].get("name", "")) if po.size() > 0 else "[20] payoff_options 为空")

	# [21] en 下 Card.from_dict 的 choice label 用 label_en
	var cc0: Dictionary = {}
	for c in cs:
		if c.get("choice") is Array and (c.get("choice", []) as Array).size() > 0:
			cc0 = c
			break
	var cc_en: Card = Card.from_dict(cc0)
	var ch_ok := true
	var cc_raw: Array = cc0.get("choice", [])
	for i in range(cc_raw.size()):
		if str(cc_en.choice[i].get("label", "")) != str((cc_raw[i] as Dictionary).get("label_en", "")):
			ch_ok = false
	_check(ch_ok, "[21] en 下 Card.from_dict 的 choice label 用 label_en")

	# [22] en 下卡面走 assets/cards_full_en/<id>.webp（中文卡面图里的字是烧死的）
	var cid0: String = str((cs[0] as Dictionary).get("id", ""))
	DataLoader.language = "en"
	var fp_en: String = CardView.full_path_of({"id": cid0})
	DataLoader.language = "zh_CN"
	var fp_zh: String = CardView.full_path_of({"id": cid0})
	_check(fp_en == "res://assets/cards_full_en/" + cid0 + ".webp" and ResourceLoader.exists(fp_en)
		and fp_zh == "res://assets/cards_full/" + cid0 + ".webp",
		"[22] en 下 full_path_of 走 cards_full_en（en=%s / zh=%s）" % [fp_en, fp_zh])

	# [23] 英文卡面覆盖：cards_full_en 的 .webp 数 >= cards.json 张数
	var en_cnt := 0
	for fn in DirAccess.get_files_at("res://assets/cards_full_en"):
		if str(fn).ends_with(".webp"):
			en_cnt += 1
	_check(en_cnt >= cs.size(), "[23] cards_full_en 覆盖全部卡（%d >= %d）" % [en_cnt, cs.size()])

	# [24] 英文词条名
	DataLoader.language = "en"
	var kw_en: String = CardLib.keyword_name("blitz")
	var kw_zh: String = "zzz"
	DataLoader.language = "zh_CN"
	kw_zh = CardLib.keyword_name("blitz")
	_check(kw_en != kw_zh and kw_en != "blitz" and kw_en != "", "[24] en 下 CardLib.keyword_name 用 name_en（en=%s / zh=%s）" % [kw_en, kw_zh])

	DataLoader.language = "zh_CN"

	_finish()


func _finish() -> void:
	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] [COVERAGE] 覆盖不完整：应执行 %d 项，实际 %d 项" % [EXPECTED_CHECKS, checks])
		failures += 1
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, failures, EXPECTED_CHECKS])
	if failures == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		failures += 1
		printerr("  [FAIL] %s" % msg)


func _check_eq(actual, expected, msg: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [msg, str(expected), str(actual)])
