#!/bin/bash
# ⚠ 归档：硬编码本机路径（C:/Users/LD/.../M4-preview 与 Godot exe），换机器前先改；见 tools/_m4/README.md。
# 跑全部数据门禁，日志落在 logs/m4/<name>.log
cd "C:/Users/LD/Desktop/资料/whk/test/M4-preview" || exit 1
GODOT='C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
mkdir -p logs/m4
run() {
  local name="$1" path="$2" tmo="${3:-320}"
  timeout "$tmo" "$GODOT" --path . --headless --script "res://$path" > "logs/m4/$name.log" 2>&1
  echo "$name exit=$?"
}
run validate_data tools/validate_data.gd 200
run balance_sim tools/balance_sim.gd 300
run nation_check tools/nation_check.gd 200
run order_audit tools/order_audit.gd 200
run unit_audit tools/unit_audit.gd 200
run order_check tools/order_check.gd 200
run effect_dispatch_check tools/effect_dispatch_check.gd 200
run data_test tests/data_test.gd 300
run battle_m2_test tests/battle_m2_test.gd 300
run lore_check tools/lore_check.gd 300
