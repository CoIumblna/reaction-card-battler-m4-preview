# 详细自检（主套之外的那一半验收）—— 教练每轮手工跑的检查，固化成脚本。
#
# 用法：
#   tools\preflight.bat                      双击或命令行
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\preflight.ps1
#   由 run_tests.bat 自动调用（所以平时只跑 run_tests.bat 就够了）
#
# 它做七件事（run_tests.bat / check.ps1 不做的部分）：
#   1. 数据校验 tools/validate_data.gd —— 必须 PASS
#   2. 旧字段残留 has_acted —— M3.1 启用后必须 0 命中
#   3. EXPECTED_CHECKS 声明完整性 —— 每个测试文件都必须声明
#   4. 单位卡 unit_class 覆盖率 —— cards.json 里单位卡必须都标了兵科
#   5. 平衡冒烟 balance_sim 100 场 —— 胜率 45–60%、平均回合 8–20、RUNNING 0
#   6. 脚本编码 —— *.bat 必须 CRLF + 纯 ASCII；*.ps1 有中文必须 UTF-8 BOM
#   7. 工作区噪音 —— statuses.json 的行尾换行假 diff
#
# 注意：tests/pending 的待启用基线不在本脚本里 —— 那一块由 run_tests.bat 的
#       PENDING 段直接打印在主套结果下面（同一个终端一次看完），见 tools/README.md。
#
param(
    [string]$Godot = "",
    [string]$ProjectRoot = "",
    [int]$BalanceGames = 100,
    [switch]$Verbose
)

$ErrorActionPreference = "Continue"

if ($Godot -eq "") {
    if ($env:GODOT) { $Godot = $env:GODOT }
    else {
        # 【2026-12-10 修】原来写死「往上 4 层」= 资料\，而 Godot 装在 桌面\ —— 差一层，
        # 于是 tools\preflight.bat 直接报「找不到 Godot」。改成逐层向上找，
        # 哪一层命中就用哪一层（副本被复制到别的目录也能用），最后才回落到写死路径。
        $Godot = ""
        # Portable bundled engine first (same folder layout as play_game.bat).
        $bundled = Join-Path $PSScriptRoot "..\godot\Godot_v4.7.2-stable_win64_console.exe"
        if (Test-Path $bundled) { $Godot = $bundled }
        $walk = $PSScriptRoot
        for ($i = 0; $i -lt 8; $i++) {
            foreach ($cand in @(
                (Join-Path $walk "Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"),
                (Join-Path $walk "Godot_v4.7.2-stable_win64_console.exe")
            )) {
                if (-not $Godot -and (Test-Path $cand)) { $Godot = $cand }
            }
            if ($Godot) { break }
            $walk = Join-Path $walk ".."
        }
        if (-not $Godot) {
            $Godot = Join-Path $PSScriptRoot "..\godot\Godot_v4.7.2-stable_win64_console.exe"
        }
    }
}
if ($ProjectRoot -eq "") {
    $ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
}

if (-not (Test-Path $Godot)) {
    Write-Host "[错误] 找不到 Godot：$Godot" -ForegroundColor Red
    Write-Host "       设置环境变量 GODOT，或传 -Godot <路径>。" -ForegroundColor Yellow
    exit 2
}

$fails = 0
$warns = 0
$oks = 0
$sectionTitle = ""

# 静默原则：一节的标题只在「这节有问题要说」或者 -Verbose 时才打印。
# 全绿时整份报告只剩结论那一行，红的地方立刻跳出来。
function Show-Section {
    if ($sectionTitle -ne "") {
        Write-Host ""
        Write-Host $sectionTitle
        $script:sectionTitle = ""
    }
}

function Say-Fail { param([string]$Msg)
    Show-Section
    Write-Host ("  [FAIL] " + $Msg) -ForegroundColor Red
    $script:fails++
}
function Say-Warn { param([string]$Msg)
    Show-Section
    Write-Host ("  [warn] " + $Msg) -ForegroundColor Yellow
    $script:warns++
}
function Say-Ok { param([string]$Msg)
    $script:oks++
    if ($Verbose) { Show-Section; Write-Host ("  [ok]   " + $Msg) -ForegroundColor Green }
}
function Say-Info { param([string]$Msg)
    if ($Verbose) { Show-Section; Write-Host ("  " + $Msg) -ForegroundColor DarkGray }
}

Write-Host "========== 详细自检（主套之外） =========="
Write-Host "项目：$ProjectRoot"
Write-Host ("Godot：{0}" -f $Godot)


# ---------------------------------------------------------------- 1. 数据校验
$sectionTitle = "[1] 数据校验 tools/validate_data.gd"
$validatePath = Join-Path $ProjectRoot "tools\validate_data.gd"
if (-not (Test-Path $validatePath)) {
    Say-Warn "没有 tools/validate_data.gd，跳过"
} else {
    $vout = & $Godot --headless --path $ProjectRoot --script res://tools/validate_data.gd 2>&1 | Out-String
    $vpass = $vout.Contains("PASS") -and (-not $vout.Contains("[ERROR]"))
    if ($vpass) {
        Say-Ok "PASS（cards/reactions/statuses/elements 合法）"
    } else {
        Say-Fail "validate_data FAIL —— 改 data/ 后必须过。逐条错误："
        Show-Section
        Write-Host $vout
        Write-Host "  手动跑：& `$g --headless --path . --script res://tools/validate_data.gd"
    }
}

# ---------------------------------------------------------------- 3. 旧字段残留
$sectionTitle = "[2] 旧字段残留 has_acted"
$m31Enabled = Test-Path (Join-Path $ProjectRoot "tests\keywords_test.gd")
$srcDir = Join-Path $ProjectRoot "src"
$hits = @()
if (Test-Path $srcDir) {
    foreach ($f in (Get-ChildItem $srcDir -Filter "*.gd" -Recurse -File)) {
        $n = 0
        foreach ($line in (Get-Content $f.FullName)) {
            $n++
            if ($line -match "has_acted") { $hits += ("{0}:{1}" -f $f.Name, $n) }
        }
    }
}
if ($hits.Count -eq 0) {
    Say-Ok "src/ 里没有 has_acted（M3.1 已拆成 has_moved / has_attacked）"
} elseif ($m31Enabled) {
    Say-Fail ("keywords_test 已启用，src/ 里仍有 {0} 处 has_acted 残留：{1}" -f $hits.Count, ($hits -join "、"))
    Say-Info "残影不会报错但会静默失效（GDScript 动态属性），主套红的时候极难查"
} else {
    Say-Info ("还有 {0} 处 has_acted（M3.1 未启用，属正常）：{1}" -f $hits.Count, ($hits -join "、"))
}

