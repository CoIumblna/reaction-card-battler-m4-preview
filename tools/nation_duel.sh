#!/usr/bin/env bash
# 单国 vs 其他国家 的胜率（用真实牌组 + 真实总部技能）。
# 用法： GAMES=30 tools/nation_duel.sh 1   → deck_01(蒙德) 打 deck_02..07
GODOT=${GODOT:-'C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'}
IDX=${1:-1}
GAMES=${GAMES:-30}
DECKS=(deck_01.json deck_02.json deck_03.json deck_04.json deck_05.json deck_06.json deck_07.json)
NAMES=(蒙德 璃月 稻妻 须弥 枫丹 纳塔 至冬)
A=${DECKS[$((IDX-1))]}
echo "=== ${NAMES[$((IDX-1))]} ($A) vs 各国，每对 $GAMES 局 ==="
tot=0; n=0
for j in 0 1 2 3 4 5 6; do
  [ $((j+1)) -eq "$IDX" ] && continue
  B=${DECKS[$j]}
  out=$("$GODOT" --headless --path . --script res://tools/balance_sim.gd -- --games "$GAMES" --seed 42 --deck-a "$A" --deck-b "$B" 2>/dev/null | grep "玩家胜率")
  p=$(echo "$out" | sed 's/.*玩家胜率 \([0-9.]*\)%.*/\1/')
  printf "  vs %-6s %5s%%\n" "${NAMES[$j]}" "$p"
  tot=$(python -c "print($tot+$p)"); n=$((n+1))
done
python -c "print('  平均胜率 %.1f%%（50%% = 镜像公平）' % ($tot/$n))"
