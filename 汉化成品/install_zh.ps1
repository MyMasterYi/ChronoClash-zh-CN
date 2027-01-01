# -*- coding: utf-8 -*-
# ChronoClash 0.1.5 中文补丁一键部署（PowerShell 5.1，无需 Python）
# 汉化涉及三个文件：
#   SoloStone.Plugin.dll    界面文案
#   SabberStoneCore.dll     卡牌库（卡名等）
#   SoloStone.exe           启动器本体（位于 %LOCALAPPDATA%\ChronoClash\app\）
#   index.html/install.html 启动器页面（launcher\ 与 app\media\launcher\ 两处）
# 流程：备份现有文件 -> 替换 -> 调用 sync_hash.ps1 同步启动器校验哈希 ->
# 清除下载标记（Zone.Identifier），避免无签名 exe 被 SmartScreen 拦截。
# 使用前请先退出 ChronoClash 启动器和炉石客户端（SoloStone 启动器也请一并关闭）。
# 反馈 / 交流群：QQ 群 696678494

param(
    [switch]$Restore,               # 还原为官方原版 DLL（从启动器 payload 取回），并同步哈希
    [switch]$DryRun                 # 只显示将要执行的操作，不写入
)

$ErrorActionPreference = "Stop"
Write-Host "反馈 / 交流群：QQ 群 696678494"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = $here  # 发布包：DLL 与脚本同目录

$files = @(
    @{ Src = (Join-Path $repo "SoloStone.Plugin.dll");    Rel = "BepInEx\plugins\SoloStone.Plugin.dll";    Key = "plugin" },
    @{ Src = (Join-Path $repo "SabberStoneCore.dll");     Rel = "BepInEx\plugins\SabberStoneCore.dll";     Key = "SabberStoneCore" }
)

# 还原来源：启动器安装时自带的原版 DLL（payload 目录），而不是游戏目录里
# 可能被反复覆盖过的 .bak —— 备份文件本身也可能已经是中文 DLL。
$officialHash = @{
    plugin          = "B62DFFF0C11BC2DD0C28CE21C7CFED985E5B457C5E1F8EC5EAEE293D9D7957E7"
    SabberStoneCore = "AE6EFEFE09D1C917590F1474439716EFCB4C9755858F30EE1EEDCCA90D33D11E"
}

$zhPluginHash = "84CA3F696BAD9112A5A4E94DC80397AD8C6D23DDD2363F27C0C5E72A23C85461"
$zhCoreHash = "9C32397F0C4F66BA7D9599D41060200598F5B01545D39B67FC8FDEF1F6F39F9D"
$zhHash = @{ plugin = $zhPluginHash; SabberStoneCore = $zhCoreHash }

# 允许直接升级的旧中文版哈希（汉化 v1.0.0 / 适配 0.1.4，以及 v1.0.1 内部测试包 0105/0113；先在启动器更新到 0.1.5 再装本包）。
$allowedOldPluginHashes = @("019F1B8996A74ADA24A11B79F67A50FDFAC8831D8189E57ABFA9172F431828BF", "264A1AC098BB7C68381A53C27C7E4A4202B9F664C53A42F3B6DF2EC29493DBBD", "729BD22D0F105F8A3D4EE18E7187684D047E5EFFB4C7A9F8F4EE404A84E82BCC", "3E570C77A465375B32C9C6878D9E354985E91AC707E2B542443A777D66D061CD")
$allowedOldCoreHashes = @("12FB744FA2BE3F60A12E18D6EAC5684442FEBDF2B04AD0D30A08B3A27F6A3640", "090978F02556C81EBE63AE5053E4A9267EC22EFCCC1CB40FCDA47D67595C85E5")

# 启动器汉化：替换 %LOCALAPPDATA%\ChronoClash\app\SoloStone.exe（payload 校验清单不含它本身）。
# 哈希不认识时只警告跳过，不中断 DLL 汉化；还原时从安装时备份的官方 exe 恢复。
$launcherOfficialHash = "8E9F52270A61197B87115DFBD2F3E4C82AFE81913168B01B7E59044AE106C86B"
$launcherZhHash = "F5D8B6B992EF55F1F80CB435B90D684DBFC906918AD885CCB65A81F33466B065"
$launcherPrevZhHashes = @("D01E5755A78420FB685A366CD11AE88FA8C4F978E29FA3A7D2A84E8130EBC8B8", "4BB441DA5DDA7018D20B7E6125C7E500EFB83A52CADD0F249144D241D6CF634F")

