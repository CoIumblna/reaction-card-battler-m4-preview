class_name IconLib
extends RefCounted
## 词条 / 状态小图标的取图助手。
##
## KARDS 的做法：单位的「奋战」是侧面一个小闪电，激活时亮、未激活时暗。
## 本作用同一套：assets/ui/kw/<词条id>.png 与 assets/ui/st/<状态id>.png 都是
## 白色线稿，运行时用 modulate 调亮暗，所以「亮 / 暗」只存一份素材。
##
## 图标由 tools/gen_kw_icons.py 生成（全部几何图形拼的，不依赖外部素材）。
## 这里只做 id → 路径 的映射，不读数据表：词条 id 是有限集合，
## 而 card_lib.gd 里的 KEYWORD_* 是给制作器用的中文名，界面不需要。

const KW_DIR := "res://assets/ui/kw/"
const ST_DIR := "res://assets/ui/st/"
const ELEM_DIR := "res://assets/ui/elem/"

## 词条 id → 图标文件名。重甲带档位（heavy_armor:2）要剥掉后缀再查。
const KW_ICON := {
	"blitz": "blitz",
	"guard": "guard",
	"smokescreen": "smokescreen",
	"fury": "fury",
	"ambush": "ambush",
	"heavy_armor": "heavy_armor",
	"shock": "shock",
	"bond": "bond",
	"alpine": "alpine",
	"pincer": "pincer",
	"intel": "intel",
	"covert": "covert",
	"salvage": "salvage",
	"mobilize": "mobilize",
	"veteran": "veteran",
	"overwatch": "overwatch",
	"entrench_kw": "entrench_kw",
	"pierce_smoke": "pierce_smoke",
	# 【第三十九轮】12 条新词条（5 通用 + 7 国专属）
	"trample": "trample",
	"undying": "undying",
	"zeal": "zeal",
	"regen": "regen",
	"sunder": "sunder",
	"ballad": "ballad",
	"contract": "contract",
	"static": "static",
	"erudition": "erudition",
	"condemn": "condemn",
	"bloodlust": "bloodlust",
	"frostbite": "frostbite",
# 【第四十一轮】12 条新词条（5 通用 + 7 国专属）
"thorns": "thorns",
"lifesteal": "lifesteal",
"last_word": "last_word",
"sniper": "sniper",
"berserk": "berserk",
"tailwind": "tailwind",
"bounty": "bounty",
"iai": "iai",
"growth": "growth",
"detain": "detain",
"relentless": "relentless",
"winter_veil": "winter_veil",
}

## buff / 状态 id → 图标。卡片上的附着用 "attach"，护盾用 "shield"。
const ST_ICON := {
	"burn": "burn",
	"shock": "shock",
	"immobilized": "immobilized",
	"defense_down": "defense_down",
	"suppressed": "suppressed",
	# 封印此前没登记：unit_tile 的 buff 图标循环拿到 null 就 continue，
	# 于是「眼狩令/封印」在卡面上完全看不见（core 里明明是生效的）。
	"sealed": "sealed",
	# 鼓舞（临时攻击力）：七国 T3/T6 的 +攻 payoff 改走它，需要图标。
	"rally": "rally",
	"shield": "shield",
	"attach": "attach",
	"heal": "heal",
	"death": "death",
	"skill": "skill",
}

## 元素 id → 图标文件名（原神风格图标，见 tools/gen_element_icons.py）。
const ELEM_ICON := {
	"fire": "fire",
	"water": "water",
	"lightning": "lightning",
	"ice": "ice",
	"wind": "wind",
	"geo": "geo",
	"dendro": "dendro",
}

static var _cache: Dictionary = {}


static func _tex(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			t = res
	_cache[path] = t
	return t


## 词条图标（heavy_armor:2 → heavy_armor）。没登记的返回 null。
static func keyword_icon(kw_id: String) -> Texture2D:
	var base := str(kw_id).split(":")[0]
	if not KW_ICON.has(base):
		return null
	return _tex(KW_DIR + str(KW_ICON[base]) + ".png")


## 状态 / buff 图标。
static func status_icon(st_id: String) -> Texture2D:
	if not ST_ICON.has(st_id):
		return null
	return _tex(ST_DIR + str(ST_ICON[st_id]) + ".png")


## 元素图标（原神风格）。unknown / none 返回 null。
static func element_icon(element: String) -> Texture2D:
	if not ELEM_ICON.has(element):
		return null
	return _tex(ELEM_DIR + str(ELEM_ICON[element]) + ".png")


## 这个词条此刻是否「亮着」。
## KARDS 里亮 = 现在正生效。这里按最直白的语义判：
##   blitz      → 部署当回合可动（还没动过）
##   fury       → 还能再打一次
##   guard      → 常驻，恒亮
##   veteran    → 还没变身时亮（还能变）
##   其它       → 常驻，恒亮
static func is_active(u, kw_id: String) -> bool:
	if u == null:
		return false
	var base := str(kw_id).split(":")[0]
	match base:
		"blitz":
			return not bool(u.has_moved) and int(u.has_attacked) == 0
		"fury":
			return int(u.attack_count) < 2
		"veteran":
			return not bool(u.has_fired("kw_veteran"))
		"overwatch":
			return bool(u.can_attack())
		_:
			return true
