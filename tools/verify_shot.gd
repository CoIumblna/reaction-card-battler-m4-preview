extends SceneTree
## 卡面截图工具：把指定卡的卡面导出成 PNG，供 **vision 工具**判读
## 「卡面文字 vs cards.json 数据」是否一致。
##
## 为什么必须有这个工具：
##   本项目卡面是 tools/gen_card_art.py 把卡名/费用/攻防/规则文字**画进** KARDS
##   卡框后合成的 assets/cards_full/<id>.webp。也就是说玩家看到的文字是
##   **生成那一刻**从 cards.json 读的 —— 之后手工改了 cards.json 却没重跑生成器，
##   卡面图和真实数据就会不一致。这种不一致只有看图才能发现。
##
## 两种模式：
##   --mode raw   直接从 assets/cards_full/<id>.webp 读（默认）。
##                这就是玩家看到的那张图，像素精确、不依赖窗口大小。
##   --mode view  用 CardView 控件渲染（验证控件本身没画错）。
##
## 用法（**必须非 headless**，headless 渲染器不产像素）：
##   $g --path . --script res://tools/verify_shot.gd -- --ids g032,g033 --out logs/verify
##   $g --path . --script res://tools/verify_shot.gd -- --ids g032 --mode view
##
## 输出：<out>/<id>.png（每张）+ <out>/_contact.png（拼版）
##      控制台同时打印「数据摘要」，供与 vision 判读结果逐条对账。

const OUT_DEFAULT := "logs/verify"
const SCALE := 2.0            # 卡面原图 400x600 → 输出 800x1200（文字更清晰）
const PAD := 12

var _ids: Array = []
var _out := OUT_DEFAULT
var _mode := "raw"
var _frames := 0
var _done := false
var _built := false
var _views: Array = []
var _holder: Control


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--ids":
				i += 1
				if i < args.size():
					for s in args[i].split(",", false):
						_ids.append(s.strip_edges())
			"--id":
				i += 1
				if i < args.size():
					_ids.append(args[i].strip_edges())
			"--out":
				i += 1
				if i < args.size():
					_out = args[i]
			"--mode":
				i += 1
				if i < args.size():
					_mode = args[i]
		i += 1

	if _ids.is_empty():
		printerr("[SHOT] 需要 --ids <id,id,...>")
		quit(2)
		return

	DirAccess.make_dir_recursive_absolute(_out)
	print("[SHOT] 目标 %d 张 -> %s（mode=%s）" % [_ids.size(), _out, _mode])

	var catalog := _catalog()
	for cid in _ids:
		var c: Dictionary = catalog.get(str(cid), {})
		if c.is_empty():
			printerr("[SHOT] 卡不存在：%s" % cid)
			continue
		var art := CardView.full_path_of(c)
		print("[SHOT] %s 《%s》 type=%s cost=%s element=%s nation=%s power=%s attack=%s defense=%s" % [
			cid, str(c.get("name", "")), str(c.get("type", "")),
			str(c.get("cost", "")), str(c.get("element", "")),
			str(c.get("nation", "")), str(c.get("power", "")),
			str(c.get("attack", "")), str(c.get("defense", ""))])
		print("        卡面图：%s （存在=%s）" % [art, str(ResourceLoader.exists(art))])
		print("        desc=%s" % str(c.get("desc", "")))
		print("        abilities=%s effect=%s" % [
			str(c.get("abilities", [])), str(c.get("effect", ""))])


func _process(_d: float) -> bool:
	_frames += 1
	if _done:
		return true
	if _frames < 3:
		return false
	if _mode == "raw":
		_done = true
		_save_raw()
		return true
	# view 模式：先建 CardView，等图导入完成再抓
	if not _built:
		_build_views()
		_built = true
		return false
	if _frames < 90 and not _all_textures_ready():
		return false
	_done = true
	_save_views()
	return true


# ── raw：直接读成品卡面图 ──────────────────────────────
func _save_raw() -> void:
	var catalog := _catalog()
	var imgs: Array = []
	for cid in _ids:
		var c: Dictionary = catalog.get(str(cid), {})
		if c.is_empty():
			continue
		var art := CardView.full_path_of(c)
		if not ResourceLoader.exists(art):
			printerr("[SHOT] %s 没有卡面图，跳过（该卡属于 743 张里没有立绘的那批）" % cid)
			continue
		var img := Image.new()
		var err := img.load(art)
		if err != OK or img.is_empty():
			printerr("[SHOT] %s 读取失败 err=%d" % [cid, err])
			continue
		# 放大 2 倍（文字更清晰，vision 判读更准）
		img.resize(int(img.get_width() * SCALE), int(img.get_height() * SCALE),
			Image.INTERPOLATE_LANCZOS)
		img.convert(Image.FORMAT_RGBA8)
		var path := "%s/%s.png" % [_out, cid]
		img.save_png(path)
		print("[SHOT] -> %s (%dx%d)" % [path, img.get_width(), img.get_height()])
		imgs.append(img)
	if imgs.is_empty():
		return
	_contact_raw(imgs, catalog)