# ---------------------------------------------------------------- 3. EXPECTED_CHECKS
$sectionTitle = "[3] EXPECTED_CHECKS 声明完整性"
$testFiles = @(Get-ChildItem (Join-Path $ProjectRoot "tests") -Filter "*_test.gd" -File | Sort-Object Name)
$missing = @()
foreach ($f in $testFiles) {
    $t = Get-Content $f.FullName -Raw
    if ($t -notmatch "const EXPECTED_CHECKS := (\d+)") { $missing += $f.Name }
}
if ($missing.Count -eq 0) {
    Say-Ok ("{0} 个测试文件都声明了 EXPECTED_CHECKS" -f $testFiles.Count)
} else {
    Say-Fail ("没声明 EXPECTED_CHECKS：{0} —— 项数漏跑时会假绿" -f ($missing -join "、"))
}

# ---------------------------------------------------------------- 5. 兵科覆盖
$sectionTitle = "[4] 单位卡 unit_class 覆盖率（cards.json）"
$cardsPath = Join-Path $ProjectRoot "data\tables\cards.json"
if (-not (Test-Path $cardsPath)) {
    Say-Warn "没有 data/tables/cards.json，跳过"
} else {
    try {
        $cardsDoc = Get-Content $cardsPath -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        Say-Fail "cards.json 解析失败：$($_.Exception.Message)"
        $cardsDoc = $null
    }
    if ($cardsDoc -ne $null) {
        $unitCards = @($cardsDoc.cards | Where-Object { $_.type -eq "unit" })
        $noClass = @($unitCards | Where-Object { -not $_.unit_class -or $_.unit_class -eq "" })
        $classes = @($unitCards | Where-Object { $_.unit_class } | ForEach-Object { $_.unit_class } | Sort-Object -Unique)
        if ($unitCards.Count -eq 0) {
            Say-Info "cards.json 里没有单位卡"
        } elseif ($noClass.Count -eq 0) {
            Say-Ok ("{0} 张单位卡都标了兵科（{1}）" -f $unitCards.Count, ($classes -join "、"))
        } else {
            Say-Warn ("{0}/{1} 张单位卡没标 unit_class：{2}" -f $noClass.Count, $unitCards.Count, (($noClass | ForEach-Object { $_.id }) -join "、"))
            Say-Info "M3.1 测试自己造卡不受影响；M3.3/M3.4 落地前应补齐（不允许空兵科进真实卡池）"
        }
    }
}

# ---------------------------------------------------------------- 5. 平衡冒烟
$sectionTitle = ("[5] 平衡冒烟 balance_sim {0} 场" -f $BalanceGames)
$simPath = Join-Path $ProjectRoot "tools\balance_sim.gd"
if (-not (Test-Path $simPath)) {
    Say-Warn "没有 tools/balance_sim.gd，跳过"
} else {
    $argsSim = @("--headless", "--path", $ProjectRoot, "--script", "res://tools/balance_sim.gd", "--", "--games", "$BalanceGames")
    $simOut = & $Godot @argsSim 2>&1 | Out-String
    $mWin = [regex]::Match($simOut, "玩家胜率 ([\d\.]+)%")
    $mTurn = [regex]::Match($simOut, "平均回合 ([\d\.]+)")
    $mRun = [regex]::Match($simOut, "超时/RUNNING ([\d\.]+)%")
    if (-not ($mWin.Success -and $mTurn.Success)) {
        Say-Fail "balance_sim 没跑出结果（可能对局卡死）；直接跑它看输出"
        Say-Info "& `$g --headless --path . --script res://tools/balance_sim.gd -- --games $BalanceGames"
    } else {
        $winrate = [double]$mWin.Groups[1].Value
        $turns = [double]$mTurn.Groups[1].Value
        $runPct = 0.0
        if ($mRun.Success) { $runPct = [double]$mRun.Groups[1].Value }
        $okWin = ($winrate -ge 45.0) -and ($winrate -le 60.0)
        $okTurn = ($turns -ge 8.0) -and ($turns -le 20.0)
        $okRun = ($runPct -lt 1.0)
        if ($okWin -and $okTurn -and $okRun) {
            Say-Ok ("胜率 {0}%（目标 45–60%）、平均 {1} 回合（目标 8–20）、RUNNING {2}%" -f $winrate, $turns, $runPct)
        } else {
            $bad = @()
            if (-not $okWin) { $bad += "胜率 $winrate% 出区间 45–60%" }
            if (-not $okTurn) { $bad += "平均 $turns 回合出区间 8–20" }
            if (-not $okRun) { $bad += "RUNNING $runPct% ≥ 1%" }
            Say-Warn ("平衡指标出界（M3.8 才调参，本阶段只做记录）：" + ($bad -join "；"))
            Say-Info "平衡基线见 docs/balance-report.md；调参归 M3.8，本块不动数值"
        }
    }
}

