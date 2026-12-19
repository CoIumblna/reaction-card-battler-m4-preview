#!/usr/bin/env bash
# 七国两两对打矩阵（真实牌组 + 真实总部/流派技能）。
#
# 为什么要有这个：用户 m46075「蒙德的那个动一步就加攻击力的有点恐怖了，
# 考虑也平衡一下总部技能的强度」。「恐怖」必须用一个可复现的数字说话 ——
# 单看某一条 rule 是 +1 还是 +3 说明不了什么，要看它在胜负上的体现。
#
# 用法：
#   bash tools/nation_matrix2.sh            # 默认每对 30 局
#   GAMES=60 bash tools/nation_matrix2.sh   # 更准（±7%），更慢
#
# 输出：行 = 我方主国，列 = 敌方主国，单元格 = 我方胜率。
#   50% = 公平；>55% 明显偏强；<45% 明显偏弱。
GODOT=${GODOT:-'C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'}
DECKS=(deck_01.json deck_02.json deck_03.json deck_04.json deck_05.json deck_06.json deck_07.json)
NAMES=(蒙德 璃月 稻妻 须弥 枫丹 纳塔 至冬)
GAMES=${GAMES:-30}
N=${#DECKS[@]}
OUT=$(mktemp)
for ((i=0;i<N;i++)); do
  for ((j=0;j<N;j++)); do
    [ "$i" -eq "$j" ] && continue
    p=$("$GODOT" --headless --path . --script res://tools/balance_sim.gd -- \
        --games "$GAMES" --seed 42 \
        --deck-a "${DECKS[$i]}" --deck-b "${DECKS[$j]}" 2>/dev/null \
        | grep "玩家胜率" | sed 's/.*玩家胜率 \([0-9.]*\)%.*/\1/')
    echo "$i $j ${p:--}" >> "$OUT"
  done
done
python - "$OUT" "${NAMES[*]}" <<'PY'
import sys
rows = {}
for line in open(sys.argv[1]):
    a, b, p = line.split()
    rows[(int(a), int(b))] = p
names = sys.argv[2].split()
n = len(names)
print("                 " + "".join("%7s" % x for x in names) + "   平均")
for i in range(n):
    cells = []
    vals = []
    for j in range(n):
        if i == j:
            cells.append("%7s" % "--")
            continue
        p = rows.get((i, j), "-")
        cells.append("%7s" % p)
        try:
            vals.append(float(p))
        except Exception:
            pass
    avg = sum(vals) / len(vals) if vals else 0.0
    print("%-14s " % names[i] + "".join(cells) + "  %5.1f" % avg)
print()
print("判据：平均 45~55% 为健康；>55% 偏强，<45% 偏弱")
PY
rm -f "$OUT"
