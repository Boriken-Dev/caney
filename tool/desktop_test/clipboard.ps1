# The clipboard of every kind on Windows, between the test app (app/lib/clipboard_check.dart) and this script as the other program, which
# copies and pastes through OLE (System.Windows.Forms).
#
#   flutter build windows        (in tool/desktop_test/app, with windowing on)
#   powershell -ExecutionPolicy Bypass -File tool/desktop_test/clipboard.ps1 [-App PATH]
#
# It uses the clipboard of the person who starts it, and is for them to start. It says what is on the clipboard by its formats, asks before
# it goes on, and puts back at the end what was there; formats it cannot keep are named in the question. Texts of the test stay in the
# clipboard history (Windows+V), all but "never kept", which it asks about. A window of the app is on the screen meanwhile. About two
# minutes. (A window station of its own would leave the clipboard alone, but Windows opens no clipboard there.)
#
# Prints a line a check, then `DONE passed P failed F`; exit code 1 when anything failed, 2 when it could not run.
param(
    [string]$App = "$PSScriptRoot\app\build\windows\arm64\runner\Release\caney_desktop_test.exe"
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $App)) { "no app at ${App}: build it first (see the top of this script)"; exit 2 }

$folder = Join-Path $env:TEMP "caney-clipboard-$PID"
New-Item -ItemType Directory $folder | Out-Null
Add-Type -AssemblyName System.Windows.Forms
$clip = [System.Windows.Forms.Clipboard]
$heard = Join-Path $folder 'heard.txt'
$commands = Join-Path $folder 'commands.txt'
$script:passed = 0
$script:failed = 0
$script:mark = 0
$process = $null

function Say([string]$line) {
    Write-Host $line
}
function Check([string]$name, [bool]$ok, [string]$found = '') {
    if ($ok) { $script:passed++; Say "PASS $name" } else { $script:failed++; Say "FAIL ${name}: $found" }
}
function Read-Heard {
    if (-not (Test-Path -LiteralPath $heard)) { return @() }
    $stream = [IO.File]::Open($heard, 'Open', 'Read', 'ReadWrite')
    try { return @(([IO.StreamReader]::new($stream)).ReadToEnd().Split("`n") | Where-Object { $_ }) } finally { $stream.Dispose() }
}
function Get-New { return @(Read-Heard | Select-Object -Skip $script:mark) }
# Waits for a line of the app's since the mark that matches, and gives it.
function Wait-Line([string]$want, [double]$seconds = 5) {
    $until = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $until) {
        $found = @(Get-New | Where-Object { $_ -match $want })
        if ($found.Count) { return $found[-1] }
        Start-Sleep -Milliseconds 50
    }
    return ''
}
function Set-Mark { $script:mark = @(Read-Heard).Count }
function Send-Command([string]$line) { [IO.File]::AppendAllText($commands, "$line`n") }
function Ask([string]$line, [string]$want, [double]$seconds = 5) {
    Set-Mark
    Send-Command $line
    return Wait-Line $want $seconds
}
function Start-App {
    Remove-Item -LiteralPath $heard, $commands -ErrorAction SilentlyContinue
    $script:mark = 0
    $start = [Diagnostics.ProcessStartInfo]::new($App)
    $start.UseShellExecute = $false
    $start.EnvironmentVariables['CANEY_DESKTOP_CLIPBOARD'] = $folder
    $start.EnvironmentVariables['CANEY_DESKTOP_MAIN'] = 'dart'
    $script:process = [Diagnostics.Process]::Start($start)
    if ((Wait-Line '^ready$' 30) -eq '') { throw "the app did not start: $(Read-Heard)" }
}
# What another program puts there: a table of formats, marks as bytes.
function Copy-As([hashtable]$formats) {
    $data = [System.Windows.Forms.DataObject]::new()
    foreach ($format in $formats.Keys) {
        $value = $formats[$format]
        if ($value -is [byte[]]) { $value = [IO.MemoryStream]::new($value) }
        $data.SetData($format, $false, $value)
    }
    $clip::SetDataObject($data, $true, 20, 100)
}
function Measure-Paste([scriptblock]$paste) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $value = try { & $paste } catch { "threw $($_.Exception.GetType().Name)" }
    return @{ value = $value; ms = $watch.ElapsedMilliseconds }
}
function Get-Png {
    $stream = $clip::GetData('PNG')
    if ($stream -isnot [IO.MemoryStream]) { return $null }
    return , $stream.ToArray()
}