# 备份清理：同目录同前缀的 .bak.* 只保留最近 3 份（只删本脚本生成的模式）
function Limit-Backups {
    param([string]$FilePath)
    $dir = Split-Path -Parent $FilePath
    $leaf = Split-Path -Leaf $FilePath
    if (-not (Test-Path -LiteralPath $dir)) { return }
    $old = Get-ChildItem -LiteralPath $dir -Filter "$leaf.bak.*" -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -Skip 3
    foreach ($f in $old) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
}

# 清除「来自互联网」下载标记（Zone.Identifier ADS）：补丁包从网上下载，
# 替换进去的无签名 exe/DLL 若带着标记，首次启动会被 Defender SmartScreen
# 拦截（「Windows 已保护你的电脑」）。失败不阻断安装，仅提示手动放行。
function Clear-DownloadMark {
    param([string[]]$Paths)
    foreach ($path in $Paths) {
        if (-not $path -or -not (Test-Path -LiteralPath $path)) { continue }
        try {
            Unblock-File -LiteralPath $path -ErrorAction Stop
        } catch {
            Write-Host "提示：未能清除 $path 的下载标记；若启动时被 SmartScreen 拦截，点「更多信息 -> 仍要运行」即可。" -ForegroundColor Yellow
        }
    }
}

function Install-Launcher {
    param([string]$Stamp)
    $dst = Join-Path $env:LOCALAPPDATA "ChronoClash\app\SoloStone.exe"
    $src = Join-Path $repo "SoloStone.exe"
    if (-not (Test-Path -LiteralPath $src)) { Write-Host "补丁包里没有启动器汉化文件，跳过启动器汉化。" -ForegroundColor Yellow; return $null }
    if (-not (Test-Path -LiteralPath $dst)) { Write-Host "找不到启动器 $dst，跳过启动器汉化。" -ForegroundColor Yellow; return $null }
    $newHash = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash.ToUpper()
    if ($newHash -ne $launcherZhHash) { Write-Host "补丁包里的启动器哈希与预期不一致，跳过启动器汉化。" -ForegroundColor Yellow; return $null }
    $oldHash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToUpper()
    if ($oldHash -eq $launcherZhHash) { Write-Host "启动器已是中文版，跳过替换。"; if (-not $DryRun) { Clear-DownloadMark -Paths @($dst) }; return $null }
    if (($oldHash -ne $launcherOfficialHash) -and ($launcherPrevZhHashes -notcontains $oldHash)) {
        Write-Host "当前启动器不是 ChronoClash 0.1.5 官方版（哈希 $oldHash），跳过启动器汉化以免装错版本。" -ForegroundColor Yellow
        return $null
    }
    if ($DryRun) { Write-Host "[--DryRun] 将汉化启动器: $dst"; return $null }
    $sourceName = if ($oldHash -eq $launcherOfficialHash) { "官方原版" } else { "旧中文版" }
    Copy-Item -LiteralPath $dst -Destination "$dst.bak.$Stamp"
    Copy-Item -LiteralPath $src -Destination $dst -Force
    Clear-DownloadMark -Paths @($dst)
    Write-Host "启动器已汉化（$sourceName 备份为 SoloStone.exe.bak.$Stamp）。"
    Limit-Backups -FilePath $dst
    return [pscustomobject]@{ Dst = $dst; Backup = "$dst.bak.$Stamp" }
}

