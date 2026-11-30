<#
Phase 0 checks that need the real Nova 2 Lite in XBOX mode (#11), on bare-metal
Windows: Q1 with the real dongle, Q2 (does the back-button macro stay held) and
rumble on the Nova. The script asks before each step and saves everything to
dual-boot-results.txt next to the .exe files. Prompts are in Brazilian Portuguese,
like the product UI; the file is UTF-8 with BOM so Windows PowerShell 5.1 reads it.

Needs HidHide (winget install Nefarius.HidHide, then reboot). No game needed.
Run as administrator from the folder that holds q1-xinput-probe.exe:
  powershell -ExecutionPolicy Bypass -File .\dual-boot-check.ps1
Restores HidHide afterwards: only the devices and apps this script added are removed,
and cloaking goes back to its previous state.

-Q2Log <file> only analyses a saved probe log (for testing the analysis).
#>
param([string]$Bin = $PSScriptRoot, [string]$Q2Log)
$ErrorActionPreference = 'Stop'
$results = Join-Path $Bin 'dual-boot-results.txt'
$probe = Join-Path $Bin 'q1-xinput-probe.exe'

function Log($m) { $m; Add-Content $results $m -Encoding utf8 }
function Ask($m) { Read-Host "`n>>> $m" }

# Each interval where LB, RB and RS are all down: start and length in ms (-1 = still down at the end).
function Chord-Runs($lines) {
    $on = $null
    foreach ($l in $lines) {
        if ($l -notmatch '^\s*(\d+) ms\s+slot \d: buttons=\S+ \[([^\]]*)\]') { continue }
        $ms = [int64]$Matches[1]; $b = $Matches[2] -split ' '
        $all = ($b -contains 'LB') -and ($b -contains 'RB') -and ($b -contains 'RS')
        if ($all -and $null -eq $on) { $on = $ms }
        elseif (-not $all -and $null -ne $on) { [pscustomobject]@{ start = $on; ms = $ms - $on }; $on = $null }
    }
    if ($null -ne $on) { [pscustomobject]@{ start = $on; ms = -1 } }
}
# A looped macro repeats the chord with short gaps: join runs whose gap is at most $gapMs.
function Join-Runs($runs, $gapMs) {
    $out = @(); $cur = $null
    foreach ($r in $runs) {
        if ($null -ne $cur -and $cur.ms -ne -1 -and ($r.start - ($cur.start + $cur.ms)) -le $gapMs) {
            $cur = [pscustomobject]@{ start = $cur.start; ms = if ($r.ms -eq -1) { -1 } else { $r.start + $r.ms - $cur.start }; n = $cur.n + 1 }
        } else {
            if ($null -ne $cur) { $out += $cur }
            $cur = [pscustomobject]@{ start = $r.start; ms = $r.ms; n = 1 }
        }
    }
    if ($null -ne $cur) { $out += $cur }
    $out
}
function Q2-Verdict($lines) {
    $runs = @(Chord-Runs $lines)
    Log ("Q2 intervalos com LB+RB+RS juntos (início ms / duração ms): " + (($runs | ForEach-Object { "$($_.start)/$($_.ms)" }) -join ', '))
    # A run still down when the probe stops (-1) has no known length, so it does not prove "held".
    $long = @($runs | Where-Object { $_.ms -ge 2000 })
    $joined = @(Join-Runs $runs 60)
    $looped = @($joined | Where-Object { $_.n -gt 1 -and ($_.ms -ge 2000 -or $_.ms -eq -1) })
    if ($looped.Count -ge 1) {
        Log ("Q2 acorde repetido (início ms / duração ms / repetições, buracos <= 60 ms): " + (($looped | ForEach-Object { "$($_.start)/$($_.ms)/$($_.n)" }) -join ', '))
    }
    $verdict = if ($runs.Count -eq 0) { 'NENHUM ACORDE VISTO (macro não configurada, ou os botões são outros)' }
               elseif ($long.Count -ge 1) { 'SEGURADO (plano A funciona)' }
               elseif ($looped.Count -ge 1) { 'REPETIDO EM LOOP (plano A funciona se o programa tolerar buracos de até 60 ms)' }
               else { 'PULSADO (plano A falha, usar plano B: View como camada)' }
    Log "Q2 = $verdict"
}
function Find-Slot { 0..3 | Where-Object { [GW.XInput]::XInputGetState($_, (New-Object byte[] 16)) -eq 0 } | Select-Object -First 1 }

if ($Q2Log) { Q2-Verdict (Get-Content $Q2Log); return }

Add-Type -Namespace GW -Name XInput -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct Vibration { public ushort Left; public ushort Right; }
[DllImport("xinput1_4.dll")] public static extern uint XInputSetState(uint slot, ref Vibration v);
[DllImport("xinput1_4.dll")] public static extern uint XInputGetState(uint slot, byte[] state);
'@

function Run-Probe($exe, $seconds, $tag) {
    $out = Join-Path $Bin "probe-$tag.txt"
    $p = Start-Process $exe -RedirectStandardOutput $out -PassThru -WindowStyle Hidden
    for ($i = $seconds; $i -gt 0; $i--) { Write-Host -NoNewline "$i.. "; Start-Sleep 1 }
    Write-Host ''
    Stop-Process -Id $p.Id -Force; Start-Sleep -Milliseconds 300
    Get-Content $out
}
function Changes($lines) { @(@($lines) -match 'slot \d: buttons=').Count }

Set-Content $results "dual-boot-check $(Get-Date -Format s)" -Encoding utf8
$win = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Log "Windows $($win.DisplayVersion) build $([Environment]::OSVersion.Version)"

Ask 'Conecte o dongle e ligue o Nova 2 Lite no modo XBOX (Home + X, luz verde). Enter quando estiver conectado' | Out-Null
# Find the pad by the Xbox 360 driver class, not by ID: through a cable it is 045E:028E,
# but the GameSir dongle in XBOX mode keeps its own ID (3537:1098 seen on 2026-11-30).
$xna = Get-PnpDevice -PresentOnly | Where-Object { $_.Class -eq 'XnaComposite' -or $_.InstanceId -match 'VID_045E&PID_028E' }
$virtual = $xna | Where-Object {
    (Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName DEVPKEY_Device_Parent).Data -match '^ROOT\\'
}
if ($virtual) { Log 'PARADO: há um controle Xbox 360 virtual ligado (feche DS4Windows, q4-vigem-pad ou similar) e rode de novo.'; return }
if (-not $xna) { Log 'PARADO: nenhum controle Xbox 360 (classe XnaComposite). O Nova está no modo XBOX no dongle?'; return }
if (@($xna).Count -gt 1) { Log ('PARADO: mais de um controle Xbox 360, desconecte os outros: ' + ($xna.InstanceId -join '; ')); return }
$vidPid = [regex]::Match($xna.InstanceId, 'VID_[0-9A-F]{4}&PID_[0-9A-F]{4}').Value
# Hide the XInput interface and every HID interface of the same device (gamepad, media keys, vendor channel).
$pads = @($xna) + @(Get-PnpDevice -PresentOnly | Where-Object InstanceId -match "^HID\\$vidPid&")
Log "ID do Nova: $vidPid"
Log ("Dispositivos do Nova: " + ($pads.InstanceId -join '; '))
$slot = Find-Slot
Log "Nova no slot XInput $slot"

# --- Q1 with the real dongle.
$cli = Get-ChildItem "$env:ProgramFiles\Nefarius Software Solutions" -Recurse -Filter HidHideCLI.exe -ErrorAction SilentlyContinue |
    Where-Object FullName -match '\\x64\\' | Select-Object -First 1 -ExpandProperty FullName
if (-not $cli) {
    Log 'Q1 pulada: HidHide não está instalado (winget install Nefarius.HidHide, reinicie e rode de novo).'
} else {
    $other = Join-Path $Bin 'probe-not-allowed.exe'; Copy-Item $probe $other -Force
    $wasHidden = @(& $cli --dev-list) -join "`n"
    $wasApps = @(& $cli --app-list) -join "`n"
    $wasCloak = (@(& $cli --cloak-state) -join ' ').Trim()
    Log "HidHide antes: cloak=$wasCloak"
    $added = @($pads.InstanceId | Where-Object { $wasHidden -notmatch [regex]::Escape($_) })
    if ($added.Count -lt @($pads).Count) {
        # Already hidden (often a run closed half-way): step 1 would not see the pad, and Q2 and
        # the rumble would not find it either. Leave the user's HidHide setup alone and stop.
        Log 'PARADO: o Nova já está escondido no HidHide (talvez de uma execução interrompida). Tire o Nova da aba Devices do HidHide Configuration Client e rode de novo.'
        return
    }
    if ($null -eq $slot) { Log 'PARADO: o Nova não aparece no XInput para este PowerShell. Ele está escondido por outro programa?'; return }
    try {
        Ask 'Q1 passo 1 (Nova visível): depois do Enter, fique mexendo o ANALÓGICO ESQUERDO por 5 s' | Out-Null
        $c1 = Changes (Run-Probe $other 5 'q1-1-visible')
        foreach ($d in $added) { & $cli --dev-hide $d | Out-Null }
        & $cli --cloak-on | Out-Null
        Ask 'Q1 passo 2 (Nova escondido): depois do Enter, fique mexendo o ANALÓGICO ESQUERDO por 5 s' | Out-Null
        $c2 = Changes (Run-Probe $other 5 'q1-2-hidden')
        $regApp = $wasApps -notmatch [regex]::Escape($probe)
        if ($regApp) { & $cli --app-reg $probe | Out-Null }
        Ask 'Q1 passo 3 (escondido, probe na lista de permitidos): depois do Enter, fique mexendo o ANALÓGICO ESQUERDO por 5 s' | Out-Null
        $c3 = Changes (Run-Probe $probe 5 'q1-3-whitelisted')
        Log "Q1 mudanças de estado: visível=$c1 escondido=$c2 permitido=$c3"
        $q1 = if ($c1 -gt 10 -and $c2 -eq 0 -and $c3 -gt 10) { 'SIM' } else { 'NÃO (veja probe-q1-*.txt)' }
        Log "Q1 = $q1"
        $joy = Ask 'Com o Nova escondido: abra o joy.cpl (Win+R, joy.cpl). O Nova aparece na lista? (s/n)'
        Log "Q1 joy.cpl mostra o Nova escondido: $joy"
    }
    finally {
        if ($regApp) { & $cli --app-unreg $probe | Out-Null }
        foreach ($d in $added) { & $cli --dev-unhide $d | Out-Null }
        if ($wasCloak -match '^--cloak-(on|off)$') { & $cli $wasCloak | Out-Null }  # prints --cloak-on/--cloak-off
        Log "HidHide restaurado: cloak=$((@(& $cli --cloak-state) -join ' '))"
    }
}

# --- Q2: the back-button macro.
Ask @'
Q2 preparação: no GameSir Connect, configure OS DOIS botões traseiros (L4 e R4) com A MESMA macro:
LB, RB e R3 (clique do analógico direito) começando juntos (intervalo 0 ms) e com a mesma duração.
Ligue o "Loop". Salve no controle e feche o app. Enter quando terminar
'@ | Out-Null
Ask 'Q2: depois do Enter você tem 15 s. TOQUE o L4 uma vez, espere, SEGURE o L4 por 3 s, solte, depois SEGURE o R4 por 3 s' | Out-Null
$q2 = Run-Probe $probe 15 'q2'
Q2-Verdict $q2
$fw = Ask 'Q2: versão do firmware mostrada no GameSir Connect (Enter para pular)'
Log "Firmware do Nova: $fw"

# --- Rumble on the Nova (R7/R14 output side).
Ask 'Vibração: depois do Enter o Nova vibra forte por 1 s, depois fraco por 1 s' | Out-Null
$slot = Find-Slot
if ($null -eq $slot) { Log 'Vibração pulada: o Nova não aparece no XInput para este PowerShell.'; return }
foreach ($v in @(@(65535, 0), @(0, 40000), @(0, 0))) {
    $vib = New-Object GW.XInput+Vibration; $vib.Left = $v[0]; $vib.Right = $v[1]
    [GW.XInput]::XInputSetState($slot, [ref]$vib) | Out-Null
    Start-Sleep 1
}
$felt = Ask 'Sentiu as duas vibrações? (s/n)'
Log "Vibração sentida no Nova: $felt"

Log "Fim. Logs do probe: $Bin\probe-*.txt"