# ---------------------------------------------------------------- 6. 脚本编码
$sectionTitle = "[6] 脚本编码（.bat = CRLF + 纯 ASCII；.ps1 有中文 = UTF-8 BOM）"
$scriptFiles = @()
$scriptFiles += @(Get-ChildItem $ProjectRoot -Filter "*.bat" -File -ErrorAction SilentlyContinue)
$scriptFiles += @(Get-ChildItem (Join-Path $ProjectRoot "tools") -Filter "*.bat" -File -ErrorAction SilentlyContinue)
$scriptFiles += @(Get-ChildItem (Join-Path $ProjectRoot "tools") -Filter "*.ps1" -File -ErrorAction SilentlyContinue)
$encBad = @()
foreach ($sf in $scriptFiles) {
    $bytes = [System.IO.File]::ReadAllBytes($sf.FullName)
    if ($sf.Extension -eq ".bat") {
        $text = [System.Text.Encoding]::ASCII.GetString($bytes)
        $hasNonAscii = $false
        foreach ($b in $bytes) { if ($b -gt 127) { $hasNonAscii = $true; break } }
        $hasCrlf = $text.Contains("`r`n")
        $hasLoneLf = ($text -replace "`r`n", "") -match "(?<!`r)`n"
        if ($hasNonAscii) { $encBad += ("{0}（含非 ASCII 字符，cmd 会乱码）" -f $sf.Name) }
        if (-not $hasCrlf) { $encBad += ("{0}（不是 CRLF）" -f $sf.Name) }
        elseif ($hasLoneLf) { $encBad += ("{0}（混有裸 LF 行）" -f $sf.Name) }
    } else {
        $hasBom = ($bytes.Length -ge 3) -and ($bytes[0] -eq 0xEF) -and ($bytes[1] -eq 0xBB) -and ($bytes[2] -eq 0xBF)
        $nonAscii = $false
        foreach ($b in $bytes) { if ($b -gt 127) { $nonAscii = $true; break } }
        if ($nonAscii -and -not $hasBom) { $encBad += ("{0}（有中文但没有 UTF-8 BOM，PowerShell 5.1 会乱码）" -f $sf.Name) }
    }
}
if ($encBad.Count -eq 0) {
    Say-Ok ("{0} 个脚本编码都合规" -f $scriptFiles.Count)
} else {
    foreach ($e in $encBad) { Say-Warn $e }
    Say-Info "修法：.bat 用 CRLF + 纯 ASCII；.ps1 存成 UTF-8 with BOM"
}

# ---------------------------------------------------------------- 7. 工作区噪音
$sectionTitle = "[7] 工作区噪音（编辑器自动改的行尾换行）"
$gitCmd = Get-Command git -ErrorAction SilentlyContinue
if (-not $gitCmd -or -not (Test-Path (Join-Path $ProjectRoot ".git"))) {
    Say-Info "不是 git 仓库或没有 git，跳过"
} else {
    $noiseTargets = @("data/tables/statuses.json", "data/tables/cards.json", "data/tables/elements.json", "data/tables/reactions.json")
    $noise = @()
    foreach ($t in $noiseTargets) {
        $d = & git -C $ProjectRoot diff --numstat -- $t 2>$null
        if (-not $d) { continue }
        $parts = ($d -split "\s+")
        if ($parts.Count -ge 3 -and $parts[0] -eq "1" -and $parts[1] -eq "1") {
            $detail = & git -C $ProjectRoot diff -- $t 2>$null | Out-String
            if ($detail -match "No newline at end of file") { $noise += $t }
        }
    }
    if ($noise.Count -eq 0) {
        Say-Ok "data/tables/*.json 没有行尾换行假 diff"
    } else {
        Say-Warn ("纯行尾换行 diff：" + ($noise -join "、"))
        Say-Info ("还原：git checkout -- " + ($noise -join " "))
    }
    $dirty = @(& git -C $ProjectRoot status --porcelain 2>$null)
    if ($dirty.Count -eq 0) {
        Say-Ok "工作区干净"
    } else {
        # 未提交改动是常态（学员正在写代码），只在 -Verbose 下列出来，不算问题
        Say-Info ("工作区有 {0} 项改动：" -f $dirty.Count)
        foreach ($line in $dirty) { Say-Info ("    " + $line) }
    }
}

# ---------------------------------------------------------------- 8. 中文字体
$sectionTitle = "[8] 中文字体（M4 界面基座）"
$fontCheck = Join-Path $ProjectRoot "tools\check_font.gd"
if (-not (Test-Path $fontCheck)) {
    Say-Info "还没有 tools/check_font.gd（M4 之前属正常），跳过"
} else {
    $fout = & $Godot --headless --path $ProjectRoot --script res://tools/check_font.gd 2>&1 | Out-String
    if ($fout.Contains("[FONT OK]")) {
        $m = [regex]::Match($fout, "\[FONT OK\]\s*(.+)")
        $fname = if ($m.Success) { $m.Groups[1].Value.Trim() } else { "?" }
        Say-Ok ("中文字形可用，实际字体：{0}" -f $fname)
    } else {
        Say-Fail "中文字形不可用 —— 界面会显示成方块（M4 全部界面都依赖它）"
        Show-Section
        Write-Host $fout
        Say-Info "修法：检查 src/ui/ui_theme.gd 的 FONT_NAMES，或装一款中文字体"
    }
}