function Restore-Launcher {
    param([string]$Stamp)
    $dst = Join-Path $env:LOCALAPPDATA "ChronoClash\app\SoloStone.exe"
    if (-not (Test-Path -LiteralPath $dst)) { return }
    $curHash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToUpper()
    if ($curHash -eq $launcherOfficialHash) { Write-Host "启动器已是官方原版，跳过替换。"; if (-not $DryRun) { Clear-DownloadMark -Paths @($dst) }; return }
    if (($curHash -ne $launcherZhHash) -and ($launcherPrevZhHashes -notcontains $curHash)) {
        Write-Host "当前启动器既不是官方原版也不是本中文版，跳过启动器还原。" -ForegroundColor Yellow
        return
    }
    $bak = Get-ChildItem -LiteralPath (Split-Path -Parent $dst) -Filter "SoloStone.exe.bak.*" -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Where-Object { (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToUpper() -eq $launcherOfficialHash } |
        Select-Object -First 1
    if (-not $bak) {
        Write-Host "找不到官方启动器备份，无法还原启动器；重装 ChronoClash 0.1.5 可恢复英文启动器。" -ForegroundColor Yellow
        return
    }
    if ($DryRun) { Write-Host "[--DryRun] 将还原启动器: $($bak.FullName) -> $dst"; return }
    Copy-Item -LiteralPath $dst -Destination "$dst.bak.zh.$Stamp"
    Copy-Item -LiteralPath $bak.FullName -Destination $dst -Force
    Clear-DownloadMark -Paths @($dst)
    Write-Host "启动器已还原为官方原版。"
    Limit-Backups -FilePath $dst
    return [pscustomobject]@{ Dst = $dst; Backup = "$dst.bak.zh.$Stamp" }
}


# 启动器页面汉化：index.html / install.html 在 launcher\ 与 app\media\launcher\
# 两处各一份（启动器优先读后者），两处都替换，避免更新或后备启动时回到英文。
# 页面不在 payload 校验清单内，无需同步哈希。还原从安装时备份的官方页面恢复。
$htmlOfficialHash = @{
    "index.html"   = "9C005C7738039993EF5A73F2054CEAF18BC35402961A3816E84FE54AA0A0C813"
    "install.html" = "4DB39B68 A20AF893 078E55BB A8FBE910 D7283BCB DD2A75DF EFE671BB FA50E75D" -replace " ",""
}
$htmlZhHash = @{
    "index.html"   = "F81161C2C509B496DBE04683A641A2B5144FB5BF94AACB06D187172317023632"
    "install.html" = "5511B567B071E7294C52D41B49BEE94411AD927E21D62E4A41209A5DA955201A"
}
# 允许直接升级/还原的旧中文版页面哈希（汉化 v1.0.0 的 index.html）。
$htmlPrevZhHash = @{
    "index.html"   = @("DDAD236B3EB78BA22F511C6A6D4142166F7F69B35DCCD8312B32F327767EB0C0")
    "install.html" = @()
}

function Get-HtmlTargets {
    param([string]$Name)
    $root = Join-Path $env:LOCALAPPDATA "ChronoClash"
    return @((Join-Path $root "launcher\$Name"), (Join-Path $root "app\media\launcher\$Name"))
}

function Install-Html {
    param([string]$Stamp)
    $swaps = @()
    foreach ($name in @("index.html", "install.html")) {
        $src = Join-Path $repo $name
        if (-not (Test-Path -LiteralPath $src)) { Write-Host "补丁包里没有 $name，跳过该页面汉化。" -ForegroundColor Yellow; continue }
        $newHash = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash.ToUpper()
        if ($newHash -ne $htmlZhHash[$name]) { Write-Host "补丁包里的 $name 哈希与预期不一致，跳过该页面汉化。" -ForegroundColor Yellow; continue }
        foreach ($dst in (Get-HtmlTargets -Name $name)) {
            if (-not (Test-Path -LiteralPath $dst)) { continue }
            $oldHash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToUpper()
            if ($oldHash -eq $htmlZhHash[$name]) { Write-Host "页面 $dst 已是中文版，跳过。"; continue }
            if (($oldHash -ne $htmlOfficialHash[$name]) -and ($htmlPrevZhHash[$name] -notcontains $oldHash)) {
                Write-Host "页面 $dst 不是 0.1.5 官方版也不是旧中文版（哈希 $oldHash），跳过以免装错版本。" -ForegroundColor Yellow
                continue
            }
            if ($DryRun) { Write-Host "[--DryRun] 将汉化页面: $dst"; continue }
            Copy-Item -LiteralPath $dst -Destination "$dst.bak.$Stamp"
            Copy-Item -LiteralPath $src -Destination $dst -Force
            Clear-DownloadMark -Paths @($dst)
            Write-Host "页面已汉化: $dst（原页面备份为 $name.bak.$Stamp）。"
            Limit-Backups -FilePath $dst
            $swaps += [pscustomobject]@{ Dst = $dst; Backup = "$dst.bak.$Stamp" }
        }
    }
    return $swaps
}

function Restore-Html {
    param([string]$Stamp)
    $swaps = @()
    foreach ($name in @("index.html", "install.html")) {
        foreach ($dst in (Get-HtmlTargets -Name $name)) {
            if (-not (Test-Path -LiteralPath $dst)) { continue }
            $curHash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToUpper()
            if ($curHash -eq $htmlOfficialHash[$name]) { Write-Host "页面 $dst 已是官方原版，跳过。"; continue }
            if (($curHash -ne $htmlZhHash[$name]) -and ($htmlPrevZhHash[$name] -notcontains $curHash)) {
                Write-Host "页面 $dst 既不是官方原版也不是本中文版，跳过还原。" -ForegroundColor Yellow
                continue
            }
            $bak = Get-ChildItem -LiteralPath (Split-Path -Parent $dst) -Filter "$name.bak.*" -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTime -Descending |
                Where-Object { (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToUpper() -eq $htmlOfficialHash[$name] } |
                Select-Object -First 1
            if (-not $bak) {
                Write-Host "找不到官方页面备份，无法还原 $dst；重装 ChronoClash 0.1.5 可恢复英文页面。" -ForegroundColor Yellow
                continue
            }
            if ($DryRun) { Write-Host "[--DryRun] 将还原页面: $($bak.FullName) -> $dst"; continue }
            Copy-Item -LiteralPath $dst -Destination "$dst.bak.zh.$Stamp"
            Copy-Item -LiteralPath $bak.FullName -Destination $dst -Force
            Clear-DownloadMark -Paths @($dst)
            Write-Host "页面已还原为官方原版: $dst。"
            Limit-Backups -FilePath $dst
            $swaps += [pscustomobject]@{ Dst = $dst; Backup = "$dst.bak.zh.$Stamp" }
        }
    }
    return $swaps
}

function Get-WatermarkMarker {
    param([string]$ClientPath)
    return (Join-Path $ClientPath "BepInEx\config\solostone-hide-watermark.txt")
}

# 写入前询问（非交互宿主 Read-Host 会抛错，捕获后默认保持不变）
function Ask-Watermark {
    param([string]$ClientPath)
    $marker = Get-WatermarkMarker -ClientPath $ClientPath
    $hidden = Test-Path -LiteralPath $marker
    $state = if ($hidden) { "当前：隐藏" } else { "当前：显示" }
    Write-Host ""
    try {
        $ans = Read-Host "作者水印 SoloStone Offline Mod（$state）。输入 y 隐藏，n 显示，直接回车保持不变"
    } catch {
        Write-Host "非交互环境，跳过水印询问（保持不变，$state）。"
        return "keep"
    }
    if ($ans -eq "y" -or $ans -eq "Y") { return "hide" }
    if ($ans -eq "n" -or $ans -eq "N") { return "show" }
    return "keep"
}

function Apply-Watermark {
    param([string]$ClientPath, [string]$Choice)
    $cfgDir = Join-Path $ClientPath "BepInEx\config"
    $marker = Get-WatermarkMarker -ClientPath $ClientPath
    if ($Choice -eq "hide") {
        if (-not (Test-Path -LiteralPath $cfgDir)) { New-Item -ItemType Directory -Path $cfgDir | Out-Null }
        Set-Content -LiteralPath $marker -Value "hide" -Encoding ASCII
        Write-Host "水印已设为隐藏（删除 $marker 可恢复显示）。"
    } elseif ($Choice -eq "show") {
        if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker -Force }
        Write-Host "水印已设为显示。"
    } else {
        $state = if (Test-Path -LiteralPath $marker) { "隐藏" } else { "显示" }
        Write-Host "水印设置保持不变（$state）。"
    }
}

function Assert-NotRunning {
    $running = Get-Process -Name "Hearthstone","SoloStone" -ErrorAction SilentlyContinue
    if ($running) {
        throw "检测到游戏/启动器仍在运行，请先完全退出 ChronoClash / SoloStone 启动器和炉石客户端再操作。"
    }
}

function Restore-Official {
    $local = $env:LOCALAPPDATA
    if (-not $local) { throw "找不到 %LOCALAPPDATA%" }
    $payload = Join-Path $local "ChronoClash\app\payload\BepInEx\plugins"
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $plan = @()

    Write-Host "还原来源: $payload" -ForegroundColor Cyan
    foreach ($f in $files) {
        $src = Join-Path $payload (Split-Path -Leaf $f.Rel)
        if (-not (Test-Path -LiteralPath $src)) { throw "启动器 payload 缺少原版文件: $src" }
        $hash = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash.ToUpper()
        $expect = $officialHash[$f.Key]
        if ($hash -ne $expect) {
            throw "payload 里的 $($f.Key) 哈希不是官方 ChronoClash 0.1.5 原版（$hash），拒绝还原。请重新安装 ChronoClash 0.1.5 后再试。"
        }
        $dst = Join-Path $clientPath $f.Rel
        if (-not (Test-Path -LiteralPath $dst)) { throw "游戏目录下找不到: $dst" }
        $plan += [pscustomobject]@{
            Key = $f.Key
            Src = $src
            Dst = $dst
            Hash = $hash
            Backup = "$dst.bak.zh.$stamp"
        }
    }

    foreach ($p in $plan) {
        Write-Host "$($p.Key):"
        Write-Host "   原版 : $($p.Src)"
        Write-Host "   哈希 : $($p.Hash)"
        Write-Host "   目标 : $($p.Dst)"
        Write-Host "   备份 : $($p.Backup)  (当前中文 DLL)"
    }

    Assert-NotRunning
    $marker = Get-WatermarkMarker -ClientPath $clientPath
    if ($DryRun) {
        Write-Host ""
        Write-Host "[--DryRun] 将还原启动器（若为中文版）: $(Join-Path $env:LOCALAPPDATA 'ChronoClash\app\SoloStone.exe')"
        Write-Host "[--DryRun] 将还原启动器页面 index.html / install.html（两处）"
        if (Test-Path -LiteralPath $marker) { Write-Host "[--DryRun] 将删除水印标记文件: $marker" }
        Write-Host "[--DryRun] 仅显示，未修改任何文件。"
        return
    }

    $launcherSwap = $null
    $htmlSwaps = @()
    try {
        Write-Host ""
        Write-Host "1/3 备份当前中文 DLL ..."
        foreach ($p in $plan) { Copy-Item -LiteralPath $p.Dst -Destination $p.Backup }
        Write-Host "2/3 还原官方原版 DLL ..."
        foreach ($p in $plan) { Copy-Item -LiteralPath $p.Src -Destination $p.Dst -Force }
        Clear-DownloadMark -Paths @($plan | ForEach-Object { $_.Dst })
        Write-Host "3/3 同步哈希 ..."
        & (Join-Path $here "sync_hash.ps1")
        $launcherSwap = Restore-Launcher -Stamp $stamp
        $htmlSwaps = Restore-Html -Stamp $stamp
        if (Test-Path -LiteralPath $marker) {
            Remove-Item -LiteralPath $marker -Force
            Write-Host "已删除水印标记文件（还原后水印设置一并清除）。"
        }
    } catch {
        Write-Host "还原失败，正在回滚到还原前状态 ..." -ForegroundColor Yellow
        foreach ($p in $plan) {
            if (Test-Path -LiteralPath $p.Backup) { Copy-Item -LiteralPath $p.Backup -Destination $p.Dst -Force }
        }
        if ($launcherSwap -and (Test-Path -LiteralPath $launcherSwap.Backup)) {
            Copy-Item -LiteralPath $launcherSwap.Backup -Destination $launcherSwap.Dst -Force
        }
        foreach ($hs in $htmlSwaps) {
            if (Test-Path -LiteralPath $hs.Backup) { Copy-Item -LiteralPath $hs.Backup -Destination $hs.Dst -Force }
        }
        Clear-DownloadMark -Paths (@($plan | ForEach-Object { $_.Dst }) + @($(if ($launcherSwap) { $launcherSwap.Dst })))
        try { & (Join-Path $here "sync_hash.ps1") } catch { Write-Host "回滚后哈希同步失败，请重跑一键汉化.bat。" -ForegroundColor Yellow }
        throw "还原失败已回滚（文件恢复为操作前状态，可重跑一键汉化.bat）：$_"
    }
    foreach ($p in $plan) { Limit-Backups -FilePath $p.Dst }

    $after = (Get-Content -LiteralPath $installJson -Raw -Encoding UTF8 | ConvertFrom-Json).payload
    $mismatch = @()
    foreach ($p in $plan) {
        $actual = if ($p.Key -eq "plugin") { $after.pluginSha256 } else { $after.files."BepInEx/plugins/SabberStoneCore.dll" }
        if (-not $actual -or $actual.ToUpper() -ne $p.Hash) {
            $mismatch += "$($p.Key): install.json 是 $actual，期望 $($p.Hash)"
        } else {
            Write-Host "   $($p.Key) 已还原，哈希: $actual"
        }
    }
    if ($mismatch.Count -gt 0) {
        throw ("还原后哈希校验失败：" + ($mismatch -join "；"))
    }
    Write-Host ""
    Write-Host "完成。已还原为 ChronoClash 0.1.5 官方原版（英文界面）。" -ForegroundColor Green
    Write-Host "中文 DLL 已备份为 .bak.zh.$stamp；想装回中文，双击一键汉化.bat 选 1 即可。"
}

function Get-InstallInfo {
    $local = $env:LOCALAPPDATA
    if (-not $local) { throw "找不到 %LOCALAPPDATA%" }
    $inst = Join-Path $local "ChronoClash\install.json"
    if (-not (Test-Path -LiteralPath $inst)) { throw "找不到 $inst，请先安装 ChronoClash 0.1.5" }
    $data = Get-Content -LiteralPath $inst -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $data.clientPath) { throw "install.json 里没有 clientPath 字段" }
    if ($data.releaseVersion -and $data.releaseVersion -ne "0.1.5") {
        if ($data.releaseVersion -eq "0.1.4") {
            throw "当前 ChronoClash 还是 0.1.4，本汉化适配 0.1.5。请先打开 ChronoClash 启动器点 UPDATE 更新到 0.1.5，再运行本汉化（更新会覆盖旧汉化，属正常现象）。"
        }
        throw "当前 ChronoClash 版本是 $($data.releaseVersion)，本汉化只适配 0.1.5，已中止以免装错版本。若已更新到更高版本，请等待对应版本汉化。"
    }
    return @($inst, $data.clientPath)
}