func _contact_raw(imgs: Array, catalog: Dictionary) -> void:
	var n: int = imgs.size()
	var cw: int = (imgs[0] as Image).get_width()
	var ch: int = (imgs[0] as Image).get_height()
	var cols: int = mini(3, n)
	var rows: int = int(ceil(float(n) / float(cols)))
	var out := Image.create(cols * (cw + PAD) + PAD, rows * (ch + PAD) + PAD,
		false, Image.FORMAT_RGBA8)
	out.fill(Color(0.08, 0.09, 0.11, 1.0))
	for i in range(n):
		var img: Image = imgs[i]
		var col := i % cols
		var row := i / cols
		out.blit_rect(img, Rect2i(0, 0, cw, ch),
			Vector2i(PAD + col * (cw + PAD), PAD + row * (ch + PAD)))
	var p := "%s/_contact.png" % _out
	out.save_png(p)
	print("[SHOT] -> %s (%dx%d)" % [p, out.get_width(), out.get_height()])


# ── view：CardView 渲染 ──────────────────────────────
func _build_views() -> void:
	_holder = Control.new()
	_holder.size = Vector2(2400, 2400)
	root.add_child(_holder)
	var catalog := _catalog()
	var idx := 0
	for cid in _ids:
		var c: Dictionary = catalog.get(str(cid), {})
		if c.is_empty():
			continue
		var v := CardView.new()
		v.set_card(c)
		var col := idx % 3
		var row := idx / 3
		v.position = Vector2(PAD + col * (CardView.CARD_W * SCALE + PAD),
			PAD + row * (CardView.CARD_H * SCALE + PAD))
		v.scale = Vector2(SCALE, SCALE)
		v.size = Vector2(CardView.CARD_W, CardView.CARD_H)
		_holder.add_child(v)
		_views.append({"id": str(cid), "view": v})
		idx += 1
	print("[SHOT] 已建 %d 个 CardView" % _views.size())


func _all_textures_ready() -> bool:
	for it in _views:
		var v: Control = it.view
		var tr := v.get("_art") as TextureRect
		if tr != null and tr.texture == null:
			return false
	return true


func _save_views() -> void:
	for it in _views:
		var v: Control = it.view
		var img := _grab_rect(Rect2i(
			Vector2i(int(v.position.x), int(v.position.y)),
			Vector2i(int(CardView.CARD_W * SCALE), int(CardView.CARD_H * SCALE))))
		if img == null or img.is_empty():
			printerr("[SHOT] %s 抓图失败（视口太小？降低 --resolution 或改 --mode raw）" % it.id)
			continue
		var path := "%s/%s.png" % [_out, it.id]
		img.save_png(path)
		print("[SHOT] -> %s (%dx%d)" % [path, img.get_width(), img.get_height()])


func _grab_rect(r: Rect2i) -> Image:
	var tex := root.get_texture()
	if tex == null:
		return null
	var img := tex.get_image()
	if img == null:
		return null
	var cr := r.intersection(Rect2i(Vector2i(0, 0), img.get_size()))
	if cr.size.x <= 0 or cr.size.y <= 0:
		return null
	return img.get_region(cr)


func _catalog() -> Dictionary:
	var out := {}
	var doc := DataLoader.load_json("res://data/tables/cards.json")
	for c in doc.get("cards", []):
		var cid := str(c.get("id", ""))
		out[cid] = {
			"id": cid, "name": str(c.get("name", "")),
			"type": str(c.get("type", "")), "cost": int(c.get("cost", 0)),
			"element": str(c.get("element", "")),
			"nation": str(c.get("nation", "")),
			"power": int(c.get("power", 0)),
			"desc": str(c.get("desc", "")),
			"attack": int(c.get("attack", 0)),
			"defense": int(c.get("defense", 0)),
			"abilities": c.get("abilities", []),
			"effect": str(c.get("effect", "")),
			"kind": str(c.get("kind", "")),
		}
	return out
