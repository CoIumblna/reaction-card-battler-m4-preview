extends SceneTree
## 机制测试关卡的**可视化版**：起一个真实 battle 场景，把某个机制实际播一遍，截图。
##
## 与 headless 版（tools/mechanic_levels.gd）的分工：
##   · mechanic_levels.gd 管「这条特效有没有生效」—— 纯逻辑断言，CI 里跑；
##   · 本脚本管「玩家能不能看出来它生效了」—— 战报文字 + 牌面变化进截图。
## 两者缺一不可：断言过但屏幕上没反馈，玩家照样以为卡坏了。
##
## 用法（**必须非 headless**，headless 不产像素）：
##   $g --path . --script res://tools/mechanic_levels_shot.gd -- --level damage --out logs/level_damage.png
##   $g --path . --script res://tools/mechanic_levels_shot.gd -- --level all
##
## 输出：logs/level_<kind>.png

const EXPECTED_LEVELS := 47

## 截图用的代表 kind（每种都给一个能「看见」的配置）。--level all 时全跑。
const SHOT_KINDS := [
	"damage", "heal", "shield", "stat_mod", "summon", "taunt",
	"bounce", "push_back", "execute", "chain", "drain", "purge",
	"seal", "suppress", "mark", "verdict", "aura_drain", "element_shift",
]

var _level := ""
var _out := ""
var _scene: Node = null
var _battle: Battle = null
var _frames := 0
var _stage := 0
var _beat := 0
var _queue: Array = []
var _saved: Array = []
## 自己造的靶子引用。不能用 b.enemies[0] —— 默认开局已经有一个敌人，
## 那样打的是「史莱姆」，屏幕上我方新放的靶子血量纹丝不动，截图自证不了任何东西。
var _foe: Unit = null


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--level":
				i += 1
				if i < args.size():
					_level = args[i]
			"--out":
				i += 1
				if i < args.size():
					_out = args[i]
		i += 1

	if _level == "":
		_level = "all"
	if _level == "all":
		_queue = SHOT_KINDS.duplicate()
	else:
		_queue = [_level]

	DirAccess.make_dir_recursive_absolute("logs")
	print("[LEVELSHOT] 计划 %d 个机制：%s" % [_queue.size(), ", ".join(_queue)])

	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _process(_d: float) -> bool:
	_frames += 1
	# 场景要跑几帧才把 battle / 手牌 / 牌桌都建好
	if _frames < 6:
		return false
	if _battle == null:
		_battle = _scene.get("battle")
		if _battle == null:
			printerr("[LEVELSHOT] 场景里没有 battle 字段")
			return true
		_prepare(_battle)
		return false

	# 每个 level 四拍：打特效 → 等一帧让刷新落地 → 截图 → 换下一个
	if _stage >= _queue.size():
		_finish()
		return true

	var kind := str(_queue[_stage])
	var beat := _beat % 4
	if beat == 0:
		_fire(kind)
	elif beat == 2:
		_grab(kind)
		_stage += 1
	_beat += 1
	return false


func _prepare(b: Battle) -> void:
	b.ai_sides = {"player": false, "enemy": false}
	if b.is_opening():
		b.begin_first_turn()
	b.energy = 10
	b.enemy_energy = 10
	# 造一个敌方单位在阵线上，让目标类特效有靶子。
	# 必须自己 place 到一个空位：默认开局已经有一个敌人在 front，挤同一个格子会被忽略，
	# 然后 _fire 又拿 enemies[0]（默认那个）当靶子 —— 截图里就会出现「战报说打了 3 点、
	# 卡面数字没动」的假象，正好把可视化版的意义抵消掉。
	var foe := Unit.from_dict({"id": "shot_foe", "name": "测试靶子", "hp": 12,
		"attack": 3, "owner": "enemy", "unit_class": "infantry", "element": "fire"})
	b.enemies.append(foe)
	_foe = foe
	var slot := b.board.first_empty_unit_slot("front")
	if slot >= 0:
		b.board.place(foe, "front", slot)
	_scene.call("_refresh")
	print("[LEVELSHOT] battle 就绪：player=%s enemies=%d 靶子位置=%s" % [
		b.player.display_name, b.enemies.size(), str(b.board.position_of(foe))])


func _fire(kind: String) -> void:
	var b := _battle
	var src: Unit = b.player
	var foe: Unit = _foe
	var e := {"kind": kind, "name": "测试·%s" % kind, "value": 2,
		"scope": "self", "element": "fire"}
	var extra := {}

	# 目标类 scope 必须带 target，否则 _effect_targets 返回空、什么都不会发生
	match kind:
		"damage", "bounce", "push_back", "execute", "chain", "drain", "purge", "seal", "suppress", "mark", "verdict", "aura_drain", "steal_buff", "siphon", "taunt":
			e["scope"] = "enemy_unit"
			e["value"] = 3
			extra = {"target": foe}
		"heal":
			b.player.hp = maxi(1, b.player.hp - 5)   # 先掉血，治疗才看得见
			e["scope"] = "self"
			e["value"] = 4
		"shield":
			e["scope"] = "self"
			e["value"] = 4
		"stat_mod":
			e["scope"] = "self"
			e["value"] = 3
			e["stat"] = "attack"
		"summon":
			e["unit"] = {"id": "shot_tok", "name": "测试召唤物", "hp": 2, "attack": 2}
		"element_shift":
			e["scope"] = "self"
			e["element"] = "ice"
		"verdict":
			# 定罪要先立案，否则会 continue
			if foe != null:
				foe.marked = 2
		"aura_drain":
			if foe != null:
				foe.auras.append({"element": "water", "amount": 1.0, "duration": 2})
		"chain":
			if foe != null:
				foe.auras.append({"element": "fire", "amount": 1.0, "duration": 2})
				var sib := Unit.from_dict({"id": "shot_sib", "name": "同火哨兵",
					"hp": 8, "attack": 2, "owner": "enemy",
					"unit_class": "infantry", "element": "fire"})
				sib.auras.append({"element": "fire", "amount": 1.0, "duration": 2})
				b.enemies.append(sib)
				b.board.place(sib, "front", 3)

	var ok := bool(b.call("_apply_one_effect", src, e, extra, "关卡演示"))
	print("[LEVELSHOT] %-14s applied=%s" % [kind, str(ok)])
	_scene.call("_refresh")


func _grab(kind: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		printerr("[LEVELSHOT] %s 抓图失败" % kind)
		return
	var path := _out if (_out != "" and _queue.size() == 1) else "logs/level_%s.png" % kind
	img.save_png(path)
	_saved.append(path)
	print("[LEVELSHOT] -> %s" % path)


func _finish() -> void:
	print("[LEVELSHOT] 完成，共 %d 张：%s" % [_saved.size(), ", ".join(_saved)])
	print("LEVELSHOT=SAVED:%d" % _saved.size())