# ---------------------------------------------------------------- 8b. 词条机制
$sectionTitle = "[8b] 词条机制（17 种词条逐个验证真的有效果）"
$kwCheck = Join-Path $ProjectRoot "tools\keyword_check.gd"
if (-not (Test-Path $kwCheck)) {
    Say-Info "还没有 tools/keyword_check.gd，跳过"
} else {
    $kout = & $Godot --headless --path $ProjectRoot --script res://tools/keyword_check.gd 2>&1 | Out-String
    if ($kout.Contains("PASS") -and (-not $kout.Contains("[FAIL]")) -and (-not $kout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($kout, "共 (\d+) 项检查")
        $cnt = if ($m.Success) { $m.Groups[1].Value } else { "?" }
        Say-Ok ("词条机制 {0} 项全通过（卡面写了就必须真的生效）" -f $cnt)
    } else {
        Say-Fail "tools/keyword_check.gd 没过 —— 有词条卡面写了效果但代码里没实现"
        Show-Section
        Write-Host $kout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/keyword_check.gd"
    }
}

# ---------------------------------------------------------------- 8d. 战线居中排布
# KARDS 的战线是「有几个单位就紧凑居中排一排」，不是按卡槽位显示。
# 这里只验几何：1 个居中、3 个对称、5 个等距不重叠、0 个为空。
$sectionTitle = "[8d] 战线居中排布（单位按图上顺序排，不按卡槽）"
$ctCheck = Join-Path $ProjectRoot "tools\center_check.gd"
if (-not (Test-Path $ctCheck)) {
    Say-Info "还没有 tools/center_check.gd，跳过"
} else {
    $cout = & $Godot --headless --path $ProjectRoot --script res://tools/center_check.gd 2>&1 | Out-String
    if ($cout.Contains("PASS") -and (-not $cout.Contains("[FAIL]")) -and (-not $cout.Contains("SCRIPT ERROR"))) {
        $m2 = [regex]::Match($cout, "共 (\d+) 项检查")
        $c2 = if ($m2.Success) { $m2.Groups[1].Value } else { "?" }
        Say-Ok ("战线居中排布 {0} 项全通过" -f $c2)
    } else {
        Say-Fail "tools/center_check.gd 没过 —— 战线排布不是居中/对称/等距"
        Show-Section
        Write-Host $cout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/center_check.gd"
    }
}

# ---------------------------------------------------------------- 8e. 拖拽机制
# KARDS 的操作全是拖：左键拖=部署/移动/攻击，右键拖=放技能，同一套状态机。
# 这里跑一遍真实场景，验证「按在 X 松在 Y」真的能出牌/推进/放技能。
$sectionTitle = "[8e] 拖拽机制（一套状态机：左键移动攻击 / 右键技能）"
$drCheck = Join-Path $ProjectRoot "tools\drag_check.gd"
if (-not (Test-Path $drCheck)) {
    Say-Info "还没有 tools/drag_check.gd，跳过"
} else {
    $drout = & $Godot --headless --path $ProjectRoot --script res://tools/drag_check.gd 2>&1 | Out-String
    if ($drout.Contains("PASS") -and (-not $drout.Contains("[FAIL]")) -and (-not $drout.Contains("SCRIPT ERROR"))) {
        $m3 = [regex]::Match($drout, "共 (\d+) 项检查")
        $c3 = if ($m3.Success) { $m3.Groups[1].Value } else { "?" }
        Say-Ok ("拖拽机制 {0} 项全通过（部署/推线/技能都能落地）" -f $c3)
    } else {
        Say-Fail "tools/drag_check.gd 没过 —— 拖拽出牌/推线/放技能链路断了"
        Show-Section
        Write-Host $drout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/drag_check.gd"
    }
}

# ---------------------------------------------------------------- 8f. 主动技能
$sectionTitle = "[8f] 主动技能（主效果 + 追加效果两段式都要真的落地）"
$skCheck = Join-Path $ProjectRoot "tools\skill_check.gd"
if (-not (Test-Path $skCheck)) {
    Say-Info "还没有 tools/skill_check.gd，跳过"
} else {
    $skout = & $Godot --headless --path $ProjectRoot --script res://tools/skill_check.gd 2>&1 | Out-String
    if ($skout.Contains("PASS") -and (-not $skout.Contains("[FAIL]")) -and (-not $skout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($skout, "共 (\d+) 项检查")
        $cnt = if ($m.Success) { $m.Groups[1].Value } else { "?" }
        Say-Ok ("主动技能 {0} 项全通过（穿透/治疗/召唤/扣费/每回合一次）" -f $cnt)
    } else {
        Say-Fail "tools/skill_check.gd 没过 —— 主动技能的主效果或追加效果没落地"
        Show-Section
        Write-Host $skout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/skill_check.gd"
    }
}

# ---------------------------------------------------------------- 8g. 战场单位块
$sectionTitle = "[8g] 战场单位块（不写字，全靠图标）"
$tileCheck = Join-Path $ProjectRoot "tools\tile_check.gd"
if (-not (Test-Path $tileCheck)) {
    Say-Info "还没有 tools/tile_check.gd，跳过"
} else {
    $tlout = & $Godot --headless --path $ProjectRoot --script res://tools/tile_check.gd 2>&1 | Out-String
    if ($tlout.Contains("PASS") -and (-not $tlout.Contains("[FAIL]")) -and (-not $tlout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($tlout, "共 (\d+) 项检查")
        $cnt = if ($m.Success) { $m.Groups[1].Value } else { "?" }
        Say-Ok ("战场单位块 {0} 项全通过（技能/词条图标、花费亮暗、攻防数字）" -f $cnt)
    } else {
        Say-Fail "tools/tile_check.gd 没过 —— 战场单位上的图标或数值显示不对"
        Show-Section
        Write-Host $tlout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/tile_check.gd"
    }
}

# ---------------------------------------------------------------- 8i. 场地机制
$sectionTitle = "[8j] 七国流派框架（国情值 / 总部两个流派按键 / 六条新规则）"
# ---------------------------------------------------------------------------
# [8p] 界面长局抽检：走 UI 回调连打 10 回合（覆盖短冒烟摸不到的后期状态）
# ---------------------------------------------------------------------------
$ulpCheck = Join-Path $ProjectRoot "tools\ui_long_play.gd"
if (-not (Test-Path $ulpCheck)) {
    Say-Info "还没有 tools/ui_long_play.gd，跳过"
} else {
    $ulpout = & $Godot --headless --path $ProjectRoot --script res://tools/ui_long_play.gd -- --turns 10 2>&1 | Out-String
    $ulpOk = ($ulpout -match "CHECKS=(\d+) FAILS=0") -and (-not ($ulpout -match "SCRIPT ERROR"))
    if (-not $ulpOk) {
        Say-Fail "tools/ui_long_play.gd 没过 —— 长局出现卡死 / 幽灵单位 / 状态越界"
        $m = [regex]::Match($ulpout, "\[FAIL\][^\r\n]+")
        if ($m.Success) { Say-Info ("第一条：" + $m.Value) }
    } else {
        $mc = [regex]::Match($ulpout, "CHECKS=(\d+)")
        Say-Ok ("界面长局抽检：%s 项（走 UI 回调连打 10 回合）" -f $mc.Groups[1].Value)
    }
}

# ---------------------------------------------------------------------------
# [8o] 界面：无目标指令卡能不能真的打出去（拖到桌面空白处松手）
# ---------------------------------------------------------------------------
$uoCheck = Join-Path $ProjectRoot "tools\ui_order_check.gd"
if (-not (Test-Path $uoCheck)) {
    Say-Info "还没有 tools/ui_order_check.gd，跳过"
} else {
    $uoout = & $Godot --headless --path $ProjectRoot --script res://tools/ui_order_check.gd 2>&1 | Out-String
    $uoOk = ($uoout -match "FAILS=0") -and (-not ($uoout -match "SCRIPT ERROR"))
    if (-not $uoOk) {
        Say-Fail "tools/ui_order_check.gd 没过 —— 无目标指令卡在界面上打不出去"
        $m = [regex]::Match($uoout, "\[FAIL\][^\r\n]+")
        if ($m.Success) { Say-Info ("第一条：" + $m.Value) }
    } else {
        Say-Ok "界面无目标指令卡抽检（拖到空白处松手能打出去 + 需要目标的反例）8 项"
    }
}

# ---------------------------------------------------------------------------
# [8n] 指令 / 场地全量审计：372 张指令 + 46 张场地逐张真打一遍
# ---------------------------------------------------------------------------
$oaCheck = Join-Path $ProjectRoot "tools\order_audit.gd"
if (-not (Test-Path $oaCheck)) {
    Say-Info "还没有 tools/order_audit.gd，跳过"
} else {
    $oaout = & $Godot --headless --path $ProjectRoot --script res://tools/order_audit.gd 2>&1 | Out-String
    $oaOk = ($oaout -match "CHECKS=(\d+) FAILS=0") -and (-not ($oaout -match "SCRIPT ERROR"))
    if (-not $oaOk) {
        Say-Fail "tools/order_audit.gd 没过 —— 有指令/场地卡打不出去或结算不对"
        $m = [regex]::Match($oaout, "· [^\r\n]+")
        if ($m.Success) { Say-Info ("第一条失败：" + $m.Value) }
    } else {
        $mc = [regex]::Match($oaout, "CHECKS=(\d+)")
        Say-Ok ("指令/场地全量审计：%s 项（520 张指令 + 46 张场地）" -f $mc.Groups[1].Value)
    }
}

# ---------------------------------------------------------------------------
# [8m] 界面路径：炮兵跨线等「玩家真的点得动」的抽检
# ---------------------------------------------------------------------------
$upCheck = Join-Path $ProjectRoot "tools\ui_unit_play_check.gd"
if (-not (Test-Path $upCheck)) {
    Say-Info "还没有 tools/ui_unit_play_check.gd，跳过"
} else {
    $upout = & $Godot --headless --path $ProjectRoot --script res://tools/ui_unit_play_check.gd 2>&1 | Out-String
    $upOk = ($upout -match "FAILS=0") -and (-not ($upout -match "SCRIPT ERROR"))
    if (-not $upOk) {
        Say-Fail "tools/ui_unit_play_check.gd 没过 —— 界面点不出单位的移动/攻击"
        $m = [regex]::Match($upout, "\[FAIL\][^\r\n]+")
        if ($m.Success) { Say-Info ("第一条：" + $m.Value) }
    } else {
        Say-Ok "界面单位操作抽检（炮兵跨线 / 步兵反例 / 空军越线）14 项"
    }
}

# ---------------------------------------------------------------------------
# [8l] 多 seed 对局 fuzz：长局状态卫生（幽灵单位 / NaN / 卡死 / 越界）
# ---------------------------------------------------------------------------
$fzCheck = Join-Path $ProjectRoot "tools\fuzz_check.gd"
if (-not (Test-Path $fzCheck)) {
    Say-Info "还没有 tools/fuzz_check.gd，跳过"
} else {
    $fzout = & $Godot --headless --path $ProjectRoot --script res://tools/fuzz_check.gd -- --games 12 2>&1 | Out-String
    $fzOk = ($fzout -match "FAILS=0") -and (-not ($fzout -match "SCRIPT ERROR"))
    if (-not $fzOk) {
        Say-Fail "tools/fuzz_check.gd 没过 —— 长局里有幽灵单位 / 坏数 / 卡死"
        $m = [regex]::Match($fzout, "seed\s+\d+\s+FAIL[^\r\n]*")
        if ($m.Success) { Say-Info ("第一条：" + $m.Value) }
    } else {
        Say-Ok "多 seed 对局 fuzz（12 局）全部干净"
    }
}

# ---------------------------------------------------------------------------
# [8k] 单位卡全量审计：172 张单位卡逐张真部署 / 开技能 / 攻击
# ---------------------------------------------------------------------------
$uaCheck = Join-Path $ProjectRoot "tools\unit_audit.gd"
if (-not (Test-Path $uaCheck)) {
    Say-Info "还没有 tools/unit_audit.gd，跳过"
} else {
    $uaout = & $Godot --headless --path $ProjectRoot --script res://tools/unit_audit.gd 2>&1 | Out-String
    $uaOk = ($uaout -match "CHECKS=(\d+) FAILS=0") -and (-not ($uaout -match "SCRIPT ERROR"))
    if (-not $uaOk) {
        Say-Fail "tools/unit_audit.gd 没过 —— 有单位卡的部署/技能/攻击跑不通"
        $m = [regex]::Match($uaout, "· [^\r\n]+")
        if ($m.Success) { Say-Info ("第一条失败：" + $m.Value) }
    } else {
        $mc = [regex]::Match($uaout, "CHECKS=(\d+)")
        Say-Ok ("单位卡全量审计：%s 项（172 张单位逐张部署/技能/攻击）" -f $mc.Groups[1].Value)
    }
}

$ncCheck = Join-Path $ProjectRoot "tools\nation_check.gd"
if (-not (Test-Path $ncCheck)) {
    Say-Info "还没有 tools/nation_check.gd，跳过"
} else {
    $ncout = & $Godot --headless --path $ProjectRoot --script res://tools/nation_check.gd 2>&1 | Out-String
    if ($ncout.Contains("PASS") -and (-not $ncout.Contains("[FAIL]")) -and (-not $ncout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($ncout, "CHECKS=(\d+) FAILS=(\d+)")
        Say-Ok ("七国流派框架 %s 项全通过（nations.json / 国情值 / 总部流派按键 / 烟幕·重嶂·辩护·封印·虚空调取·还魂诗）" -f $m.Groups[1].Value)
    } else {
        Say-Fail "tools/nation_check.gd 没过 —— 国情值或流派按键有问题"
        Show-Section
        Write-Host $ncout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/nation_check.gd"
    }
}

$sectionTitle = "[8i] 场地机制（每方 4 槽 / 持续回合到期清除）"
$fdCheck = Join-Path $ProjectRoot "tools\field_check.gd"
if (-not (Test-Path $fdCheck)) {
    Say-Info "还没有 tools/field_check.gd，跳过"
} else {
    $fdout = & $Godot --headless --path $ProjectRoot --script res://tools/field_check.gd 2>&1 | Out-String
    if ($fdout.Contains("PASS") -and (-not $fdout.Contains("[FAIL]")) -and (-not $fdout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($fdout, "CHECKS=(\d+) FAILS=(\d+)")
        Say-Ok "场地机制 10 项全通过（4 槽上限 / duration 到期清除 / snapshot 暴露 fields）"
    } else {
        Say-Fail "tools/field_check.gd 没过 —— 场地槽位或到期清除不对"
        Show-Section
        Write-Host $fdout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/field_check.gd"
    }
}

# ---------------------------------------------------------------- 8h. 单体特效不误伤
$sectionTitle = "[8h] 单体特效只打一个目标（重云部署打全体的回归）"
$tgCheck = Join-Path $ProjectRoot "tools\target_check.gd"
if (-not (Test-Path $tgCheck)) {
    Say-Info "还没有 tools/target_check.gd，跳过"
} else {
    $tgout = & $Godot --headless --path $ProjectRoot --script res://tools/target_check.gd 2>&1 | Out-String
    if ($tgout.Contains("PASS") -and (-not $tgout.Contains("[FAIL]")) -and (-not $tgout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($tgout, "共 (\d+) 项检查")
        $cnt = if ($m.Success) { $m.Groups[1].Value } else { "?" }
        Say-Ok ("单体特效 {0} 项全通过（部署/压制只作用 1 个目标）" -f $cnt)
    } else {
        Say-Fail "tools/target_check.gd 没过 —— 单体 scope 又退化成全体了"
        Show-Section
        Write-Host $tgout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/target_check.gd"
    }
}

# ---------------------------------------------------------------- 8i. 指令展示窗
$sectionTitle = "[8i] 指令展示窗（双方打出指令时左侧竖卡展示）"
$csCheck = Join-Path $ProjectRoot "tools\cast_check.gd"
if (-not (Test-Path $csCheck)) {
    Say-Info "还没有 tools/cast_check.gd，跳过"
} else {
    $csout = & $Godot --headless --path $ProjectRoot --script res://tools/cast_check.gd 2>&1 | Out-String
    if ($csout.Contains("PASS") -and (-not $csout.Contains("[FAIL]")) -and (-not $csout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($csout, "共 (\d+) 项检查")
        $cnt = if ($m.Success) { $m.Groups[1].Value } else { "?" }
        Say-Ok ("指令展示窗 {0} 项全通过（双方都会展示）" -f $cnt)
    } else {
        Say-Fail "tools/cast_check.gd 没过 —— 指令卡打出时没有在左侧展示"
        Show-Section
        Write-Host $csout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/cast_check.gd"
    }
}

# ---------------------------------------------------------------- 8c. 演出层
$sectionTitle = "[8c] 演出层（动画只是事后演出，关掉后数据一模一样）"
$fxSmoke = Join-Path $ProjectRoot "tools\fx_smoke.gd"
if (-not (Test-Path $fxSmoke)) {
    Say-Info "还没有 tools/fx_smoke.gd，跳过"
} else {
    $xout = & $Godot --headless --path $ProjectRoot --script res://tools/fx_smoke.gd 2>&1 | Out-String
    if ($xout.Contains("PASS") -and (-not $xout.Contains("[FAIL]")) -and (-not $xout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($xout, "共 (\d+) 项检查")
        $cnt = if ($m.Success) { $m.Groups[1].Value } else { "?" }
        Say-Ok ("演出层 {0} 项全通过（动画关闭时数据不变、不留节点）" -f $cnt)
    } else {
        Say-Fail "tools/fx_smoke.gd 没过 —— 动画可能在数据落地之前就开始播了"
        Show-Section
        Write-Host $xout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/fx_smoke.gd"
    }
}

# ---------------------------------------------------------------- 9. 分层边界
$sectionTitle = "[9] 分层边界（core 无界面代码 / UI 不裸读 Battle 字段）"
$boundaryBad = @()
$srcCore = Join-Path $ProjectRoot "src\core"
if (Test-Path $srcCore) {
    # core 里不许出现 Control / Node / Tween / Theme 这些界面类型
    foreach ($f in (Get-ChildItem $srcCore -Filter "*.gd" -Recurse -File)) {
        $n = 0
        foreach ($line in (Get-Content $f.FullName)) {
            $n++
            if ($line.TrimStart().StartsWith("#")) { continue }
            # 先剥掉字符串字面量再匹配：AI 策略名就叫 "control"，
            # 不剥的话 "control" 里的 Control 会被误判成界面类型（假红 13 条）。
            $code = $line -replace '"[^"]*"', '""' -replace "'[^']*'", "''"
            if ($code -match "\b(Control|Node2D|CanvasItem|Tween|Theme|SceneTree)\b") {
                $boundaryBad += ("src/core/{0}:{1} 出现界面类型（core 不许依赖界面）" -f $f.Name, $n)
            }
        }
    }
}
$srcUi = Join-Path $ProjectRoot "src\ui"
if (Test-Path $srcUi) {
    # UI 不许直接摸 Battle 的内部字段（只许调方法）。白名单：公开方法调用不算。
    $uiPrivateFields = @("\.cards\b", "\.deck\b", "\.enemy_deck\b", "\.energy\b", "\.enemy_energy\b",
                         "\.turn\b", "\.first_move\b", "\.opening_phase\b", "\.log\b", "\.board\b")
    foreach ($f in (Get-ChildItem $srcUi -Filter "*.gd" -Recurse -File)) {
        $n = 0
        foreach ($line in (Get-Content $f.FullName)) {
            $n++
            $t = $line.TrimStart()
            if ($t.StartsWith("#")) { continue }
            foreach ($pat in $uiPrivateFields) {
                if ($line -match ("\b(battle|b)" + $pat)) {
                    $boundaryBad += ("src/ui/{0}:{1} 裸读 Battle 内部字段（应改为调 core 的只读快照）" -f $f.Name, $n)
                    break
                }
            }
        }
    }
}
if ($boundaryBad.Count -eq 0) {
    Say-Ok "分层边界干净（core 无界面类型、UI 无 Battle 裸读）"
} else {
    foreach ($e in $boundaryBad) { Say-Fail $e }
    Say-Info "约定见 docs/architecture.md：依赖方向固定 UI → core → data，core 不许反向依赖"
}

# ---------------------------------------------------------------- 10. 工具自检
$sectionTitle = "[10] 工具自检 tools/test_card_lib.gd"
$libTest = Join-Path $ProjectRoot "tools\test_card_lib.gd"
if (-not (Test-Path $libTest)) {
    Say-Info "还没有 tools/test_card_lib.gd（M4 之前属正常），跳过"
} else {
    $lout = & $Godot --headless --path $ProjectRoot --script res://tools/test_card_lib.gd 2>&1 | Out-String
    if ($lout.Contains("PASS") -and (-not $lout.Contains("[FAIL]")) -and (-not $lout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($lout, "共 (\d+) 项检查")
        $cnt = if ($m.Success) { $m.Groups[1].Value } else { "?" }
        Say-Ok ("CardLib 读写/校验/行级手术 {0} 项全通过" -f $cnt)
    } else {
        Say-Fail "tools/test_card_lib.gd 没过 —— 图形工具的写回逻辑不可信"
        Show-Section
        Write-Host $lout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/test_card_lib.gd"
    }
}

# ---------------------------------------------------------------- 11. 图形工具端到端
$sectionTitle = "[11] 图形工具端到端（单位卡制作工具的界面自检）"
$makerScene = Join-Path $ProjectRoot "tools\unit_maker.tscn"
$cardsFile = Join-Path $ProjectRoot "data\tables\cards.json"
if (-not (Test-Path $makerScene)) {
    Say-Info "还没有 tools/unit_maker.tscn（M4 之前属正常），跳过"
} else {
    # 自检会读写真数据文件。判据是「跑完和跑之前字节一致」，
    # 不能拿 git status 判 —— 学员可能正准备提交自己用工具改出来的卡，那不是残留。
    $hashBefore = $null
    if (Test-Path $cardsFile) { $hashBefore = (Get-FileHash $cardsFile -Algorithm SHA256).Hash }

    $mout = & $Godot --path $ProjectRoot --headless tools/unit_maker.tscn -- --selftest 2>&1 | Out-String
    if ($mout.Contains("PASS") -and (-not $mout.Contains("[FAIL]")) -and (-not $mout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($mout, "共 (\d+) 项检查")
        $cnt = if ($m.Success) { $m.Groups[1].Value } else { "?" }
        Say-Ok ("界面自检（选卡/改字段/保存/新建/删除/还原）{0} 项全通过" -f $cnt)
    } else {
        Say-Fail "单位卡制作工具界面自检没过 —— 工具可能写坏 cards.json"
        Show-Section
        Write-Host $mout
        Say-Info "手动跑：& `$g --path . --headless tools/unit_maker.tscn -- --selftest"
    }

    $hashAfter = $null
    if (Test-Path $cardsFile) { $hashAfter = (Get-FileHash $cardsFile -Algorithm SHA256).Hash }
    if ($hashBefore -eq $hashAfter) {
        Say-Ok "自检跑完 cards.json 与跑之前逐字节一致（数据已还原）"
    } elseif ($hashBefore -eq $null -or $hashAfter -eq $null) {
        Say-Warn "cards.json 在自检前后有一侧不存在，无法比对"
    } else {
        Say-Fail "自检跑完 cards.json 与跑之前不一致 —— 工具没把数据还原干净"
        Say-Info "手工核对：git diff data/tables/cards.json；确认是自检残留后 git checkout -- 它"
    }
}

# ---------------------------------------------------------------- 12. 牌组构筑器端到端
$sectionTitle = "[12] 牌组构筑器端到端（tools/deck_builder.gd 的界面自检）"
$deckScene = Join-Path $ProjectRoot "tools\deck_builder.tscn"
$playerDeck = Join-Path $ProjectRoot "data\decks\player_deck.json"
if (-not (Test-Path $deckScene)) {
    Say-Info "还没有 tools/deck_builder.tscn，跳过"
} else {
    # 与 [11] 同样的判据：跑完与跑之前字节一致，而不是看 git status
    $dhBefore = $null
    if (Test-Path $playerDeck) { $dhBefore = (Get-FileHash $playerDeck -Algorithm SHA256).Hash }

    $dbout = & $Godot --path $ProjectRoot --headless tools/deck_builder.tscn -- --selftest 2>&1 | Out-String
    if ($dbout.Contains("PASS") -and (-not $dbout.Contains("[FAIL]")) -and (-not $dbout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($dbout, "共 (\d+) 项检查")
        $cnt = if ($m.Success) { $m.Groups[1].Value } else { "?" }
        Say-Ok ("牌组构筑器自检（载入/筛卡/加减/换总部/保存/还原）{0} 项全通过" -f $cnt)
    } else {
        Say-Fail "牌组构筑器自检没过 —— 工具可能写坏 player_deck.json"
        Show-Section
        Write-Host $dbout
        Say-Info "手动跑：& `$g --path . --headless tools/deck_builder.tscn -- --selftest"
    }

    $dhAfter = $null
    if (Test-Path $playerDeck) { $dhAfter = (Get-FileHash $playerDeck -Algorithm SHA256).Hash }
    if ($dhBefore -eq $dhAfter) {
        Say-Ok "自检跑完 player_deck.json 与跑之前逐字节一致（数据已还原）"
    } elseif ($dhBefore -eq $null -or $dhAfter -eq $null) {
        Say-Warn "player_deck.json 在自检前后有一侧不存在，无法比对"
    } else {
        Say-Fail "自检跑完 player_deck.json 与跑之前不一致 —— 工具没把数据还原干净"
        Say-Info "手工核对：git diff data/decks/player_deck.json；确认是自检残留后 git checkout -- 它"
    }
}

# ---------------------------------------------------------------- 13. CardView 回归
$sectionTitle = "[12] CardView 回归 tools/test_card_view.gd（多卡串色 / 卡图路径）"
$cvTest = Join-Path $ProjectRoot "tools\test_card_view.gd"
if (-not (Test-Path $cvTest)) {
    Say-Info "还没有 tools/test_card_view.gd，跳过"
} else {
    $cvout = & $Godot --headless --path $ProjectRoot --script res://tools/test_card_view.gd 2>&1 | Out-String
    if ($cvout.Contains("PASS") -and (-not $cvout.Contains("[FAIL]")) -and (-not $cvout.Contains("SCRIPT ERROR"))) {
        $m = [regex]::Match($cvout, "共 (\d+) 项检查")
        $cnt = if ($m.Success) { $m.Groups[1].Value } else { "?" }
        Say-Ok ("卡面组件回归（主题共享 stylebox / 多卡串色 / 卡图路径）{0} 项全通过" -f $cnt)
    } else {
        Say-Fail "tools/test_card_view.gd 没过 —— 同屏多张卡可能会互相串色"
        Show-Section
        Write-Host $cvout
        Say-Info "手动跑：& `$g --headless --path . --script res://tools/test_card_view.gd"
    }
}
# ---------------------------------------------------------------- 13. 补全：此前只在手工跑的 headless check（第二十九轮）
# 这些脚本都是 extends SceneTree、headless 可跑：退出码 0 = 通过，再核对输出汇总行
# （FAILS=0 / PLAY SMOKE PASS / LORE=P0:0 P1:0），并拒收 SCRIPT ERROR。
# 新增前逐个实测过：不写玩家存档（story_flow_check 只用 user:// 临时文件且跑完自删），
# 每项约 1–15 秒。判据以「退出码 + 汇总行」为准，不只认 PASS 字样。
function Invoke-ExtraCheck {
    param([string]$Script, [string]$Label, [string]$Expect = "FAILS=0")
    $script:sectionTitle = ("[补] " + $Label + " — tools/" + $Script + ".gd")
    $p = Join-Path $ProjectRoot ("tools\" + $Script + ".gd")
    if (-not (Test-Path $p)) { Say-Info ("还没有 tools/{0}.gd，跳过" -f $Script); return }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $o = & $Godot --headless --path $ProjectRoot --script ("res://tools/" + $Script + ".gd") 2>&1 | Out-String
    $code = $LASTEXITCODE
    $sw.Stop()
    $ok = ($code -eq 0) -and ($o -match $Expect) -and (-not ($o -match "SCRIPT ERROR"))
    $secs = [math]::Round($sw.Elapsed.TotalSeconds, 1)
    if ($ok) {
        $mc = [regex]::Match($o, "CHECKS=(\d+)|共 (\d+) 项检查")
        $cnt = ""
        if ($mc.Success) { $cnt = if ($mc.Groups[1].Success) { $mc.Groups[1].Value } else { $mc.Groups[2].Value } }
        if ($cnt -ne "") { Say-Ok ("{0}（{1} 项，{2}s）" -f $Label, $cnt, $secs) }
        else { Say-Ok ("{0}（{1}s）" -f $Label, $secs) }
    } else {
        Say-Fail ("tools/{0}.gd 没过 —— {1}（退出码 {2}）" -f $Script, $Label, $code)
        Show-Section
        Write-Host $o
        Say-Info ("手动跑：& `$g --headless --path . --script res://tools/{0}.gd" -f $Script)
    }
}

Invoke-ExtraCheck "check_ai_agent_path" "AI 出牌路径（Agent 可走路径逐项断言）"
Invoke-ExtraCheck "attack_parity_check" "攻击判据一致性（core 与 UI 判据不漂移）"
Invoke-ExtraCheck "damage_check" "伤害数值链（主伤害+反应附加−减伤−护盾）"
Invoke-ExtraCheck "bounce_check" "逼退规则（用户定稿的两条）"
Invoke-ExtraCheck "enter_front_check" "进场/进前线触发条件"
Invoke-ExtraCheck "hq_skill_reach_check" "总部技能可达性（所有总部技能都能放出来）"
Invoke-ExtraCheck "skill_activation_check" "主动技能释放链路（active_skills_of 字段完整）"
Invoke-ExtraCheck "skill_reach_check" "单位主动技能可达性（有主动技能的单位都能放）"
Invoke-ExtraCheck "reaction_tier_check" "星烁/月耀反应档位"
Invoke-ExtraCheck "novel_effects_check" "新机制特效（实际结算与卡面一致）"
Invoke-ExtraCheck "effect_dispatch_check" "特效分发（效果按类型落到正确处理器）"
Invoke-ExtraCheck "verdict_check" "攻击结果判定"
Invoke-ExtraCheck "p0_cards_check" "P0 卡牌修复回归"
Invoke-ExtraCheck "p0_data_check" "P0 数据修复（卡面写的 = 实际结算的）"
Invoke-ExtraCheck "lore_check" "卡面文案/数值核对（827 张；P0/P1 为 0，P2 仅建议）" "LORE=P0:0 P1:0"
Invoke-ExtraCheck "deploy_target_check" "指向性部署（先上场→延迟→点目标结算）"
Invoke-ExtraCheck "dragdrop_check" "真实拖拽链路（按下→拖动→松手）"
Invoke-ExtraCheck "order_check" "指令卡规则"
Invoke-ExtraCheck "preview_clear_check" "预览清理（多个预览一次清干净）"
Invoke-ExtraCheck "playthrough_check" "整条对局链路无断点"
Invoke-ExtraCheck "play_smoke" "整局对战冒烟" "PLAY SMOKE PASS"
Invoke-ExtraCheck "perf_check" "性能基线（_refresh/snapshot 次数与帧时间）"
Invoke-ExtraCheck "pvp_check" "PvP 接口（两个 PlayerAgent 打完一整局）"
Invoke-ExtraCheck "pvp_lan_check" "局域网 PvP（真跑 ENet 端到端）"
Invoke-ExtraCheck "story_flow_check" "剧情模式端到端（临时进度文件，跑完自删）"
Invoke-ExtraCheck "tutorial_flow_check" "玩法教学端到端（菜单→教学关→面板推进→通关落盘）"
Invoke-ExtraCheck "audio_check" "音效系统（音量夹取/静音/缓存/去重）"
Invoke-ExtraCheck "fx_asset_check" "特效素材接口（manifest 与资源文件一致）"
Invoke-ExtraCheck "fx_probe_attack" "攻击特效（打击感 + 播完自动回收）"
Invoke-ExtraCheck "anim_geom_check" "演出几何（部署/攻击/指令 AOE 落点与包围盒）"
Invoke-ExtraCheck "lane_full_check" "战线满员/槽位边界"
Invoke-ExtraCheck "ui_key_check" "UI 文本键（157 个键都在 ui_text.json）"
Invoke-ExtraCheck "ui_deploy_target_check" "界面指向性部署（真实 _play→等待→点目标）"
Invoke-ExtraCheck "ui_skill_click_check" "界面主动技能点击（每个技能都能选到）"
Invoke-ExtraCheck "ai_profile_check" "流派 AI（五种 profile 行为可分辨、阶段契约）"

# ---------------------------------------------------------------- 结论
Write-Host ("------------------------------")
if ($fails -eq 0) {
    Write-Host ("[详细自检] PASS（{0} 项通过、{1} 条提醒）" -f $oks, $warns) -ForegroundColor Green
    exit 0
}
Write-Host ("[详细自检] FAIL（{0} 条失败、{1} 条提醒）" -f $fails, $warns) -ForegroundColor Red
exit 1
