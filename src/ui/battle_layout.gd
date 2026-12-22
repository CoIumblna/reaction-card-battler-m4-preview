extends RefCounted
## battle_layout.gd —— BattleScreen 的「静态界面搭建（_build / _tighten_button）」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 静态界面搭建：把顶栏、棋盘、指令展示窗、战报、国情盒、手牌、演出层、浮层一次性摆出来。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_layout = BattleLayout.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


# ================================================================ 静态界面

## 把主题里给 Button 的样式（纸纹 StyleBoxTexture / 纯色 StyleBoxFlat）复制一份、
## 收紧内边距再挂回去。
##
## 为什么需要：主题的按钮内边距是 10/10/6/6（横向各 10px 是给顶栏那些
## 「牌库 24」大按钮留的），一个 83x20 的小按钮横向光内边距就吃掉 20px，
## 文字根本没地方放。Godot 的 Button 没有 per-button 的 padding 属性，
## 只能逐状态覆盖 stylebox —— 而且必须**整套**覆盖，只改 normal 的话
## 鼠标移上去会换上没改过的 hover，按钮会突然变高、把整列顶歪。
func _tighten_button(btn: Button, margin_x: int, margin_y: int) -> void:
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		# 从**本界面**的 theme 取，而不是 btn.get_theme_stylebox()：
		# 调用点都在 _build 里，那时 btn 还没进树，Godot 会解析不到 self.theme
		# 而退回引擎默认主题（默认按钮内边距 4/4，看起来「好像也生效了」），
		# 之后一进树又会换成纸纹样式 —— 尺寸在这一进一出之间跳变。
		var src: StyleBox = screen.get_theme_stylebox(state, "Button")
		if src == null:
			continue
		var cp: StyleBox = src.duplicate()
		cp.content_margin_left = margin_x
		cp.content_margin_right = margin_x
		cp.content_margin_top = margin_y
		cp.content_margin_bottom = margin_y
		btn.add_theme_stylebox_override(state, cp)


