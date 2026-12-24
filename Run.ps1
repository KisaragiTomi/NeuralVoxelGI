param([switch]$CheckDemos, [switch]$Vdb, [switch]$CheckVdb, [switch]$BenchVdb, [switch]$VdbMovie, [switch]$VdbOrbit, [switch]$BlastPulses, [switch]$BlastOrbit, [switch]$Blast, [switch]$CheckBlast, [switch]$BenchBlast, [switch]$BlastMovie, [switch]$TestHorizon, [switch]$SkyMovie, [switch]$Sky, [switch]$BenchSky, [switch]$VerifySky, [switch]$Bake, [switch]$Train, [switch]$Verify, [switch]$Capture, [switch]$Editor, [switch]$Study, [switch]$Sun, [switch]$Bench, [switch]$TrainCloud, [switch]$VerifyCloud, [switch]$BenchCloud,
    [switch]$TrainTransfer, [switch]$VerifyTransfer, [switch]$BenchTransfer, [switch]$Transfer, [string]$CloudFile,
    [string]$GodotExe = $env:GODOT_EXE, [int]$Steps = 5000, [int]$SunSteps = 12000, [switch]$NoWindow)
$ErrorActionPreference = 'Stop'
if ($CloudFile) {
    $CloudFile = (Resolve-Path -LiteralPath $CloudFile -ErrorAction Stop).Path
    if ((Get-Item -LiteralPath $CloudFile).Length -ne 2359296) { throw 'Expected 256 x 48 x 192 raw R8 density.' }
}
Set-Location -LiteralPath $PSScriptRoot
if (!$GodotExe) {
    $resolver = Join-Path (Split-Path -Parent $PSScriptRoot) 'GodotRDG\tools\resolve-godot.ps1'
    if (Test-Path -LiteralPath $resolver) { $GodotExe = & $resolver }
}
if (!$GodotExe -or !(Test-Path -LiteralPath $GodotExe)) { throw 'Set GODOT_EXE to the Godot 4.6 console executable. Bake and verification scripts require the RDGBatch build.' }
function Remove-ReadbackFiles([string]$Folder, [string]$Pattern) {
    $dir = Get-Item -LiteralPath (Join-Path $PSScriptRoot "logs\$Folder")
    if ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected readback path.' }
    Get-ChildItem -LiteralPath $dir.FullName -File -Filter '*.bin' |
        Where-Object { $_.BaseName -match $Pattern } |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName }
}
function Invoke-RdgTest([string]$Name, [string[]]$Options) {
    $out = Join-Path $PSScriptRoot "logs\$Name.log"
    $err = Join-Path $PSScriptRoot "logs\$Name.err"
    $process = Start-Process -FilePath $GodotExe -ArgumentList (@('--path','.', '--rendering-driver','vulkan','--resolution','128x128')+$Options) -WindowStyle Hidden -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
    $null = $process.Handle
    $timeout = if ($Name -in @('sky_bench','blast_movie','blast_test','vdb_movie','vdb_orbit','vdb_bench')) { 300000 } else { 120000 }
    if (!$process.WaitForExit($timeout)) { Stop-Process -Id $process.Id; throw "$Name timed out" }
    Get-Content -LiteralPath $out -Encoding UTF8
    Get-Content -LiteralPath $err -Encoding UTF8
    Write-Output "Exit code $($process.ExitCode)"
    if ($process.ExitCode -ne 0 -or (Select-String -Path $err -Pattern 'ERROR:')) { throw "$Name failed" }
}
if ($CheckDemos) { Invoke-RdgTest 'demos' @('--resolution','1500x900','--','--demo-check') }
if ($Vdb -or $CheckVdb -or $BenchVdb -or $VdbMovie -or $VdbOrbit) {
    foreach ($index in 0..299) {
        $frame = Join-Path $PSScriptRoot ('data\raffo\{0:d4}.zst' -f $index)
        if (!(Test-Path -LiteralPath $frame)) { throw "Missing VDB cache $frame. See README.md." }
    }
    if (!(Test-Path -LiteralPath '.\docs\vdb')) { New-Item -ItemType Directory -Path '.\docs\vdb' | Out-Null }
}
if ($CheckVdb) { Invoke-RdgTest 'vdb_check' @('res://vdb.tscn','--disable-vsync','--','--vdb-check') }
if ($BenchVdb) {
    Invoke-RdgTest 'vdb_bench' @('res://vdb.tscn','--disable-vsync','--','--vdb-test')
    Invoke-RdgTest 'vdb_live' @('res://vdb.tscn','--disable-vsync','--resolution','1600x900','--','--vdb-live-test')
}
if ($VdbMovie -or $VdbOrbit) { $null = Get-Command ffmpeg -ErrorAction Stop }
if ($VdbMovie) { Invoke-RdgTest 'vdb_movie' @('res://vdb.tscn','--disable-vsync','--','--vdb-movie') }
if ($VdbOrbit) { Invoke-RdgTest 'vdb_orbit' @('res://vdb.tscn','--disable-vsync','--','--vdb-movie','--orbit') }
if ($CheckBlast) { Invoke-RdgTest 'blast_check' @('res://blast.tscn','--disable-vsync','--','--blast-check') }
if ($BlastPulses) {
    Invoke-RdgTest 'blast_pulses' @('res://blast.tscn','--disable-vsync','--','--blast-pulses')
    python .\tools\blast_pulses.py
    if ($LASTEXITCODE) { throw 'Blast pulse comparison failed' }
    Remove-Item -LiteralPath (Join-Path $PSScriptRoot 'logs\blast_pulses.bin')
}
if ($BenchBlast) {
    Invoke-RdgTest 'blast_test' @('res://blast.tscn','--disable-vsync','--','--blast-test')
    python .\tools\compare_blast.py
    if ($LASTEXITCODE) { throw 'Blast image comparison failed' }
    Remove-Item -LiteralPath (Join-Path $PSScriptRoot 'logs\blast_motion.bin')
}
if ($BlastOrbit) {
    $null = Get-Command ffmpeg -ErrorAction Stop
    Invoke-RdgTest 'blast_orbit' @('res://blast.tscn','--disable-vsync','--','--blast-movie','--orbit')
}
if ($BlastMovie) {
    $null = Get-Command ffmpeg -ErrorAction Stop
    Invoke-RdgTest 'blast_movie' @('res://blast.tscn','--disable-vsync','--','--blast-movie')
}
if ($TestHorizon) {
    Invoke-RdgTest 'sky_stability' @('res://sky.tscn','--disable-vsync','--','--sky-stability')
    python .\tools\sky_stability.py
    if ($LASTEXITCODE) { throw 'Horizon validation failed' }
    Remove-ReadbackFiles 'sky_test' '^(turn|wind|flight|flight4|flight9)_[689]_(0[0-9]|[12][0-9]|3[0-5])$'
}
if ($SkyMovie) {
    $null = Get-Command ffmpeg -ErrorAction Stop
    Invoke-RdgTest 'sky_movie' @('res://sky.tscn','--disable-vsync','--','--sky-movie')
}
if ($VerifySky) { Invoke-RdgTest 'sky_verify' @('res://sky.tscn','--','--sky-smoke') }
if ($BenchSky) {
    Invoke-RdgTest 'sky_bench' @('res://sky.tscn','--disable-vsync','--','--sky-bench')
    python .\tools\compare_sky.py
    if ($LASTEXITCODE) { throw 'Sky comparison failed' }
    Remove-ReadbackFiles 'sky_rays' '^(dawn|drift|above|sunset|blue|motion(0[0-9]|1[0-5])|stream(0[0-9]|1[0-5]))_(off|march24|net4|net8|mix4|mix8|low48|ref128)$'
}
if ($Bake) {
    python .\tools\scene.py
    if ($LASTEXITCODE) { throw 'Scene generation failed' }
    python .\tools\clouds.py
    if ($LASTEXITCODE) { throw 'Cloud generation failed' }
    Invoke-RdgTest 'bake' @('--script','res://tools/bake.gd')
}
if ($Bake -or $Sun) { Invoke-RdgTest 'sun' @('--script','res://tools/bake_sun.gd') }
if ($Train) {
    python .\tools\train.py --steps $Steps
    if ($LASTEXITCODE) { throw 'Training failed' }
}
if ($Sun -or $Train) {
    python .\tools\train_sun.py --steps $SunSteps
    if ($LASTEXITCODE) { throw 'Sun training failed' }
}
if ($Study) {
    foreach ($dimension in 4,8,16,32) {
        python .\tools\train.py --steps $Steps --dims $dimension --study
        if ($LASTEXITCODE) { throw "Training study failed for $dimension channels" }
    }
}
if ($TrainTransfer) {
    python .\tools\train_transfer.py
    if ($LASTEXITCODE) { throw 'Transfer training failed' }
}
if ($VerifyTransfer -or $BenchTransfer) {
    Invoke-RdgTest 'check_transfer' @('--script','res://tools/check_transfer.gd')
    Invoke-RdgTest 'transferimport' @('--resolution','960x540','--','--transfer','--cloud-file=res://data/clouds_bands.bin','--transfer-smoke')
    Invoke-RdgTest 'transferprobe' @('--','--transfer-probe')
    python .\tools\check_transfer.py
    if ($LASTEXITCODE) { throw 'GPU transfer probe failed' }
    Remove-Item -LiteralPath (Join-Path $PSScriptRoot 'logs\transfer_rays.bin')
}
if ($BenchTransfer) {
    Invoke-RdgTest 'transferbench' @('--disable-vsync','--','--transfer-bench')
    python .\tools\compare_transfer.py
    if ($LASTEXITCODE) { throw 'Transfer comparison failed' }
}
if ($TrainCloud) {
    python .\tools\train_cloud.py
    if ($LASTEXITCODE) { throw 'Ray training failed' }
}
if ($VerifyCloud -or $BenchCloud) { Invoke-RdgTest 'check_cloud' @('--script','res://tools/check_cloud.gd') }
if ($Verify) { Invoke-RdgTest 'verify' @('--script','res://tools/verify.gd') }
if ($Capture -or $Bench) { Invoke-RdgTest 'capture' @('--','--capture') }
if ($Bench) {
    Invoke-RdgTest 'bench' @('--disable-vsync','--','--bench')
    python .\tools\evaluate.py
    if ($LASTEXITCODE) { throw 'Render comparison failed' }
}
if ($BenchCloud) {
    Invoke-RdgTest 'raybench' @('--disable-vsync','--','--ray-bench')
    python .\tools\compare_cloud.py
    if ($LASTEXITCODE) { throw 'Cloud image comparison failed' }
}
if ($Editor) { & $GodotExe --path . --editor }
elseif ($Vdb -and !$NoWindow) { & $GodotExe --path . --rendering-driver vulkan --resolution 1600x900 res://vdb.tscn }
elseif ($Blast -and !$NoWindow) { & $GodotExe --path . --rendering-driver vulkan --resolution 1600x900 res://blast.tscn }
elseif ($Sky -and !$NoWindow) { & $GodotExe --path . --rendering-driver vulkan --resolution 1600x900 res://sky.tscn }
elseif ($CloudFile -and !$NoWindow) { & $GodotExe --path . --rendering-driver vulkan -- --transfer "--cloud-file=$CloudFile" }
elseif ($Transfer -and !$NoWindow) { & $GodotExe --path . --rendering-driver vulkan -- --transfer }
elseif (!$NoWindow -and !$CheckDemos -and !$CheckVdb -and !$BenchVdb -and !$VdbMovie -and !$VdbOrbit -and !$BlastPulses -and !$BlastOrbit -and !$CheckBlast -and !$BenchBlast -and !$BlastMovie -and !$TestHorizon -and !$SkyMovie -and !$VerifySky -and !$BenchSky -and !$VerifyTransfer -and !$BenchTransfer -and !$Verify -and !$Capture -and !$Study -and !$Bench -and !$VerifyCloud -and !$BenchCloud) { & $GodotExe --path . --rendering-driver vulkan }
