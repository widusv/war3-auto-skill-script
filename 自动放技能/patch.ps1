param(
    [ValidateSet('install','uninstall')]
    [string]$Action = 'install',
    [string]$GameDir = ''
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$FilesDir = Join-Path $Root 'files'
$BackupDir = Join-Path $Root 'backup'
New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null

$Crypt = New-Object 'uint32[]' 0x500

function Init-Crypt {
    [uint64]$seed = 0x00100001
    for ($i = 0; $i -lt 0x100; $i++) {
        $index = $i
        for ($j = 0; $j -lt 5; $j++) {
            $seed = ([uint64]$seed * 125 + 3) % 0x2AAAAB
            [uint64]$t1 = (($seed -band 0xFFFF) -shl 0x10)
            $seed = ([uint64]$seed * 125 + 3) % 0x2AAAAB
            [uint64]$t2 = ($seed -band 0xFFFF)
            $script:Crypt[$index] = [uint32]($t1 -bor $t2)
            $index += 0x100
        }
    }
}

function Get-MpqHash([string]$Name, [int]$Type) {
    [uint64]$s1 = 0x7FED7FED
    [uint64]$s2 = 4008636142
    foreach ($ch in $Name.ToUpper().ToCharArray()) {
        [int]$c = [int][char]$ch
        [uint64]$mix = ($s1 + $s2) -band 4294967295
        $s1 = ([uint64]$script:Crypt[($Type * 0x100) + $c]) -bxor $mix
        $s1 = $s1 -band 4294967295
        $s2 = ([uint64]$c + $s1 + $s2 + ($s2 -shl 5) + 3) -band 4294967295
    }
    return [uint32]$s1
}

function Convert-MpqBlock([byte[]]$Data, [uint32]$Key, [bool]$Decrypt) {
    $n = [int]($Data.Length / 4)
    $out = New-Object byte[] ($n * 4)
    [uint64]$s1 = [uint64]$Key
    [uint64]$s2 = 4008636142
    for ($i = 0; $i -lt $n; $i++) {
        [uint64]$v = [BitConverter]::ToUInt32($Data, $i * 4)
        $s2 = ($s2 + [uint64]$script:Crypt[0x400 + [int]($s1 -band 0xFF)]) -band 4294967295
        [uint64]$w = ($v -bxor (($s1 + $s2) -band 4294967295)) -band 4294967295
        [uint64]$plain = $v
        if ($Decrypt) { $plain = $w }
        [uint64]$neg = ((-bnot $s1) -band 4294967295)
        [uint64]$ns1 = (($neg -shl 0x15) + 0x11111111) -band 4294967295
        $s1 = ($ns1 -bor ($s1 -shr 0x0B)) -band 4294967295
        $s2 = ($plain + $s2 + ($s2 -shl 5) + 3) -band 4294967295
        [Array]::Copy([BitConverter]::GetBytes([uint32]$w), 0, $out, $i * 4, 4)
    }
    return ,$out
}

function Open-Arc([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $base = -1
    $limit = [Math]::Min(4096, $bytes.Length - 4)
    for ($i = 0; $i -lt $limit; $i++) {
        if ($bytes[$i] -eq 0x4D -and $bytes[$i + 1] -eq 0x50 -and $bytes[$i + 2] -eq 0x51 -and $bytes[$i + 3] -eq 0x1A) { $base = $i; break }
    }
    if ($base -lt 0) { throw "不是有效的 MPQ：$Path" }
    return @{
        Path = $Path
        Bytes = $bytes
        Base = $base
        ASize = [BitConverter]::ToUInt32($bytes, $base + 8)
        Shift = [BitConverter]::ToUInt16($bytes, $base + 14)
        HPos = [BitConverter]::ToUInt32($bytes, $base + 16)
        BPos = [BitConverter]::ToUInt32($bytes, $base + 20)
        HCount = [BitConverter]::ToUInt32($bytes, $base + 24)
        BCount = [BitConverter]::ToUInt32($bytes, $base + 28)
    }
}

function Get-Table($Arc, [int]$Pos, [int]$Count, [string]$KeyName) {
    $raw = New-Object byte[] ($Count * 16)
    [Array]::Copy($Arc.Bytes, $Arc.Base + $Pos, $raw, 0, $Count * 16)
    $key = Get-MpqHash $KeyName 3
    return ,(Convert-MpqBlock $raw $key $true)
}

function Find-Entry($Arc, $HashTable, [string]$Name) {
    $h1 = Get-MpqHash $Name 1
    $h2 = Get-MpqHash $Name 2
    for ($i = 0; $i -lt $Arc.HCount; $i++) {
        $n1 = [BitConverter]::ToUInt32($HashTable, $i * 16)
        $n2 = [BitConverter]::ToUInt32($HashTable, $i * 16 + 4)
        $blk = [BitConverter]::ToUInt32($HashTable, $i * 16 + 12)
        if ($n1 -eq $h1 -and $n2 -eq $h2 -and $blk -lt $Arc.BCount) { return [int]$blk }
    }
    return -1
}

function Get-BlockEntry($BlockTable, [int]$Index) {
    $off = $Index * 16
    return @{
        Pos = [BitConverter]::ToUInt32($BlockTable, $off)
        CSize = [BitConverter]::ToUInt32($BlockTable, $off + 4)
        Size = [BitConverter]::ToUInt32($BlockTable, $off + 8)
        Flags = [BitConverter]::ToUInt32($BlockTable, $off + 12)
    }
}

function Get-ArcFileSize([string]$ArchivePath, [string]$Name) {
    $arc = Open-Arc $ArchivePath
    $ht = Get-Table $arc $arc.HPos $arc.HCount '(hash table)'
    $bt = Get-Table $arc $arc.BPos $arc.BCount '(block table)'
    $idx = Find-Entry $arc $ht $Name
    if ($idx -lt 0) { return -1 }
    return [int](Get-BlockEntry $bt $idx).Size
}

# Patched scripts are stored uncompressed. Use their marker for upgrades and
# read the bytes back after writing, including installation of an older release.
function Get-PatchedScript([string]$ArchivePath) {
    $arc = Open-Arc $ArchivePath
    $ht = Get-Table $arc $arc.HPos $arc.HCount '(hash table)'
    $bt = Get-Table $arc $arc.BPos $arc.BCount '(block table)'
    $idx = Find-Entry $arc $ht 'Scripts\Blizzard.j'
    if ($idx -lt 0) { return $null }
    $entry = Get-BlockEntry $bt $idx
    if (($entry.Flags -band 0x00030300) -ne 0) { return $null }
    $bytes = New-Object byte[] $entry.Size
    [Array]::Copy($arc.Bytes, $arc.Base + $entry.Pos, $bytes, 0, $entry.Size)
    return ,$bytes
}

function Get-Sha256([byte[]]$Bytes) {
    $hasher = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($hasher.ComputeHash($Bytes)) }
    finally { $hasher.Dispose() }
}

function Set-ArcFile([string]$ArchivePath, [string]$Name, [byte[]]$Payload) {
    $arc = Open-Arc $ArchivePath
    $ht = Get-Table $arc $arc.HPos $arc.HCount '(hash table)'
    $bt = Get-Table $arc $arc.BPos $arc.BCount '(block table)'
    $idx = Find-Entry $arc $ht $Name
    if ($idx -lt 0) { throw "包里找不到文件：$Name" }
    $sector = [int](512 -shl [int]$arc.Shift)
    $end = [int]$arc.Base + [int]$arc.ASize
    $end = [int]([Math]::Ceiling($end / $sector) * $sector)
    $newEnd = $end + $Payload.Length
    $archEnd = [int]([Math]::Ceiling($newEnd / $sector) * $sector)

    $fs = [IO.File]::Open($ArchivePath, 'Open', 'ReadWrite')
    try {
        $fs.SetLength($archEnd)
        $fs.Seek($end, 'Begin') | Out-Null
        $fs.Write($Payload, 0, $Payload.Length)
        # update block entry
        $btOff = $idx * 16
        $newEntry = New-Object byte[] 16
        [Array]::Copy([BitConverter]::GetBytes([uint32]($end - $arc.Base)), 0, $newEntry, 0, 4)
        [Array]::Copy([BitConverter]::GetBytes([uint32]$Payload.Length), 0, $newEntry, 4, 4)
        [Array]::Copy([BitConverter]::GetBytes([uint32]$Payload.Length), 0, $newEntry, 8, 4)
        [Array]::Copy([BitConverter]::GetBytes([uint32]2147483648), 0, $newEntry, 12, 4)
        [Array]::Copy($newEntry, 0, $bt, $btOff, 16)
        $key = Get-MpqHash '(block table)' 3
        $enc = Convert-MpqBlock $bt $key $false
        $fs.Seek([int]$arc.Base + [int]$arc.BPos, 'Begin') | Out-Null
        $fs.Write($enc, 0, $enc.Length)
        $fs.Seek([int]$arc.Base + 8, 'Begin') | Out-Null
        $fs.Write([BitConverter]::GetBytes([uint32]($archEnd - $arc.Base)), 0, 4)
    }
    finally {
        $fs.Close()
    }
}

function Test-Running {
    $p = Get-Process -Name War3 -ErrorAction SilentlyContinue
    if ($p) { return $true }
    return $false
}

function Find-GameDir([string]$Hint) {
    $cands = @()
    if ($Hint) { $cands += $Hint }
    $cands += (Join-Path $Root 'Warcraft III')
    $cands += (Join-Path (Split-Path -Parent $Root) 'Warcraft III')
    $cands += $Root
    foreach ($c in $cands) {
        if ($c -and (Test-Path (Join-Path $c 'War3.exe'))) { return (Resolve-Path $c).Path }
    }
    return $null
}

Init-Crypt

$game = Find-GameDir $GameDir
if (-not $game) {
    Write-Host '找不到魔兽争霸3目录（需要有 War3.exe）。' -ForegroundColor Red
    Write-Host '请把本文件夹放到游戏根目录旁边，或手动输入路径：'
    $input = Read-Host '游戏目录'
    if ($input -and (Test-Path (Join-Path $input 'War3.exe'))) { $game = (Resolve-Path $input).Path }
    else { Write-Host '路径无效，退出。'; exit 1 }
}
Write-Host "游戏目录：$game"

if (Test-Running) {
    Write-Host '检测到游戏正在运行，请先完全退出游戏（任务管理器里没有 War3.exe）。' -ForegroundColor Red
    exit 1
}

$archives = @('War3Patch.mpq', 'patch.mpq')

if ($Action -eq 'uninstall') {
    foreach ($a in $archives) {
        $bak = Join-Path $BackupDir "$a.bak"
        $dst = Join-Path $game $a
        if ((Test-Path $bak) -and (Test-Path $dst)) {
            Copy-Item $bak $dst -Force
            Write-Host "已还原：$a"
        }
        elseif (Test-Path $bak) {
            Write-Host "备份存在但游戏目录没有 $a，跳过"
        }
        else {
            Write-Host "没有找到 $a 的备份，跳过"
        }
    }
    Write-Host '还原完成。' -ForegroundColor Green
    exit 0
}

# install
$blizzSrc = Join-Path $FilesDir 'Blizzard.j'
$slkSrc = Join-Path $FilesDir 'UnitWeapons.slk'
if (-not (Test-Path $blizzSrc)) { Write-Host "缺少文件：$blizzSrc" -ForegroundColor Red; exit 1 }
$blizz = [IO.File]::ReadAllBytes($blizzSrc)
$slk = $null
if (Test-Path $slkSrc) { $slk = [IO.File]::ReadAllBytes($slkSrc) }

foreach ($a in $archives) {
    $path = Join-Path $game $a
    if (-not (Test-Path $path)) { Write-Host "跳过（不存在）：$a"; continue }
    $bak = Join-Path $BackupDir "$a.bak"
    if (-not (Test-Path $bak)) { Copy-Item $path $bak -Force; Write-Host "已备份：$a -> backup\$a.bak" }

    # Accept the 1.27b base or a recognized zzAICast installation for rollback.
    $curSize = Get-ArcFileSize $path 'Scripts\Blizzard.j'
    if ($curSize -lt 0) { Write-Host "警告：$a 里没有脚本，跳过"; continue }
    $current = Get-PatchedScript $path
    $knownPatch = $current -and [Text.Encoding]::ASCII.GetString($current).Contains('// zzAICast globals')
    if ($curSize -ne 451847 -and -not $knownPatch) {
        Write-Host ("警告：$a 里的 Blizzard.j 大小是 $curSize，不是预期的 451847（1.27b）。" ) -ForegroundColor Yellow
        Write-Host '如果你不是 1.27b，继续安装可能出问题。' -ForegroundColor Yellow
        $ans = Read-Host '继续？(y/n)'
        if ($ans -ne 'y') { continue }
    }
    if ($current -and ((Get-Sha256 $current) -eq (Get-Sha256 $blizz))) {
        Write-Host "已是此版本：$a"
        continue
    }
    Set-ArcFile $path 'Scripts\Blizzard.j' $blizz
    $verified = Get-PatchedScript $path
    if (-not $verified -or ((Get-Sha256 $verified) -ne (Get-Sha256 $blizz))) {
        throw "写入后校验失败：$a，可从 backup 恢复"
    }
    Write-Host "已写入 $a : Scripts\Blizzard.j"

    if ($slk) {
        $slkSize = Get-ArcFileSize $path 'Units\UnitWeapons.slk'
        if ($slkSize -ge 0) {
            Set-ArcFile $path 'Units\UnitWeapons.slk' $slk
            Write-Host "已写入 $a : Units\UnitWeapons.slk"
        }
    }
}

Write-Host ''
Write-Host '安装完成。启动游戏后：' -ForegroundColor Green
Write-Host '  - 所有地图/战役的玩家单位会自动放技能（英雄不受影响）'
Write-Host '  - 聊天框输入 !ai 可以查看当前生效情况'