# What was on the person's clipboard, by format, to put back.
$now = try { $clip::GetDataObject() } catch { $null }
if ($null -eq $now) { 'Windows gives this process no clipboard'; Remove-Item -Recurse -Force -LiteralPath $folder; exit 2 }
$kept = @{}
$lost = @()
foreach ($format in @($now.GetFormats($false))) {
    $value = try { $now.GetData($format, $false) } catch { $null }
    if ($value -is [string] -or $value -is [string[]]) { $kept[$format] = $value }
    elseif ($value -is [IO.MemoryStream]) { $kept[$format] = $value.ToArray() }
    else { $lost += $format }
}
Write-Host "On your clipboard now: $(if ($kept.Count) { $kept.Keys -join ', ' } else { 'nothing' })."
if ($lost.Count) { Write-Host "These cannot be put back: $($lost -join ', ')." -ForegroundColor Yellow }
if ((Read-Host 'Go on? Copy and paste nothing until it is done (y/n)') -ne 'y') { Remove-Item -Recurse -Force -LiteralPath $folder; exit 2 }

try {
    Start-App
    Check 'the clipboard is watched' ((Ask 'watch' '^watching') -eq 'watching true')

    Set-Mark
    Copy-As @{ UnicodeText = "caf$([char]0xE9)"; 'HTML Format' = "Version:0.9`r`nStartHTML:0000000055`r`nEndHTML:0000000064`r`n<b>x</b>`r`n" }
    $line = Wait-Line '^news'
    Check 'another program copies: told, with its kinds' ($line -eq 'news html,text') $line
    $line = Ask 'read' '^read'
    Check '... and read' ($line -match '^read text=caf%C3%A9 html=') $line
    $line = Ask 'read most=4' '^read'
    Check '... what is too large is left out and said' ($line -match 'large=.*text') $line

    $file = Join-Path $folder 'one file.txt'
    [IO.File]::WriteAllText($file, 'one')
    Set-Mark
    Copy-As @{ FileDrop = [string[]]@($file) }
    $line = Wait-Line '^news'
    Check 'files: told' ($line -eq 'news files') $line
    $line = Ask 'read' '^read'
    Check '... and read' ($line -eq "read files=$file") $line

    foreach ($mark in @(
            @('ExcludeClipboardContentFromMonitorProcessing', [byte[]](1)),
            @('Clipboard Viewer Ignore', [byte[]](1)),
            @('CanIncludeInClipboardHistory', [byte[]](0, 0, 0, 0)))) {
        Set-Mark
        Copy-As @{ UnicodeText = 'secret'; $mark[0] = $mark[1] }
        $line = Wait-Line '^news'
        Check "marked $($mark[0]): told as private" ($line -eq 'news text private') $line
        $line = Ask 'read' '^read'
        Check '... and not read' ($line -eq 'read private') $line
    }
    $line = Ask 'read private' '^read'
    Check '... unless asked for' ($line -eq 'read text=secret private') $line

    $line = Ask "write text=caf%C3%A9 html=%3Cb%3E%C3%B1%3C%2Fb%3E " '^wrote'
    Check 'a write' ($line -eq 'wrote -') $line
    $line = Wait-Line '^news'
    Check '... is told as the app''s own' ($line -eq 'news own') $line
    Check '... another program pastes its text' ($clip::GetText() -eq "caf$([char]0xE9)") $clip::GetText()
    $html = $clip::GetText([System.Windows.Forms.TextDataFormat]::Html)
    Check '... and its HTML' ($html -match '<!--StartFragment--><b>.+</b><!--EndFragment-->') $html

    $null = Ask 'write text=never%20kept private' '^wrote'
    Start-Sleep -Milliseconds 700

    $size = 3000000
    $line = Ask "write text=ready picture=later:1500:$size" '^wrote'
    Check 'a picture for later' ($line -eq 'wrote -') $line
    $formats = @($clip::GetDataObject().GetFormats($false))
    Check '... is offered' ($formats -contains 'PNG') ($formats -join ',')
    Check '... marked as not for the history or another computer' `
        (($formats -contains 'CanIncludeInClipboardHistory') -and ($formats -contains 'CanUploadToCloudClipboard')) ($formats -join ',')
    Check '... the text beside it is there at once' ($clip::GetText() -eq 'ready') $clip::GetText()
    Start-Sleep -Milliseconds 500
    $asked = @(Get-New | Where-Object { $_ -match '^fetch' })
    # Another program that watches the clipboard may ask; Windows' own history does not, for the mark.
    Check '... and nobody has asked the app for the picture' ($asked.Count -eq 0) ($asked -join ',')
    $got = Measure-Paste { , (Get-Png) }
    $bytes = [byte[]]@($got.value)
    Check '... a paste gets all of it, once it is there' ($bytes.Length -eq $size -and $bytes[1000] -eq 1000 % 251 -and $got.ms -ge 1300) `
        "$($bytes.Length) bytes in $($got.ms) ms"
    Say "NOTE a picture of $size bytes that takes 1500 ms: $($got.ms) ms"
    $got = Measure-Paste { , (Get-Png) }
    Check '... the next paste at once' (@($got.value).Length -eq $size -and $got.ms -lt 1300) "$($got.ms) ms"

    foreach ($how in 'throw', 'none') {
        $null = Ask "write text=later:$how" '^wrote'
        $got = Measure-Paste { $clip::GetText() }
        Check "a source of contents that fails ($how): the paste gets nothing" (-not $got.value -and $got.ms -lt 4000) "$($got.value) in $($got.ms) ms"
        Check '... and the app goes on' ((Ask 'unwatch' '^unwatched') -ne '')
    }

    $null = Ask 'write text=later:200:x' '^wrote'
    Send-Command 'hang 16000'
    Start-Sleep -Milliseconds 300
    $got = Measure-Paste { $clip::GetText() }
    Check 'the app hangs: a paste gets nothing after ten seconds' (-not $got.value -and $got.ms -ge 9000 -and $got.ms -le 14000) `
        "$($got.value) in $($got.ms) ms"
    $null = Wait-Line '^hung' 20

    $line = Ask 'write text=ready html=later:8000:x' '^wrote'
    Send-Command 'quit 1500'
    Start-Sleep -Milliseconds 200
    $got = Measure-Paste { $clip::GetText([System.Windows.Forms.TextDataFormat]::Html) }
    Say "NOTE the app ends while a paste waits: '$($got.value)' in $($got.ms) ms"
    Check 'the app ends while a paste waits: it gets nothing' (-not $got.value -or "$($got.value)" -like 'threw*') "$($got.value)"
    Check '... and the app has ended' ($process.WaitForExit(5000))
    Check '... what was not for later is still there' ($clip::GetText() -eq 'ready') $clip::GetText()

    Start-App
    $null = Ask 'write text=kept html=later:8000:x' '^wrote'
    $process.Kill()
    $process.WaitForExit()
    Check 'the app is killed: what was not for later is still there' ($clip::GetText() -eq 'kept') $clip::GetText()
    $got = Measure-Paste { $clip::GetText([System.Windows.Forms.TextDataFormat]::Html) }
    Check '... and the rest gives nothing, at once' (-not $got.value -and $got.ms -lt 4000) "$($got.value) in $($got.ms) ms"
} catch {
    Check 'the script reached its end' $false "$_ $($_.InvocationInfo.PositionMessage)"
} finally {
    if ($process -and -not $process.HasExited) { $process.Kill(); $process.WaitForExit() }
    if ($kept.Count) { Copy-As $kept } else { $clip::Clear() }
    Write-Host 'What was on your clipboard is there again.'
    Check 'what is private is not kept in the clipboard history' ((Read-Host 'Press Windows+V: is "never kept" in the list? (y/n)') -ne 'y')
    Say "DONE passed $script:passed failed $script:failed"
    Remove-Item -Recurse -Force -LiteralPath $folder
}
if ($script:failed) { exit 1 }
