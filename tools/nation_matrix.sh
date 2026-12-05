#!/usr/bin/env bash
# 七国两两对打矩阵。只跑 i<j（避免重复），每对 GAMES 局（默认 60，20 局时抽样误差 ±11%，不能用）。
# 输出各行是「我方主国」，各列是「敌方主国」，数字是我方胜率。
GODOT=${GODOT:-'C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'}
DECKS=(deck_01.json deck_02.json deck_03.json deck_04.json deck_05.json deck_06.json deck_07.json)
NAMES=(蒙德 璃月 稻妻 须弥 枫丹 纳塔 至冬)
GAMES=${GAMES:-60}
N=${#DECKS[@]}
OUT=$(mktemp)
for ((i=0;i<N;i++)); do
  for ((j=i+1;j<N;j++)); do
    p=$("$GODOT" --headless --path . --script res://tools/balance_sim.gd -- --games "$GAMES" --deck-a "${DECKS[$i]}" --deck-b "${DECKS[$j]}" 2>/dev/null | grep "玩家胜率" | sed 's/.*玩家胜率 \([0-9.]*\)%.*/\1/')
    echo "$i $j $p" >> "$OUT"
    r=$(python -c "print('%.1f' % (100-$p))")
    echo "$j $i $r" >> "$OUT"
  done
done
python - "$OUT" "${NAMES[*]}" <<'PY'
import sys
rows={}
for line in open(sys.argv[1]):
    a,b,p=line.split()
    rows[(int(a),int(b))]=p
names=sys.argv[2].split()
n=len(names)
print('        ' + ' '.join('%6s'%x for x in names) + '  平均')
for i in range(n):
    vals=[]
    cells=[]
    for j in range(n):
        if i==j: cells.append('%6s'%'--'); continue
        p=rows.get((i,j),'-')
        cells.append('%6s'%p)
        try: vals.append(float(p))
        except: pass
    avg=sum(vals)/len(vals) if vals else 0
    print('%-7s'%names[i] + ' '.join(cells) + '  %5.1f'%avg)
PY
rm -f "$OUT"
