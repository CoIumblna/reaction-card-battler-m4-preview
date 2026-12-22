#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""数据字段审计：data/tables/*.json + data/decks/*.json 每个字段的「谁在读」实证盘点。

用法（仓库根目录下）：
    python tools/data_fields_audit.py            # 打印全量审计表（Markdown）
    python tools/data_fields_audit.py --json     # 机读 JSON（字段/出现次数/结论/读点）
    python tools/data_fields_audit.py --check    # 只检查已删字段是否回潮（0=干净，1=有回潮）

口径：
  * 数据：data/tables 下除 ui_text / ai_weights / reactions 以外的记录表逐条递归收集字段，
    reactions 按 reactions / blessings / tiered 三段收集；decks 收集顶层字段与 cards[] 字段。
    ui_text / ai_weights 是动态键整表（不是记录字段），只做摘要检查（见 --json 的 bundles）。
  * 读点：扫 src/ tools/ tests/ 的 *.gd *.py *.ps1 *.sh（排除 tools 下 vendored 目录与本脚本），
    统计以字符串键访问字段的代码行：.get("x" / .get('x' / ["x"] / ['x'] / .has("x" / .has('x'。
    GDScript 的 dict 只能这样按名取字段；对象属性形式（如 card.limit）的源头在 from_dict 的
    字符串键读取里，已经计入。纯注释行、纯写入（dict["x"] = ...）与 DataLoader._localized()
    的 name/desc 中转写入不算读点；经 CardLib / DataLoader 间接读取的字段在 OVERRIDES 里人工补读点。
  * 结论：
      活       —— src/ 运行期读，或经 CardLib 给 UI 用；
      只给工具 —— 只有 tools/ tests/ 的校验器、制作器、索引生成器或单测读；
      只给文档 —— 无代码读点，只作来源/主题/作者元数据（保留，见报告「待确认」）；
      已删     —— 本轮确认零读点并删除（防回潮由 --check 与 validate_data.gd 一起守）。
  * 自动结果 + OVERRIDES 人工复核。--json 里列出每字段的全部强读点与结论依据。
"""

import argparse
import collections
import io
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TABLES_DIR = os.path.join(ROOT, "data", "tables")
DECKS_DIR = os.path.join(ROOT, "data", "decks")
CODE_DIRS = ("src", "tools", "tests")
SKIP_DIRS = {"_kards", "_gcg", "elem_src", "_m4", "__pycache__"}
SKIP_FILES = {"tools/data_fields_audit.py"}
CODE_EXT = (".gd", ".py", ".ps1", ".sh")

# 已删 / 禁止回潮字段：(表, 字段) -> (原因, 期望的出现次数=0)
REMOVED_FIELDS = collections.OrderedDict([
    (("cards", "derived"), "旧研发链标记，全仓库 0 读点（本轮删除 49 个）"),
    (("cards", "ability"), "旧单数字段，已被 abilities 取代；card 表本来就 0 条，列入禁回潮"),
    (("cards", "defer_deploy_for"), "Battle 运行期开关，不属于卡表；卡表本来就 0 条，列入禁回潮"),
    (("akasha_pool", "name"), "cards.json 的冗余副本（_note 约定条目只有 {id, rare}）；显示按 id 查卡表（本轮删除 32 个）"),
])

# 表 -> 主要读者文件（按可信优先级）。用于从大量同名字段命中里挑出属于该表的读点。
TABLE_READERS = {
    "cards": [
        "src/core/card.gd", "src/core/data_loader.gd", "src/ui/card_info.gd",
        "src/ui/card_detail.gd", "src/core/pincer_rules.gd", "src/core/battle.gd",
        "tools/card_lib.gd", "tools/unit_maker.gd", "tools/gen_card_index.py",
        "tools/fetch_missing_art.py", "tools/gen_auto.py", "tools/validate_data.gd",
        "tests/data_test.gd", "tests/i18n_test.gd",
    ],
    "effects": [
        "src/core/effect_engine.gd", "src/core/effect_rules.gd", "src/core/battle.gd",
        "src/core/field_rules.gd", "src/core/nation_rules.gd", "src/core/ai_brain.gd",
        "src/core/ai_rules.gd", "src/core/stat_rules.gd", "src/core/player_agent.gd",
        "src/ui/mechanic_lab.gd", "src/ui/battle_skills.gd",
        "tools/card_lib.gd", "tools/validate_data.gd", "tools/unit_maker.gd",
        "tools/gen_card_index.py", "tests/effect_test.gd",
    ],
    "hqs": [
        "src/core/data_loader.gd", "src/core/board.gd", "src/ui/battle_screen.gd",
        "src/ui/main_menu.gd", "tools/validate_data.gd", "tests/i18n_test.gd",
    ],
    "enemies": [
        "src/core/unit.gd", "src/core/data_loader.gd", "src/core/ai_brain.gd",
        "src/ui/main_menu.gd", "src/ui/battle_screen.gd", "tools/validate_data.gd",
        "tests/data_test.gd", "tests/i18n_test.gd", "tests/elemental_shield_test.gd",
    ],
    "nations": [
        "src/core/nation_rules.gd", "src/core/nation_table.gd", "src/core/ai_brain.gd",
        "src/ui/battle_nation.gd", "tools/validate_data.gd", "tools/gen_card_index.py",
        "tests/i18n_test.gd", "tests/nation_payoff_test.gd",
    ],
    "statuses": [
        "src/core/status_table.gd", "src/core/battle.gd", "src/core/stat_rules.gd",
        "src/ui/hover_card.gd", "tools/validate_data.gd", "tests/i18n_test.gd",
    ],
    "keywords": [
        "tools/card_lib.gd", "src/ui/card_view.gd", "src/ui/card_detail.gd",
        "src/ui/hover_card.gd", "src/ui/unit_tile.gd", "tools/validate_data.gd",
        "tests/i18n_test.gd",
    ],
    "elements": [
        "tools/card_lib.gd", "tools/validate_data.gd", "tools/unit_maker.gd",
        "tools/gen_card_index.py", "tests/run_battle.gd",
    ],
    "akasha_pool": [
        "src/core/effect_rules.gd", "src/core/battle.gd", "src/ui/battle_inspect.gd",
        "tools/nation_check.gd",
    ],
    "reactions": [
        "src/core/damage.gd", "src/core/reaction_table.gd", "src/core/effect_engine.gd",
        "src/core/effect_rules.gd", "src/core/battle.gd", "tools/reaction_tier_check.gd",
        "tools/gen_card_index.py", "tests/data_test.gd",
    ],
    "decks": [
        "src/core/data_loader.gd", "src/ui/main_menu.gd", "tools/deck_builder.gd",
        "tools/validate_data.gd", "tests/deck_test.gd", "tests/deck_build_test.gd",
    ],
}

# 人工复核的结论覆盖（key 为归一化路径，去掉 []）。reads 给定时覆盖自动挑选的读点。
OVERRIDES = {
    # ---- 已删（死字段） ----
    "cards.derived": {"verdict": "已删（死字段）", "reads": [],
                      "note": "全仓库 0 引用（src/tools/tests/docs 均无）；本轮删除 49 个；gen_cards.py 本来就不写它"},
    "akasha_pool.name": {"verdict": "已删（冗余副本）", "reads": [],
                         "note": "akasha_pool.json 的 _note 明写条目只有 {id, rare}；调取与展示都只用 id 查 cards.json；本轮删除 32 个"},
    # ---- 只给文档 / 作者元数据（保留，不删） ----
    "effects.unique": {"verdict": "只给文档/待确认（作者元数据）",
                       "reads": ["tools/gen_cards.py:391（写 unique=true）", "tools/gen_cards.py:1033（仅统计条数）"],
                       "note": "运行时/校验/测试 0 读点；effects.json _note 写明 unique=true 是单位专属技能，328 条与 owner 一一对应；删它须同步改生成器（不在本轮可写范围），保留待确认"},
    "effects.owner": {"verdict": "只给文档/待确认（作者元数据）",
                      "reads": ["tools/gen_cards.py:392（写 owner=card_id）"],
                      "note": "运行时/校验/测试 0 读点（代码里的 .owner 都是 Unit/Battle 运行期对象，不是特效字段）；与 unique 同为 328 条，保留待确认"},
    "effects.src": {"verdict": "只给文档（来源备注）", "reads": [],
                    "note": "无代码读点；仅 CardLib.EFFECT_KEY_ORDER 留着键位。effect_rules.gd 的 ctx[\"src\"] 是 Unit 上下文变量，不是本字段"},
    "keywords.src": {"verdict": "只给文档（出处）", "reads": [],
                     "note": "仅 18 条词条记录出处（KARDS 原名等），无代码读点"},
    "decks._note": {"verdict": "只给文档", "reads": [],
                    "note": "牌组主题说明，无代码读点"},
    "decks.win_condition": {"verdict": "只给文档（牌组主题）", "reads": [],
                            "note": "src/tools/tests 0 读点；docs/卡组命名规范.md 等多处引用该主题文案，不删"},
    "reactions.blessings.name": {"verdict": "只给文档", "reads": [],
                                 "note": "祝福显示名，reaction_table 只读 keywords/abilities"},
    "reactions.blessings.note": {"verdict": "只给文档", "reads": [],
                                 "note": "机制说明，无代码读点"},
    "reactions.tiered.base_name": {"verdict": "只给文档", "reads": [],
                                   "note": "基础反应中文名，无代码读点（base_key 有 reaction_tier_check 读）"},
    "reactions.tiered._why": {"verdict": "只给文档", "reads": [],
                              "note": "设计理由备注，无代码读点"},
    "reactions.tiered.base_key": {"verdict": "只给工具（校验）", "reads": ["tools/reaction_tier_check.gd（查询 base_key）"],
                                  "note": "只有反应分档校验工具读；运行时不读"},
    # ---- 只给工具 / 只给测试 ----
    "effects.implemented": {"verdict": "只给工具（校验/制作器/索引）",
                            "reads": ["tools/card_lib.gd:837（类型校验）", "tools/validate_data.gd:400/409（类型校验 + 统计）",
                                      "tools/unit_maker.gd:1024/1072（预览只列已实装）", "tools/gen_card_index.py:433（索引统计）"],
                            "note": "运行时不读该标志（effect_engine 不按它过滤）"},
    "effects.once_per_turn": {"verdict": "只给工具（校验/制作器）",
                              "reads": ["tools/card_lib.gd:834（active 技能必须 true）", "tools/validate_data.gd:398（active 技能必须 true）"],
                              "note": "运行时每回合一次由 Battle.active_used 控制，不读该字段；但字段是校验契约，不能删"},
    "nations.theme": {"verdict": "只给工具（卡牌索引生成）", "reads": ["tools/gen_card_index.py:506"], "note": "游戏界面不展示主题文本"},
    "nations.theme_en": {"verdict": "只给测试（i18n 完整性）", "reads": ["tests/i18n_test.gd:116（非空校验）"],
                         "note": "运行时不展示 theme/theme_en；删了 i18n_test [10] 会红，保留"},
    "elements.id": {"verdict": "只给工具（校验/制作器/索引）", "reads": ["tools/card_lib.gd:669（validate_element）", "tools/validate_data.gd:51"],
                    "note": "元素运行时名字/时长硬编码在 src/core/element.gd；elements.json 只服务制作器/校验器/索引（Element.all 交叉校验）"},
    "elements.name": {"verdict": "只给工具（校验/制作器）", "reads": ["tools/card_lib.gd:679（validate_element）"],
                      "note": "运行时显示名硬编码在 Element.ELEMENT_NAMES"},
    "elements.kind": {"verdict": "只给工具（校验/制作器）", "reads": ["tools/card_lib.gd:682（ELEMENT_KINDS）", "tools/unit_maker.gd:770"],
                      "note": "运行时 Element 没有 kind 概念"},
    "elements.duration": {"verdict": "只给工具（校验/交叉校验）", "reads": ["tools/validate_data.gd:56", "tools/card_lib.gd:686"],
                          "note": "运行时附着时长硬编码在 Element.BASE_DURATION；elements.json 的 duration 由校验器与 element.gd 交叉校验"},
    # ---- 总部表：type 只给校验；desc 只进卡面生成 / i18n 检查，运行期界面不展示 ----
    "hqs.type": {"verdict": "只给工具（校验）", "reads": ["tools/validate_data.gd:467（type 必须是 hq）"],
                 "note": "运行时 _make_hq 不读 type；gen_card_art.py:579 只是给卡面生成副本补 type=hq"},
    "hqs.desc": {"verdict": "只给工具（卡面生成）", "reads": ["tools/gen_card_art.py:334/372/374（卡面文字）"],
                 "note": "DataLoader._localized 会写回副本但运行期界面不展示总部 desc；总部卡面由 gen_card_art 生成"},
    "hqs.desc_en": {"verdict": "只给工具/测试（运行时不展示）",
                    "reads": ["tools/gen_card_art.py:372（英文卡面文字）", "tests/i18n_test.gd:127（[11] 非空校验）",
                              "src/core/data_loader.gd:108（_localized 写回副本 desc，无界面消费）"],
                    "note": "load_hq 会经 _localized 读 desc_en，但返回的 desc 在运行期没有消费者；删了 i18n_test [11] 会红，保留"},
    "hqs.name_en": {"verdict": "活（经 DataLoader._localized 动态生效）",
                    "reads": ["src/core/data_loader.gd:43-51（load_hq 返回 _localized 副本）",
                              "src/core/data_loader.gd:106（name_en -> name）", "tests/i18n_test.gd:178-181（[17]）"],
                    "note": "英文模式下 DataLoader.load_hq 用 name_en 覆盖 name；main_menu/battle_screen 展示该 name"},
    # ---- 敌人表：enemies.auras 在当前对战路径上没有接线（保留，待 core 确认） ----
    "enemies.auras": {"verdict": "待确认（仅测试加载路径读；对战未接线）",
                      "reads": ["src/core/data_loader.gd:97 -> src/core/unit.gd:111-118（load_enemies 只在 tests/data_test.gd:104、tests/elemental_shield_test.gd:132 调用）",
                                "tools/validate_data.gd:523-538（结构校验）"],
                      "note": "battle_screen._level_entry(:185-206) 只映射 id/display_name/hp/attack/element/immunities/deck/hq/nation，未带 auras；实战敌人总部来自 hqs.json，Board._make_hq 也不读 auras；elemental_shield_test._mage(:80-91) 是内联夹具。数据/校验/测试仍需要该字段，不删；是否属于 core 接线缺口建议另开任务确认"},
    "enemies.auras.amount": {"verdict": "待确认（仅测试加载路径读；对战未接线）", "reads": ["src/core/unit.gd:116（经 load_enemies 的 Unit.from_dict）", "tools/validate_data.gd:196"],
                            "note": "同 enemies.auras：battle_screen._level_entry 不映射 auras；保留"},
    "enemies.auras.duration": {"verdict": "待确认（仅测试加载路径读；对战未接线）", "reads": ["src/core/unit.gd:117（经 load_enemies 的 Unit.from_dict）", "tools/validate_data.gd:61"],
                              "note": "同 enemies.auras：battle_screen._level_entry 不映射 auras；保留"},
    "enemies.auras.element": {"verdict": "待确认（仅测试加载路径读；对战未接线）", "reads": ["src/core/unit.gd:115（经 load_enemies 的 Unit.from_dict）", "tools/validate_data.gd:538"],
                             "note": "同 enemies.auras：battle_screen._level_entry 不映射 auras；保留"},
    "enemies.auras.innate": {"verdict": "待确认（仅测试加载路径读；对战未接线）", "reads": ["src/core/unit.gd:118（经 load_enemies 的 Unit.from_dict）", "tools/validate_data.gd:538"],
                            "note": "同 enemies.auras：battle_screen._level_entry 不映射 auras；保留"},
    "enemies.id": {"verdict": "活", "reads": ["src/ui/battle_screen.gd:197（_level_entry -> 我方化身 id）"]},
    "enemies.name": {"verdict": "活", "reads": ["src/ui/battle_screen.gd:198（display_name）", "src/ui/main_menu.gd:57"]},
    "enemies.name_en": {"verdict": "活", "reads": ["src/ui/main_menu.gd:57（英文名优先）", "tests/i18n_test.gd:37（非空校验）"]},
    "enemies.hp": {"verdict": "活", "reads": ["src/ui/battle_screen.gd:199/128（覆盖敌方总部 defense）", "src/ui/main_menu.gd:58"]},
    "enemies.attack": {"verdict": "活", "reads": ["src/ui/battle_screen.gd:200（_level_entry.attack）", "src/ui/main_menu.gd:59（界面攻击力）"],
                       "note": "main_menu 图鉴显示攻击力；battle_screen 读入 level.attack，后续是否把它用于敌方总部数值未见消费点，仅如实记为读点"},
    "enemies.desc": {"verdict": "活", "reads": ["src/ui/main_menu.gd:66（图鉴中文回退）"]},
    "enemies.desc_en": {"verdict": "活", "reads": ["src/ui/main_menu.gd:66（图鉴英译）", "tests/i18n_test.gd:137（非空校验）"]},
    "enemies.deck": {"verdict": "活", "reads": ["src/ui/battle_screen.gd:203/119（关卡牌组）", "src/ui/main_menu.gd:61"]},
    "enemies.hq": {"verdict": "活", "reads": ["src/ui/battle_screen.gd:204/123（关卡总部）", "src/ui/main_menu.gd:62"]},
    "enemies.nation": {"verdict": "活", "reads": ["src/ui/battle_screen.gd:205/158", "src/core/ai_brain.gd:1895（AI 按国家找 ai_profile）", "src/ui/main_menu.gd:54"]},
    "enemies.level": {"verdict": "活", "reads": ["src/ui/main_menu.gd:65（难度标签）"]},
    "enemies.immunities": {"verdict": "活", "reads": ["src/ui/battle_screen.gd:202/144", "tools/validate_data.gd:516"]},
    # ---- 牌组表：自动挑到的行是 cards.json 的同名访问，改为指向真正的牌组读点 ----
    "decks.name": {"verdict": "活", "reads": ["src/ui/main_menu.gd:33（牌组列表名）", "tools/deck_builder.gd:88（当前编辑牌组）"]},
    "decks.name_en": {"verdict": "活", "reads": ["src/ui/main_menu.gd:33（英文牌组名优先）"]},
    "decks.hq": {"verdict": "活", "reads": ["src/core/data_loader.gd:60（load_deck_hq_id）", "tools/deck_builder.gd:88", "tools/validate_data.gd:665"]},
    "decks.nation": {"verdict": "活", "reads": ["src/core/data_loader.gd:127/145", "src/ui/main_menu.gd:29", "tools/deck_builder.gd:89"]},
    "decks.ally_nation": {"verdict": "活", "reads": ["src/core/data_loader.gd:146", "src/ui/main_menu.gd:30", "tools/deck_builder.gd:90"]},
    "decks.cards.id": {"verdict": "活", "reads": ["src/core/data_loader.gd:165/215（c[\"id\"]）", "tools/deck_builder.gd:113", "tools/validate_data.gd:680"]},
    "decks.cards.count": {"verdict": "活", "reads": ["src/core/data_loader.gd:166/214（c[\"count\"]）", "tools/deck_builder.gd:114", "tools/validate_data.gd:681"]},
    "nations.element": {"verdict": "活", "reads": ["src/core/ai_brain.gd:1861（按 nation 取元素）", "tools/validate_data.gd:191", "tools/gen_card_index.py:206"],
                        "note": "自动命中 ai_brain.gd:1195 的 auras element 是无关同名；实际读点是 ai_brain.gd:1861"},
    # ---- 动态拼接 key + "_en"，词法 grep 看不到，但确实被运行时读取 ----
    "nations.name_en": {"verdict": "活（动态 key）",
                        "reads": ["src/core/nation_rules.gd:33-38（_loc_field: key + \"_en\"）", "src/core/nation_rules.gd:50（传 name）"],
                        "note": "英文模式下 nation_state().name 取 name_en"},
    "nations.charge_name_en": {"verdict": "活（动态 key）",
                               "reads": ["src/core/nation_rules.gd:33-38（_loc_field: key + \"_en\"）", "src/core/nation_rules.gd:53（传 charge_name）"],
                               "note": "英文模式下 charge_name 取 charge_name_en；tests/i18n_test.gd:217 也有断言"},
    "nations.payoffs.name_en": {"verdict": "活（动态 key）",
                                "reads": ["src/core/nation_rules.gd:33-38（_loc_field）", "src/core/nation_rules.gd:141（传 name）"],
                                "note": "英文模式下 payoff 名取 name_en"},
    "nations.payoffs.desc_en": {"verdict": "活（动态 key）",
                                "reads": ["src/core/nation_rules.gd:33-38（_loc_field）", "src/core/nation_rules.gd:142（传 desc）"],
                                "note": "英文模式下 payoff 说明取 desc_en"},
    # ---- 经 tools/card_lib.gd 给 UI 显示（不是纯工具） ----
    "keywords.id": {"verdict": "活（经 CardLib 给 UI）", "reads": ["tools/card_lib.gd:323（keyword_name）", "tools/card_lib.gd:336（known_keyword_ids）"]},
    "keywords.name": {"verdict": "活（经 CardLib 给 UI）", "reads": ["tools/card_lib.gd:324（keyword_name；src/ui/card_view.gd:324 调）"]},
    "keywords.name_en": {"verdict": "活（经 CardLib 给 UI）", "reads": ["tools/card_lib.gd:325-326（keyword_name 英文分支）"]},
    "keywords.desc": {"verdict": "活（经 CardLib 给 UI）", "reads": ["tools/card_lib.gd:353（keyword_desc；src/ui/card_view.gd:394 调）"]},
    "keywords.desc_en": {"verdict": "活（经 CardLib 给 UI）", "reads": ["tools/card_lib.gd:351-352（keyword_desc 英文分支）"]},
    "keywords.implemented": {"verdict": "只给工具（校验）", "reads": ["tools/card_lib.gd:361（keyword_implemented）", "tools/card_lib.gd:567/837（类型校验）", "tools/validate_data.gd:316"]},
}

LIVE_VERDICT = "活"
TOOLS_VERDICT = "只给工具"
UNKNOWN_VERDICT = "待确认（无读点）"


def load_json(path):
    with io.open(path, "r", encoding="utf-8-sig") as f:
        return json.load(f)


def load_code():
    """{相对路径(/) : 文本}；排除 vendored 素材目录、本脚本与二进制。"""
    out = {}
    for base in CODE_DIRS:
        bdir = os.path.join(ROOT, base)
        if not os.path.isdir(bdir):
            continue
        for dp, dns, fns in os.walk(bdir):
            dns[:] = [d for d in dns if d not in SKIP_DIRS]
            for fn in sorted(fns):
                if not fn.endswith(CODE_EXT):
                    continue
                p = os.path.join(dp, fn)
                rel = os.path.relpath(p, ROOT).replace("\\", "/")
                if rel in SKIP_FILES:
                    continue
                try:
                    with io.open(p, "r", encoding="utf-8", errors="replace") as f:
                        out[rel] = f.read()
                except OSError:
                    pass
    return out


def walk_schema(o, out, path=""):
    """递归收集一个记录里所有 dict 字段路径；路径里 [] 表示数组元素。"""
    if isinstance(o, dict):
        for k, v in o.items():
            p = (path + "." + k) if path else k
            out[p] += 1
            walk_schema(v, out, p)
    elif isinstance(o, list):
        for v in o:
            walk_schema(v, out, path + "[]")


def norm_key(table, path):
    # 数组标记归一：effects.also[].kind 与 effects.also.kind 合并、payoffs[].also[].x 合并
    return table + "." + path.replace("[]", "")


def add_record(table, rec, agg):
    if not isinstance(rec, dict):
        return
    c = collections.Counter()
    walk_schema(rec, c)
    for p, n in c.items():
        key = norm_key(table, p)
        agg[key]["occurrences"] += n
        agg[key]["files"].add(table)


def collect_records():
    """返回 {归一化 key: {'occurrences': int, 'files': set}} 与动态表摘要。"""
    agg = collections.defaultdict(lambda: {"occurrences": 0, "files": set()})
    for fn in sorted(os.listdir(TABLES_DIR)):
        if not fn.endswith(".json"):
            continue
        table = fn[:-5]
        d = load_json(os.path.join(TABLES_DIR, fn))
        if table == "cards":
            for rec in d.get("cards", []):
                add_record(table, rec, agg)
        elif table == "effects":
            for rec in d.get("effects", []):
                add_record(table, rec, agg)
        elif table in ("nations", "hqs", "enemies", "keywords", "elements"):
            for rec in d.get(table, []):
                add_record(table, rec, agg)
        elif table == "akasha_pool":
            for rec in d.get("cards", []):
                add_record(table, rec, agg)
        elif table == "statuses":
            for rec in d.get("statuses", {}).values():
                add_record(table, rec, agg)
        elif table == "reactions":
            for section in ("reactions", "blessings", "tiered"):
                for rec in d.get(section, {}).values():
                    if not isinstance(rec, dict):
                        continue
                    c = collections.Counter()
                    walk_schema(rec, c)
                    for p, n in c.items():
                        key = "reactions." + section + "." + p.replace("[]", "")
                        agg[key]["occurrences"] += n
                        agg[key]["files"].add("reactions.json")
        elif table in ("ui_text", "ai_weights"):
            continue
    # decks：14 份；每份顶层字段计 1，cards[] 的 id/count 按条目计
    for fn in sorted(os.listdir(DECKS_DIR)):
        if not fn.endswith(".json"):
            continue
        d = load_json(os.path.join(DECKS_DIR, fn))
        for k in d:
            if k == "cards":
                for rec in d.get("cards", []):
                    if isinstance(rec, dict):
                        for kk in rec:
                            key = "decks.cards." + kk
                            agg[key]["occurrences"] += 1
                            agg[key]["files"].add("decks/*.json")
            else:
                key = "decks." + k
                agg[key]["occurrences"] += 1
                agg[key]["files"].add("decks/*.json")
    return agg


def bundle_summary():
    """ui_text / ai_weights 整表摘要（它们不是记录字段表）。"""
    out = {}
    ui = load_json(os.path.join(TABLES_DIR, "ui_text.json"))
    zh, en = ui.get("texts", {}), ui.get("texts_en", {})
    out["ui_text"] = {
        "zh_keys": len(zh), "en_keys": len(en),
        "zh_only": sorted(set(zh) - set(en)), "en_only": sorted(set(en) - set(zh)),
        "note": "动态键文案整表（UiText.t/tf 按 key 取，含前缀拼接），不是记录字段；本轮不清理",
    }
    aw = load_json(os.path.join(TABLES_DIR, "ai_weights.json"))
    leaves = []

    def walk_aw(o, path=""):
        if isinstance(o, dict):
            for k, v in o.items():
                walk_aw(v, (path + "." + k) if path else k)
        else:
            leaves.append(path)

    walk_aw(aw)
    code = load_code()
    blob = "\n".join(code.values())
    zero = []
    for p in leaves:
        leaf = p.rsplit(".", 1)[-1]
        if leaf == "version":
            continue
        if not re.search(r"(?<![A-Za-z0-9_])" + re.escape(leaf) + r"(?![A-Za-z0-9_])", blob):
            zero.append(p)
    out["ai_weights"] = {"leaves": len(leaves), "unreferenced_by_name": zero,
                         "note": "AI 权重配置整表（ai_weights_test 校验）；268 个叶子名在代码里全部出现；本轮不清理"}
    return out


class CodeIndex:
    def __init__(self, code):
        self.lines = {f: t.splitlines() for f, t in code.items()}

    def literal_refs(self, name):
        """按字符串键取字段的读点：.get("x") / ["x"] / .has("x")，单双引号都认。"""
        q = r"""["']"""
        pat = re.compile(
            r"\.get\(\s*" + q + re.escape(name) + q +
            r"|\[\s*" + q + re.escape(name) + q + r"\s*\](?!\s*=[^=])" +
            r"|\.has\(\s*" + q + re.escape(name) + q
        )
        hits = []
        for f in sorted(self.lines):
            for i, line in enumerate(self.lines[f], 1):
                s = line.strip()
                if not s or s.startswith(("#", "//", ";")):
                    continue  # 纯注释不算
                if f == "src/core/data_loader.gd" and 101 <= i <= 110:
                    continue  # _localized() 的 name/desc 中转副本：单独在 OVERRIDES 说明
                if pat.search(line):
                    hits.append((f, i, s))
        return hits


def pick_reads(table, leaf, refs, over):
    """优先 TABLE_READERS 顺序里的文件，每文件取 1 条；最多 3 条。"""
    if "reads" in over:
        return list(over["reads"])
    order = TABLE_READERS.get(table, [])
    by_file = collections.defaultdict(list)
    for f, i, s in refs:
        by_file[f].append((i, s))
    chosen = []
    for f in order:
        if f in by_file:
            chosen.append("%s:%d" % (f, by_file[f][0][0]))
            if len(chosen) >= 3:
                break
    if len(chosen) < 3:
        # 再补：其它 src > tools > tests
        def area(f):
            return (0 if f.startswith("src/") else (1 if f.startswith("tools/") else 2), f)
        for f in sorted(by_file, key=area):
            tag = "%s:%d" % (f, by_file[f][0][0])
            if tag in chosen:
                continue
            chosen.append(tag)
            if len(chosen) >= 3:
                break
    return chosen


def infer_verdict(table, leaf, reads, over):
    if "verdict" in over:
        return over["verdict"]
    files = [r.split(":")[0] for r in reads]
    if any(f.startswith("src/") for f in files):
        return LIVE_VERDICT
    if any(f.startswith(("tools/", "tests/")) for f in files):
        return TOOLS_VERDICT
    return UNKNOWN_VERDICT


def build_report():
    code = load_code()
    idx = CodeIndex(code)
    agg = collect_records()
    rows = []
    for key in sorted(agg):
        meta = agg[key]
        table = key.split(".", 1)[0]
        leaf = key.rsplit(".", 1)[-1]
        over = OVERRIDES.get(key, {})
        refs = idx.literal_refs(leaf) if leaf and not leaf.startswith("_") else []
        reads = pick_reads(table, leaf, refs, over)
        verdict = infer_verdict(table, leaf, reads, over)
        rows.append({
            "key": key, "table": table, "field": leaf,
            "occurrences": meta["occurrences"], "files": sorted(meta["files"]),
            "verdict": verdict, "reads": reads,
            "note": over.get("note", ""),
            "ref_count": len(refs),
        })
    return rows, bundle_summary()


def check_removed():
    targets = {"cards": os.path.join(TABLES_DIR, "cards.json"),
               "akasha_pool": os.path.join(TABLES_DIR, "akasha_pool.json")}
    arr_key = {"cards": "cards", "akasha_pool": "cards"}
    bad = []
    for (table, field), why in REMOVED_FIELDS.items():
        d = load_json(targets[table])
        for rec in d.get(arr_key[table], []):
            if isinstance(rec, dict) and field in rec:
                bad.append("%s.%s（%s）" % (table, field, rec.get("id", "?")))
    if bad:
        print("发现禁止回潮的字段: " + ", ".join(bad))
        return 1
    print("OK: 禁止回潮字段 0 命中（%s）" % "、".join("%s.%s" % k for k in REMOVED_FIELDS))
    return 0


def print_markdown(rows, bundles):
    print("# 数据字段审计（自动生成：python tools/data_fields_audit.py）")
    print("")
    print("字段 %d 个；数据出现次数按记录/嵌套数组展开计数；读点只列代码行（文件:行）。" % len(rows))
    print("")
    print("## ui_text / ai_weights（动态键整表，不是记录字段）")
    print("")
    print("- ui_text: texts %d 键 / texts_en %d 键；仅中文 %d，仅英文 %d；%s" % (
        bundles["ui_text"]["zh_keys"], bundles["ui_text"]["en_keys"],
        len(bundles["ui_text"]["zh_only"]), len(bundles["ui_text"]["en_only"]),
        bundles["ui_text"]["note"]))
    print("- ai_weights: 叶子 %d 个，代码里按名 0 次出现的叶子 %d 个；%s" % (
        bundles["ai_weights"]["leaves"], len(bundles["ai_weights"]["unreferenced_by_name"]),
        bundles["ai_weights"]["note"]))
    cur = None
    for r in rows:
        if r["table"] != cur:
            cur = r["table"]
            print("")
            print("## %s（%d 个字段路径）" % (cur, sum(1 for x in rows if x["table"] == cur)))
            print("")
            print("| 字段 | 出现 | 结论 | 读点 / 说明 |")
            print("|---|---:|---|---|")
        reads = "；".join(r["reads"]) if r["reads"] else "—"
        note = ("；" + r["note"]) if r["note"] else ""
        print("| `%s` | %d | %s | %s%s |" % (r["key"], r["occurrences"], r["verdict"], reads, note))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="只检查已删字段是否回潮")
    ap.add_argument("--json", action="store_true", help="机读 JSON")
    args = ap.parse_args()
    if args.check:
        return check_removed()
    rows, bundles = build_report()
    if args.json:
        print(json.dumps({"fields": rows, "bundles": bundles, "removed": [
            {"table": k[0], "field": k[1], "reason": v} for k, v in REMOVED_FIELDS.items()
        ]}, ensure_ascii=False, indent=2))
    else:
        print_markdown(rows, bundles)
    return 0


if __name__ == "__main__":
    sys.exit(main())