try {
    $info = Get-InstallInfo
    $installJson = $info[0]
    $clientPath = $info[1]

    if ($Restore) {
        Restore-Official
        exit 0
    }

    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $plan = @()
    foreach ($f in $files) {
        if (-not (Test-Path -LiteralPath $f.Src)) { throw "找不到中文文件: $($f.Src)" }
        $dst = Join-Path $clientPath $f.Rel
        if (-not (Test-Path -LiteralPath $dst)) { throw "游戏目录下找不到: $dst" }
        $plan += [pscustomobject]@{
            Key     = $f.Key
            Src     = $f.Src
            Dst     = $dst
            Backup  = "$dst.bak.$stamp"
            NewHash = (Get-FileHash -LiteralPath $f.Src -Algorithm SHA256).Hash.ToUpper()
            OldHash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToUpper()
        }
    }

    foreach ($p in $plan) {
        $allowedOld = if ($p.Key -eq "plugin") { $allowedOldPluginHashes } else { $allowedOldCoreHashes }
        if ($p.OldHash -ne $officialHash[$p.Key] -and $p.OldHash -ne $zhHash[$p.Key] -and ($allowedOld -notcontains $p.OldHash)) {
            throw "当前 $($p.Key) 不是 ChronoClash 0.1.5 官方版也不是本中文版（哈希 $($p.OldHash)）。本补丁只适配 ChronoClash 0.1.5，已中止以免装错版本。请先在启动器点 UPDATE 把 ChronoClash 更新到 0.1.5 再运行；若已更新到更高版本，请等待对应版本汉化。"
        }
        if ($p.NewHash -ne $zhHash[$p.Key]) {
            throw "补丁包里的 $($p.Key) 哈希与预期中文版不一致（$($p.NewHash)），文件可能损坏，已中止。"
        }
    }

    foreach ($p in $plan) {
        Write-Host "$($p.Key):"
        Write-Host "   源   : $($p.Src)"
        Write-Host "   新哈希: $($p.NewHash)"
        Write-Host "   目标 : $($p.Dst)"
        Write-Host "   当前 : $($p.OldHash)"
        Write-Host "   备份 : $($p.Backup)"
    }

    Assert-NotRunning

    if ($DryRun) {
        Write-Host ""
        Write-Host "[--DryRun] 将汉化启动器（若为官方版或旧中文版）: $(Join-Path $env:LOCALAPPDATA 'ChronoClash\app\SoloStone.exe')"
        Write-Host "[--DryRun] 将汉化启动器页面 index.html / install.html（launcher 与 app\media\launcher 两处）"
        Write-Host "[--DryRun] 将询问作者水印显示/隐藏（标记文件: $(Get-WatermarkMarker -ClientPath $clientPath)）"
        Write-Host "[--DryRun] 仅显示，未修改任何文件。"
        exit 0
    }

    # 水印先问好，写入段不再有交互
    $watermarkChoice = Ask-Watermark -ClientPath $clientPath

    $launcherSwap = $null
    $htmlSwaps = @()
    try {
        Write-Host ""
        Write-Host "1/3 备份原文件 ..."
        foreach ($p in $plan) { Copy-Item -LiteralPath $p.Dst -Destination $p.Backup }
        Write-Host "2/3 替换为中文文件 ..."
        foreach ($p in $plan) { Copy-Item -LiteralPath $p.Src -Destination $p.Dst -Force }
        Clear-DownloadMark -Paths @($plan | ForEach-Object { $_.Dst })
        Write-Host "3/3 同步哈希 ..."
        & (Join-Path $here "sync_hash.ps1")
        $launcherSwap = Install-Launcher -Stamp $stamp
        $htmlSwaps = Install-Html -Stamp $stamp
        Apply-Watermark -ClientPath $clientPath -Choice $watermarkChoice
    } catch {
        Write-Host "安装失败，正在回滚到安装前状态 ..." -ForegroundColor Yellow
        foreach ($p in $plan) {
            if (Test-Path -LiteralPath $p.Backup) { Copy-Item -LiteralPath $p.Backup -Destination $p.Dst -Force }
        }
        if ($launcherSwap -and (Test-Path -LiteralPath $launcherSwap.Backup)) {
            Copy-Item -LiteralPath $launcherSwap.Backup -Destination $launcherSwap.Dst -Force
        }
        foreach ($hs in $htmlSwaps) {
            if (Test-Path -LiteralPath $hs.Backup) { Copy-Item -LiteralPath $hs.Backup -Destination $hs.Dst -Force }
        }
        Clear-DownloadMark -Paths (@($plan | ForEach-Object { $_.Dst }) + @($(if ($launcherSwap) { $launcherSwap.Dst })))
        try { & (Join-Path $here "sync_hash.ps1") } catch { Write-Host "回滚后哈希同步失败，请重跑一键汉化.bat。" -ForegroundColor Yellow }
        throw "安装失败已回滚（文件恢复为操作前状态，可重跑一键汉化.bat）：$_"
    }
    foreach ($p in $plan) { Limit-Backups -FilePath $p.Dst }

    $after = (Get-Content -LiteralPath $installJson -Raw -Encoding UTF8 | ConvertFrom-Json).payload
    $mismatch = @()
    foreach ($p in $plan) {
        $expect = $p.NewHash
        $actual = if ($p.Key -eq "plugin") { $after.pluginSha256 } else { $after.files."BepInEx/plugins/SabberStoneCore.dll" }
        if (-not $actual -or $actual.ToUpper() -ne $expect) {
            $mismatch += "$($p.Key): install.json 是 $actual，期望 $expect"
        } else {
            Write-Host "   $($p.Key) 哈希已同步: $actual"
        }
    }
    if ($mismatch.Count -gt 0) {
        throw ("哈希同步未生效：" + ($mismatch -join "；") + "。请重跑一键汉化.bat，或手动运行 sync_hash.ps1 排查")
    }

    Write-Host ""
    Write-Host "完成。启动 ChronoClash 即可看到中文界面。" -ForegroundColor Green
    Write-Host "如需还原为官方原版，双击一键汉化.bat 选 2；想重新汉化，双击选 1。"
}
catch {
    Write-Host "错误: $_" -ForegroundColor Red
    exit 1
}