func _build() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UiTheme.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(bg)

	# KARDS 风的桌面底纹（旧地图 + 等高线 + 暗角）。
	# 没有这张图也能跑（退回上面的纯色底），所以用 ResourceLoader.exists 探一下。
	var bg_path := "res://assets/ui/bg_battle.png"
	if ResourceLoader.exists(bg_path):
		var res := load(bg_path)
		if res is Texture2D:
			var tex_bg := TextureRect.new()
			tex_bg.texture = res
			tex_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
			tex_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex_bg.stretch_mode = TextureRect.STRETCH_SCALE
			tex_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			screen.add_child(tex_bg)

	# ---- 顶栏：KARDS 的顶栏是一条金属板
	screen._top = PanelContainer.new()
	screen._top.add_theme_stylebox_override("panel", UiTheme.metal_box())
	screen._top.position = Vector2(0, 0)
	screen._top.size = Vector2(1280, 54)
	screen.add_child(screen._top)

	var wrap := MarginContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_theme_constant_override("margin_left", 16)
	wrap.add_theme_constant_override("margin_right", 16)
	wrap.add_theme_constant_override("margin_top", 10)
	wrap.add_theme_constant_override("margin_bottom", 10)
	screen._top.add_child(wrap)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	wrap.add_child(row)

	screen._turn_label = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT)
	row.add_child(screen._turn_label)
	screen._energy_label = UiTheme.label("", UiTheme.FONT_LG, UiTheme.ACCENT)
	row.add_child(screen._energy_label)
	screen._hq_label = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT)
	row.add_child(screen._hq_label)
	# 【顶栏中央必须留空】KARDS 的敌方手牌是「一排从屏幕顶边探出的牌背」，
	# 位置在画面顶部中央。1280 宽的顶栏里，左簇（回合/能量/总部）到 x≈398 结束，
	# 右簇（牌库/弃牌/确认换牌/结束回合/返回）从 x≈790 起，
	# 中间 398..790 这段 392px 就是给敌方手牌用的（HudPanels.HAND_RECT）。
	# 所以「国情点数 / 流派 A/B / 知识池 / 反制」这几个**曾经挤在这里**的控件
	# 全部搬到右栏 _nation_box（见下方「战报」之后），否则手牌没地方放。
	# 用 spacer 把左右两簇挤到两端：左簇靠左、右簇靠右，中间自然空出来。
	# 注意 spacer 必须放在**左簇最后一个控件之后**（hq_label 后面），
	# 且右簇的控件顺序要跟原来一致（牌库→弃牌→…→返回）。
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	screen._deck_label = Button.new()
	screen._deck_label.flat = true
	screen._deck_label.add_theme_font_size_override("font_size", UiTheme.FONT_MD)
	screen._deck_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	screen._deck_label.pressed.connect(screen._on_deck_pressed)
	row.add_child(screen._deck_label)

	screen._akasha_label = Button.new()
	screen._akasha_label.flat = true
	screen._akasha_label.add_theme_font_size_override("font_size", UiTheme.FONT_MD)
	screen._akasha_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	screen._akasha_label.pressed.connect(screen._on_akasha_pressed)
	screen._akasha_label.visible = false
	row.add_child(screen._akasha_label)

	screen._discard_label = Button.new()
	screen._discard_label.flat = true
	screen._discard_label.add_theme_font_size_override("font_size", UiTheme.FONT_MD)
	screen._discard_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	screen._discard_label.pressed.connect(screen._on_discard_pressed)
	row.add_child(screen._discard_label)

	screen._mulligan_btn = Button.new()
	screen._mulligan_btn.text = screen.U("battle_mulligan_confirm")
	screen._mulligan_btn.pressed.connect(screen._on_mulligan)
	row.add_child(screen._mulligan_btn)

	screen._end_btn = Button.new()
	screen._end_btn.text = screen.U("battle_end_turn")
	screen._end_btn.pressed.connect(screen._on_end_turn)
	row.add_child(screen._end_btn)

	var back := Button.new()
	back.text = screen.U("battle_back")
	back.pressed.connect(func() -> void:
		GameState.story_chapter = ""
		screen.get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	row.add_child(back)

	# ---- 棋盘
	screen._board_view = load("res://src/ui/board_view.gd").new()
	screen._board_view.position = Vector2(screen.BOARD_X, screen.BOARD_Y)
	# 分层：board_view 不认识 Battle，把「实际攻击力查询」以 Callable 注入。
	screen._board_view.set("_atk_of", Callable(screen, "_stat_attack_of"))
	# 阵线底带向左出血到画面左沿（board_view 本身在 BOARD_X，局部 -BOARD_X 即屏幕 0）
	screen._board_view.set("_band_bleed", screen.BOARD_X)
	screen.add_child(screen._board_view)

	# ---- KARDS 式 HUD：敌方手牌牌背 + 双方指挥点方框。
	# 组件自包含（不认识 Battle），数据每帧由 _refresh 灌进去。
	screen._hud = load("res://src/ui/hud_panels.gd").new()
	screen.add_child(screen._hud)
	# ---- 场地牌展示区（左侧 2x2 正方形四槽，只贴成品卡面）
	screen._field_zone = load("res://src/ui/field_zone.gd").new()
	screen._hud.call("set_field_zone", screen._field_zone)
	screen._field_zone.connect("card_clicked", screen._on_field_card_clicked)
	screen._board_view.lane_clicked.connect(screen._on_lane_clicked)
	screen._board_view.unit_clicked.connect(screen._on_unit_clicked)
	screen._board_view.unit_right_clicked.connect(screen._on_unit_right_clicked)
	screen._board_view.unit_hovered.connect(screen._on_unit_hovered)
	screen._board_view.unit_unhovered.connect(screen._on_card_unhovered)
	screen._board_view.blank_clicked.connect(screen._on_blank_clicked)
	screen._board_view.drag_started.connect(screen._on_drag_started)
	screen._board_view.drag_moved.connect(screen._on_drag_moved)
	screen._board_view.drag_released.connect(screen._on_drag_released)

	# ---- 指令卡展示窗：画面左侧竖一张卡 + 效果文字（KARDS 打指令时的样子）
	screen._cast_panel = Control.new()
	screen._cast_panel.position = Vector2(screen.CAST_X, screen.CAST_Y)
	screen._cast_panel.size = Vector2(screen.CAST_W, screen.CAST_H)
	screen._cast_panel.custom_minimum_size = Vector2(screen.CAST_W, screen.CAST_H)
	screen._cast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen._cast_panel.visible = false
	screen.add_child(screen._cast_panel)

	# 背景单独一层：容器（PanelContainer）会强制子节点铺满，绝对定位会失效，
	# 所以用 Control 承载、Panel 只做底。
	var cast_bg := Panel.new()
	cast_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	cast_bg.add_theme_stylebox_override("panel", UiTheme.paper_box(Color(1, 1, 1, 1), 6))
	cast_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen._cast_panel.add_child(cast_bg)

	screen._cast_title = UiTheme.label("", UiTheme.FONT_MD, UiTheme.ACCENT)
	screen._cast_title.position = Vector2(0, 0)
	screen._cast_title.size = Vector2(screen.CAST_W, 20)
	screen._cast_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen._cast_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen._cast_panel.add_child(screen._cast_title)

	# 「我方打出 / 敌方打出」醒目条：KARDS 里双方指令都会在画面侧边竖起来，
	# 必须一眼看出是谁打的。放在标题下、卡面上方，底色区分敌我。
	screen._cast_side = UiTheme.label("", UiTheme.FONT_SM, Color.WHITE)
	# 【P2-1b】原来 position.y=20、高 18 → 底边 38；但 Label 的实际行高是 23，
	# 画出来的字底到 43，而卡面（scale 0.66）从 y=40 起画 —— 实测重叠 3px。
	# vision 复核原话：「卡片上的文字有一部分被前面的蓝色横幅挡住了视线」。
	# 现在敌我条 23..43，卡面下移到 48 起，两者之间留 5px 空隙。
	screen._cast_side.position = Vector2(0, 23)
	screen._cast_side.size = Vector2(screen.CAST_W, 20)
	screen._cast_side.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen._cast_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen._cast_panel.add_child(screen._cast_side)

	screen._cast_card = CardView.new()
	# y=48 起（敌我条底边 43 + 5px 空隙）。实际绘制高 = 300*0.66 = 198 → 底边 246。
	screen._cast_card.position = Vector2((screen.CAST_W - screen.CAST_CARD_W) * 0.5, 48)
	screen._cast_card.scale = Vector2.ONE * (screen.CAST_CARD_W / float(CardView.CARD_W))
	screen._cast_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen._cast_panel.add_child(screen._cast_card)

	screen._cast_text = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	# 说明文字紧贴卡面绘制下沿（246）之下 4px 起，到窗底 284 留 34 高。
	screen._cast_text.position = Vector2(8, 250.0)
	screen._cast_text.size = Vector2(screen.CAST_W - 16.0, screen.CAST_H - 250.0 - 4.0)
	screen._cast_text.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	screen._cast_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen._cast_panel.add_child(screen._cast_text)

	# ---- 战报
	screen._log_panel = PanelContainer.new()
	screen._log_panel.add_theme_stylebox_override("panel", UiTheme.paper_box(Color(1, 1, 1, 1), 6))
	screen._log_panel.position = Vector2(screen.LOG_X, 58.0)
	# 高度 268 → 196 → 150：右栏纵向重排，见 CAST_Y 的注释（P2-1）。
	screen._log_panel.size = Vector2(screen.LOG_W, 150)
	screen.add_child(screen._log_panel)

	var log_col := VBoxContainer.new()
	log_col.add_theme_constant_override("separation", 6)
	screen._log_panel.add_child(log_col)

	var log_title := UiTheme.label(screen.U("battle_log"), UiTheme.FONT_LG, UiTheme.ACCENT)
	log_col.add_child(log_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	log_col.add_child(scroll)

	screen._log_label = UiTheme.label("", UiTheme.FONT_SM, Color(0.86, 0.82, 0.74, 1.0))
	screen._log_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	screen._log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(screen._log_label)

	# ---- 提示行
	screen._hint = UiTheme.label("", UiTheme.FONT_MD, UiTheme.WARN)
	# 提示行贴在战报面板下面：棋盘到 438 就结束了，中间这行不再占手牌的位置，
# 手牌区因此能拿到 356px（CardView 实测最小高 352，少一点都不够）。
	# 【P2-1】原 y=340 落在指令展示窗（260..544）里，说明文字会压住它；移到展示窗上方。
	# 【P2-1b】236 起（反制标签底边 233 + 3px 空隙），底边 259，展示窗 260 起。
	screen._hint.position = Vector2(screen.LOG_X, 236.0)
	screen._hint.size = Vector2(screen.LOG_W, 22)
	# 【单行硬裁】提示行只有 252 宽、22 高（上下都被战报面板和展示窗夹着，
	# 既不能换行也不能变高）。而档位悬停要贴 payoff 的 desc —— 那是整句
	# 「对一个已立案的敌人造成…」，比这行长得多，不裁就会一直画到窗口右边界
	# 以外（实测截图里文字直接溢出屏幕）。所以这里改成超长即省略号截断：
	# 完整描述另有按钮 tooltip 兜底，提示行只负责「一眼看懂这一档干什么」。
	screen._hint.clip_text = true
	screen._hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	# ---- 场地栏：贴在棋盘左边缘，各自一条（敌上我下）----
	screen._field_enemy = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	# 敌方场地/装备：左栏在 y88..172 是敌方指挥点框，所以这行挪到框右侧的窄条。
	screen._field_enemy.position = Vector2(80.0, 88.0)
	screen._field_enemy.size = Vector2(196.0, 84.0)
	screen._field_enemy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.add_child(screen._field_enemy)
	screen._field_player = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	# 我方场地现在由「场地牌展示区」用卡面显示（见 _refresh_field_zone），
	# 这行只剩「制式装备」需要文字。
	# 【P2-1】原来绝对定位在 y526，正好插在指令展示窗（260..544）中间。
	# 现在挂进战报面板的 VBox 末尾 —— 它本质就是「我方常驻状态」的一行字，
	# 跟着战报走比占右栏一段固定高度更合理，也彻底消掉了这处重叠。
	screen._field_player.custom_minimum_size = Vector2(screen.LOG_W - 16.0, 17.0)
	screen._field_player.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_col.add_child(screen._field_player)
	screen.add_child(screen._hint)

	# ---- 国情/流派/知识池 小面板（KARDS 的「国家能力」）
	# 【为什么搬到左栏】顶栏中央必须整段空出来给敌方手牌（那排从屏幕顶边
	# 探出的牌背横跨 x400..788）。这几个控件原来挤在顶栏中间，是敌方手牌
	# 一直放不到「顶部中央」的直接原因。
	# 落点：左栏 x104..274 / y62..174 —— 正好是敌方指挥点框（8..100 x 64..174）
	# 右侧的空白，上不压顶栏、下不压场地展示区（y178 起）、右不压棋盘（x280 起）。
	#
	# 【2026-12-13 空间重排：国情值改成消耗式后必须塞进「可花档位」按钮】
	# 原来这盒子只有 112 高，装 label(34) + 两个流派键(28*2) + 间隔 3*2 就已经
	# 112 —— 一个像素都不剩，所以档位按钮当时无处可放。
	# 现在按「一行一条、靠左对齐」重算（所有高度都是实测值，不是估的）：
	#   label 23 + 流派行 22 + 两行档位 20+3+20 = 88，+ 三处间隔 2*3 = 94，
	#   须弥再加知识池那一行 18+2 = 114。盒子 116 高（62+116=178）刚好收得下。
	# 底边 178 = 场地展示区上沿（FIELD_ZONE_POS.y），所以**不能**再高；
	# 右边 274 = 棋盘左沿 280 留 6px，也**不能**再宽。
	screen._nation_box = VBoxContainer.new()
	screen._nation_box.position = Vector2(104.0, 62.0)
	screen._nation_box.size = Vector2(screen.NATION_BOX_W, screen.NATION_BOX_H)
	screen._nation_box.add_theme_constant_override("separation", 2)
	screen._nation_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(screen._nation_box)

	screen._nation_label = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	# 单行就够（「蒙德·自由 3/6」实测 98 宽 < 170）。原来开了 autowrap + 34 高，
	# 那是给「国情值条 + 说明」两行预留的，现在要让位给档位按钮。
	screen._nation_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	screen._nation_label.custom_minimum_size = Vector2(screen.NATION_BOX_W, 23)
	screen._nation_box.add_child(screen._nation_label)

	# 两个流派键并排：170 拆成 83 + 4 + 83。原来各占一整行（28 高），
	# 合并成一行后省下 30px —— 正好够放第一行档位按钮。
	screen._style_row = HBoxContainer.new()
	screen._style_row.add_theme_constant_override("separation", 4)
	screen._style_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen._nation_box.add_child(screen._style_row)

	screen._style_a_btn = Button.new()
	screen._style_a_btn.add_theme_font_size_override("font_size", UiTheme.FONT_SM)
	screen._style_a_btn.custom_minimum_size = Vector2(screen.NATION_BTN_W, 22)
	# 名字 + 费用最长的是「游击重整 2」(54px @11)，83 宽够；仍留 clip 兜底，
	# 将来数据里冒出超长技能名时宁可截断也不要撑破左栏去压棋盘。
	screen._style_a_btn.clip_text = true
	screen._tighten_button(screen._style_a_btn, 4, 2)
	screen._style_a_btn.pressed.connect(screen._on_style_a)
	screen._style_a_btn.mouse_entered.connect(screen._on_style_hover.bind(screen._style_a_btn))
	screen._style_row.add_child(screen._style_a_btn)

	screen._style_b_btn = Button.new()
	screen._style_b_btn.add_theme_font_size_override("font_size", UiTheme.FONT_SM)
	screen._style_b_btn.custom_minimum_size = Vector2(screen.NATION_BTN_W, 22)
	screen._style_b_btn.clip_text = true
	screen._tighten_button(screen._style_b_btn, 4, 2)
	screen._style_b_btn.pressed.connect(screen._on_style_b)
	screen._style_b_btn.mouse_entered.connect(screen._on_style_hover.bind(screen._style_b_btn))
	screen._style_row.add_child(screen._style_b_btn)

	# 可花档位按钮区（国情值 = 消耗式资源，这里是它唯一的出口）。
	# 2 列 × 83 宽：七国现在最多 3 档（枫丹），2 列刚好排成两行 43 高。
	# 按钮在 build 里一次性建好，_refresh_payoffs() 只改 text/disabled/visible ——
	# _refresh 每帧都跑，这里 new()/free() 会让刚按下去的鼠标事件丢掉。
	screen._payoff_grid = GridContainer.new()
	screen._payoff_grid.columns = 2
	screen._payoff_grid.add_theme_constant_override("h_separation", 4)
	screen._payoff_grid.add_theme_constant_override("v_separation", 3)
	screen._payoff_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen._nation_box.add_child(screen._payoff_grid)
	for _i in range(screen.PAYOFF_SLOTS):
		var pb := Button.new()
		pb.add_theme_font_size_override("font_size", screen.PAYOFF_FONT)
		pb.custom_minimum_size = Vector2(screen.NATION_BTN_W, screen.PAYOFF_BTN_H)
		pb.clip_text = true
		pb.visible = false
		screen._tighten_button(pb, 4, 2)
		pb.pressed.connect(screen._on_payoff_pressed.bind(pb))
		pb.mouse_entered.connect(screen._on_payoff_hover.bind(pb))
		screen._payoff_grid.add_child(pb)
		screen._payoff_btns.append(pb)

	screen._akasha_label = Button.new()
	screen._akasha_label.flat = true
	screen._akasha_label.add_theme_font_size_override("font_size", screen.PAYOFF_FONT)
	screen._akasha_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	# 须弥这一行是第 4 行，盒子只剩 116-94=22px 给它，所以同样收紧内边距 +
	# 写死 18 高。不收紧的话它按主题的 6/6 内边距要 31 高，整列会溢出到
	# y=178 以下的场地展示区（那里是禁区）。
	screen._akasha_label.custom_minimum_size = Vector2(screen.NATION_BOX_W, 18)
	screen._tighten_button(screen._akasha_label, 4, 1)
	screen._akasha_label.pressed.connect(screen._on_akasha_pressed)
	screen._akasha_label.visible = false
	screen._nation_box.add_child(screen._akasha_label)

	# 反制席信息单独一行，贴在战报面板正下方（y254 之下、提示行 y340 之上）。
	# 不塞进 _nation_box：那个盒子只有 112 高，再塞一行会把流派按钮挤出边界。
	screen._counter_label = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	# 【P2-1】258..278 与展示窗（260..544）重叠，上移到 210（战报 150 高 → 底边 208）。
	# 【P2-1b】再收到 210：Label 实际行高 23（不是 size 里写的 20），
	# 写 212 时底边是 235，与提示行 234 撞 1px —— probe 抓到的就是这个。
	screen._counter_label.position = Vector2(screen.LOG_X, 210.0)
	screen._counter_label.size = Vector2(screen.LOG_W, 20.0)
	screen.add_child(screen._counter_label)

	# ---- 手牌
	# ---- 拖拽箭头层（KARDS 的红色箭头）。
	# 【必须在手牌之前 add_child】Godot 同层按树序绘制：后加的盖在上面。
	# 箭头要在手牌卡**下面** —— 拖动时卡浮在最上，箭头从卡底伸向落点。
	# 之前它加在手牌之后，箭头整天压在卡面上，看着像卡被划了一刀。
	screen._drag_layer = load("res://src/ui/drag_layer.gd").new()
	screen.add_child(screen._drag_layer)
	screen._drag_layer.visible = false

	screen._hand_view = load("res://src/ui/hand_view.gd").new()
	screen._hand_view.position = Vector2(0, screen.HAND_Y)
	screen._hand_view.size = Vector2(1280, screen.HAND_H)
	screen.add_child(screen._hand_view)
	screen._hand_view.card_clicked.connect(screen._on_card_clicked)
	screen._hand_view.card_right_clicked.connect(screen._on_card_right_clicked)
	screen._hand_view.card_hovered.connect(screen._on_card_hovered)
	screen._hand_view.card_unhovered.connect(screen._on_card_unhovered)
	screen._hand_view.card_drag_started.connect(screen._on_card_drag_started)
	screen._hand_view.card_drag_moved.connect(screen._on_drag_moved)
	screen._hand_view.card_drag_released.connect(screen._on_card_drag_released)

	# ---- 演出层：盖在棋盘与手牌之上、浮层之下。整层 MOUSE_FILTER_IGNORE，不抢点击。
	screen._fx_layer = load("res://src/ui/fx_layer.gd").new()
	screen._fx_layer.call("set_enabled", bool(screen.fx.call("is_enabled")))
	screen.add_child(screen._fx_layer)
	screen._fx_layer.visible = true
	# 【提前预制资源】三张粒子图 + 径向渐变是整套演出里唯一会走 load() 的东西。
	# 不预热的话，全场第一次攻击要额外吃 31~35ms（开打瞬间卡一下），
	# 预热后那一下被摊到进场阶段，玩家感知不到。见 fx_layer.warm_up() 的说明。
	screen._fx_layer.call("warm_up")

	# ---- 牌堆查看器（点顶栏「牌库 N」/「弃牌 N」打开）
	screen._pile = load("res://src/ui/pile_view.gd").new()
	screen.add_child(screen._pile)
	screen._pile.visible = false
	screen._pile.card_picked.connect(screen._on_pile_card_picked)

	# ---- 悬停放大卡（鼠标停在哪张牌上就浮出来，不抢左键语义）
	screen._hover = load("res://src/ui/hover_card.gd").new()
	screen.add_child(screen._hover)
	screen._hover.visible = false

	# ---- 卡牌详情浮层（右键手牌 / 右键棋盘单位打开；最后加 = 盖在最上层）
	screen._detail = load("res://src/ui/card_detail.gd").new()
	screen.add_child(screen._detail)
	screen._detail.visible = false
