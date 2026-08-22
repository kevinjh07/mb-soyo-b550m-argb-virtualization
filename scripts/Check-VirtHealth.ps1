<#
.SYNOPSIS
    Diagnostico de virtualizacao para SOYO SY-YL B550M ARGB. Somente leitura.

.DESCRIPTION
    Responde uma pergunta so: o Docker/WSL2 parou de funcionar -- eu preciso ir
    na BIOS, ou basta um ciclo de energia?

    Na maioria dos casos a resposta e "ciclo de energia", porque a configuracao
    do Windows (bcdedit/VBS) nao desvia sozinha. O criterio que separa os dois
    casos e o XMP: se a RAM ainda esta na frequencia esperada, a BIOS NAO
    resetou, e mexer nela e perda de tempo.

    Nao altera nada. Roda sem privilegio, mas eleva o diagnostico se for
    executado como Administrador (bcdedit e o log Kernel-Boot exigem isso).

.PARAMETER ExpectedRamMhz
    Frequencia de RAM esperada quando o XMP esta ativo. Default 3200.

.PARAMETER History
    Mostra o fim de cada sessao e separa os dois modos de falha no placar:
    desligamento que travou e queda em uso (a maquina morreu sem ninguem
    mandar desligar). Sao problemas diferentes -- ver o README.

    A hora marcada com ~ e inferida do ultimo evento do log, nao registrada:
    uma queda em uso nao deixa pedido de desligamento para datar o fim.

.EXAMPLE
    .\Check-VirtHealth.ps1

.EXAMPLE
    .\Check-VirtHealth.ps1 -History
#>

[CmdletBinding()]
param(
    [int]    $ExpectedRamMhz = 3200,
    [switch] $History
)

$ErrorActionPreference = 'SilentlyContinue'

# Toda deteccao usa Event ID + Provider, nunca texto de mensagem: este Windows
# esta em pt-BR e casar por string quebraria em outra localizacao.
$EVT = @{
    NxMissing    = 44   # Hyper-V-Hypervisor: NX ausente/desabilitado na BIOS
    HvLoadFail   = 158  # Kernel-Boot: BL_LOG_ERROR_OSL_LOAD_HYPERV (winload.efi)
    VsmPhase0    = 124  # Kernel-Boot: politica VBS falhou na fase 0
    DirtyBoot    = 41   # Kernel-Power: boot sem desligamento limpo anterior
    ShutdownReq  = 1074 # User32: pedido de desligamento
    PowerTrans   = 109  # Kernel-Power: transicao de desligamento iniciada
    OsShutdown   = 13   # Kernel-General: SO desligando
    OsStart      = 12   # Kernel-General: SO iniciado
}

$script:IsAdmin = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

function Write-Header($Text) {
    Write-Host ''
    Write-Host "  $Text" -ForegroundColor Cyan
    Write-Host "  $('-' * $Text.Length)" -ForegroundColor DarkGray
}

function Write-Check($Label, $Value, $State) {
    # State: Good | Bad | Warn | Info
    $color = switch ($State) {
        'Good' { 'Green' }
        'Bad'  { 'Red' }
        'Warn' { 'Yellow' }
        default { 'Gray' }
    }
    $mark = switch ($State) {
        'Good' { 'ok  ' }
        'Bad'  { 'FALHA' }
        'Warn' { 'aten' }
        default { '    ' }
    }
    Write-Host ('  [{0,-5}] {1,-34}' -f $mark, $Label) -NoNewline -ForegroundColor $color
    Write-Host $Value -ForegroundColor Gray
}

function Get-EventsSinceBoot {
    param([int[]] $Id, [string] $LogName = 'System', [string] $Provider)
    $filter = @{ LogName = $LogName; Id = $Id; StartTime = $script:BootTime.AddSeconds(-30) }
    if ($Provider) { $filter['ProviderName'] = $Provider }
    @(Get-WinEvent -FilterHashtable $filter -ErrorAction SilentlyContinue)
}

# ---------------------------------------------------------------- coleta ----

$os              = Get-CimInstance Win32_OperatingSystem
$script:BootTime = $os.LastBootUpTime
$cs              = Get-CimInstance Win32_ComputerSystem

$hypervisorUp = [bool] $cs.HypervisorPresent

$evNx      = Get-EventsSinceBoot -Id $EVT.NxMissing  -Provider 'Microsoft-Windows-Hyper-V-Hypervisor'
$evVsm     = Get-EventsSinceBoot -Id $EVT.VsmPhase0  -Provider 'Microsoft-Windows-Kernel-Boot'
$evDirty   = Get-EventsSinceBoot -Id $EVT.DirtyBoot  -Provider 'Microsoft-Windows-Kernel-Power'
$evHvLoad  = Get-EventsSinceBoot -Id $EVT.HvLoadFail -LogName 'Microsoft-Windows-Kernel-Boot/Operational'

# O Event 41 diz que a sessao anterior nao terminou limpa, mas nao diz COMO.
# Sem um pedido de desligamento (1074) na sessao anterior, ninguem mandou
# desligar: a maquina caiu em uso. Sao dois problemas diferentes, com causas e
# tratamentos diferentes, e o 41 sozinho nao os separa.
$prevWasCrash = $null
if ($evDirty.Count) {
    $boots = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'
        ProviderName = 'Microsoft-Windows-Kernel-General'
        Id           = $EVT.OsStart } -MaxEvents 2 -ErrorAction SilentlyContinue)
    if ($boots.Count -eq 2) {
        $prevReq = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'
            ProviderName = 'User32'; Id = $EVT.ShutdownReq
            StartTime    = $boots[1].TimeCreated
            EndTime      = $boots[0].TimeCreated } -ErrorAction SilentlyContinue)
        $prevWasCrash = ($prevReq.Count -eq 0)
    }
}

$ram        = @(Get-CimInstance Win32_PhysicalMemory)
$ramMhz     = ($ram | Measure-Object -Property ConfiguredClockSpeed -Minimum).Minimum
$ramOk      = $ramMhz -ge ($ExpectedRamMhz - 50)

$dgReg      = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'
$hvciReg    = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'
$vbsOn      = [int] $dgReg.EnableVirtualizationBasedSecurity -eq 1
$hvciOn     = [int] $hvciReg.Enabled -eq 1

$hiberOn    = [int] (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power').HibernateEnabled -eq 1
$fastBootOn = [int] (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power').HiberbootEnabled -eq 1

$bcd = @{}
if ($script:IsAdmin) {
    foreach ($line in (bcdedit /enum '{current}' 2>$null)) {
        # As chaves do bcdedit nao sao localizadas -- seguro casar por nome.
        if ($line -match '^\s*(nx|hypervisorlaunchtype|vsmlaunchtype)\s+(\S+)') {
            $bcd[$Matches[1]] = $Matches[2]
        }
    }
}

# Get-WindowsOptionalFeature exige elevacao; sem ela devolve nada em silencio.
# State e um enum (FeatureState) onde Disabled = 0, entao testar veracidade
# daria falso justamente no caso desabilitado: comparar com $null.
$whp = if ($script:IsAdmin) {
    $s = (Get-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform).State
    if ($null -ne $s) { [string] $s } else { '(indeterminado)' }
} else { 'n/d (precisa admin)' }

# ---------------------------------------------------------------- saida -----

Write-Host ''
Write-Host '  ============================================================' -ForegroundColor DarkCyan
Write-Host '   Check-VirtHealth  -  SOYO SY-YL B550M ARGB' -ForegroundColor White
Write-Host '  ============================================================' -ForegroundColor DarkCyan
Write-Host "   Boot atual: $($script:BootTime.ToString('dd/MM/yyyy HH:mm:ss'))" -ForegroundColor DarkGray
if (-not $script:IsAdmin) {
    Write-Host '   (sem privilegio: bcdedit e Kernel-Boot nao verificados)' -ForegroundColor DarkYellow
}

Write-Header 'Estado atual'
Write-Check 'Hipervisor ativo'      $(if ($hypervisorUp) { 'sim' } else { 'NAO' }) `
                                    $(if ($hypervisorUp) { 'Good' } else { 'Bad' })
Write-Check 'RAM (XMP)'             "$ramMhz MHz (esperado $ExpectedRamMhz)" `
                                    $(if ($ramOk) { 'Good' } else { 'Bad' })

if ($script:IsAdmin) {
    foreach ($k in 'nx','hypervisorlaunchtype','vsmlaunchtype') {
        $want = @{ nx = 'AlwaysOn'; hypervisorlaunchtype = 'Auto'; vsmlaunchtype = 'Off' }[$k]
        $got  = if ($bcd.ContainsKey($k)) { $bcd[$k] } else { '(ausente)' }
        Write-Check "bcdedit $k" $got $(if ($got -eq $want) { 'Good' } else { 'Warn' })
    }
}

Write-Check 'VBS / Integridade de Memoria' $(if ($vbsOn -or $hvciOn) { 'LIGADO' } else { 'desligado' }) `
                                    $(if ($vbsOn -or $hvciOn) { 'Warn' } else { 'Good' })
Write-Check 'Hibernacao / Fast Startup' $(if ($hiberOn -or $fastBootOn) { 'LIGADO' } else { 'desligado' }) `
                                    $(if ($hiberOn -or $fastBootOn) { 'Warn' } else { 'Good' })
Write-Check 'WHP (VirtualBox/Android)' $whp 'Info'

Write-Header 'Eventos deste boot'
Write-Check 'NX ausente (44)'          $(if ($evNx.Count)     { "$($evNx.Count)x" }     else { 'nenhum' }) $(if ($evNx.Count)     { 'Bad' }  else { 'Good' })
Write-Check 'Hipervisor nao carregou (158)' `
    $(if ($evHvLoad.Count) { "$($evHvLoad.Count)x" } elseif ($script:IsAdmin) { 'nenhum' } else { 'n/d (precisa admin)' }) `
    $(if ($evHvLoad.Count) { 'Bad' } elseif ($script:IsAdmin) { 'Good' } else { 'Info' })
Write-Check 'VSM falhou na fase 0 (124)'    $(if ($evVsm.Count)    { "$($evVsm.Count)x" }    else { 'nenhum' }) $(if ($evVsm.Count)    { 'Warn' } else { 'Good' })
$prevEnd =
    if     (-not $evDirty.Count)      { 'nao' }
    elseif ($prevWasCrash -eq $true)  { 'QUEDA em uso (sem pedido)' }
    elseif ($prevWasCrash -eq $false) { 'travou no desligamento' }
    else                              { 'sim (tipo indeterminado)' }
Write-Check 'Sessao anterior terminou mal (41)' $prevEnd $(if ($evDirty.Count) { 'Warn' } else { 'Good' })

# ------------------------------------------------------------- veredito ----

Write-Host ''
Write-Host '  ============================================================' -ForegroundColor DarkCyan

if ($hypervisorUp) {
    Write-Host '   [OK] Hipervisor ativo. Docker e WSL2 devem funcionar.' -ForegroundColor Green
    if ($vbsOn -or $hvciOn) {
        Write-Host '        Mas o VBS voltou a ligar. Refaca a blindagem da Etapa 5' -ForegroundColor Yellow
        Write-Host '        antes que ele cause tela preta no proximo boot.' -ForegroundColor Yellow
    }
    if ($hiberOn -or $fastBootOn) {
        Write-Host '        Fast Startup/hibernacao voltaram: rode  powercfg /h off' -ForegroundColor Yellow
    }
}
elseif (-not $ramOk) {
    Write-Host '   [BIOS] O XMP caiu junto com o NX -- a BIOS resetou de verdade.' -ForegroundColor Red
    Write-Host ''
    Write-Host '   Va na BIOS (DEL) e reponha:' -ForegroundColor White
    Write-Host '     Advanced > CPU Configuration > NX Mode   = Enabled' -ForegroundColor Gray
    Write-Host '     Advanced > CPU Configuration > SVM Mode  = Enabled' -ForegroundColor Gray
    Write-Host '     OC > Memory Overclock > XMP              = Profile 1' -ForegroundColor Gray
}
else {
    Write-Host '   [ACAO] Hipervisor nao subiu, mas o XMP esta intacto:' -ForegroundColor Yellow
    Write-Host '          a BIOS NAO resetou. Nao precisa ir na BIOS.' -ForegroundColor Yellow
    Write-Host ''
    Write-Host '   Faca um ciclo de energia real:' -ForegroundColor White
    Write-Host '     1. shutdown /s /t 0' -ForegroundColor Gray
    Write-Host '     2. Chave da fonte em O (ou tire da tomada)' -ForegroundColor Gray
    Write-Host '     3. Espere 30 segundos' -ForegroundColor Gray
    Write-Host '     4. Chave em I, ligue no botao' -ForegroundColor Gray
    Write-Host ''
    Write-Host '   Se depois disso ainda falhar, ai sim va na BIOS.' -ForegroundColor DarkGray
}
Write-Host '  ============================================================' -ForegroundColor DarkCyan

# -------------------------------------------------------------- historico --

if ($History) {
    Write-Header 'Historico de sessoes'

    # O Provider importa: o Id 12 tambem e emitido por Wininit e pelo
    # UserModePowerService, que nao sao boots. Filtrar so por Id conta boot
    # a mais e desalinha o pareamento.
    $all = @(
        Get-WinEvent -FilterHashtable @{ LogName = 'System'
            ProviderName = 'Microsoft-Windows-Kernel-General'; Id = $EVT.OsStart, $EVT.OsShutdown } -ErrorAction SilentlyContinue
        Get-WinEvent -FilterHashtable @{ LogName = 'System'
            ProviderName = 'Microsoft-Windows-Kernel-Power';   Id = $EVT.DirtyBoot } -ErrorAction SilentlyContinue
        Get-WinEvent -FilterHashtable @{ LogName = 'System'
            ProviderName = 'User32';                           Id = $EVT.ShutdownReq } -ErrorAction SilentlyContinue
    ) | Sort-Object TimeCreated

    if (-not $all.Count) {
        Write-Host '  (sem eventos -- log insuficiente)' -ForegroundColor DarkGray
        return
    }

    # Uma sessao vai de um boot ate o desligamento dela. Chegar ao Event 13
    # NAO basta para chamar de limpo: o power-off final pode falhar depois
    # disso, e quem denuncia e o Event 41 do boot SEGUINTE.
    $sessions = @()
    $cur      = $null
    foreach ($e in $all) {
        if ($e.Id -eq $EVT.OsStart) {
            # O boot novo fecha a sessao anterior: e a unica hora conhecida em
            # que ela ja tinha acabado, e serve de limite para procurar o
            # ultimo registro dela.
            if ($cur) { $cur.End = $e.TimeCreated; $sessions += $cur }
            $cur = [pscustomobject]@{
                Boot = $e.TimeCreated; End  = $null; Req       = $null
                Last = $null;          Dead = $false
                Reached13 = $false;    DirtyNext = $false
            }
            continue
        }
        if (-not $cur) { continue }
        switch ($e.Id) {
            $EVT.ShutdownReq { $cur.Req       = $e.TimeCreated }
            $EVT.OsShutdown  { $cur.Reached13 = $true }
            # O 41 e logado no boot atual, mas descreve o desligamento anterior.
            $EVT.DirtyBoot   { if ($sessions.Count) { $sessions[-1].DirtyNext = $true } }
        }
    }
    if ($cur) { $sessions += $cur }

    # A ultima sessao e a que esta rodando agora: ainda nao desligou.
    if ($sessions.Count -le 1) {
        Write-Host '  (historico insuficiente -- so ha a sessao atual)' -ForegroundColor DarkGray
        return
    }
    $sessions = @($sessions[0..($sessions.Count - 2)])

    # Uma queda em uso nao deixa 1074 para datar o fim. O ultimo registro do
    # log antes do boot seguinte e a melhor aproximacao da hora da morte --
    # e mostra se a maquina morreu em uso ou parada, que e o que interessa.
    foreach ($s in $sessions) {
        $s.Dead = (-not $s.Req -and $s.DirtyNext)
        if ($s.Dead -and $s.End) {
            $s.Last = (Get-WinEvent -FilterHashtable @{ LogName = 'System'
                EndTime = $s.End.AddSeconds(-5) } -MaxEvents 1 -ErrorAction SilentlyContinue).TimeCreated
        }
    }

    Write-Host ('   {0,-16}  {1,6}  {2}' -f 'Fim da sessao', 'Ativa', 'Resultado') -ForegroundColor DarkGray
    foreach ($s in $sessions) {
        $verdict, $col =
            if     ($s.Dead)           { 'QUEDA em uso (sem pedido de desligamento)', 'Red' }
            elseif (-not $s.Req)       { '(sem registro)',                            'DarkGray' }
            elseif (-not $s.Reached13) { 'TRAVOU (nao chegou a desligar)',             'Red' }
            elseif ($s.DirtyNext)      { 'TRAVOU no power-off final',                  'Red' }
            else                       { 'limpo',                                      'Green' }

        # O ~ avisa que a hora e inferida do ultimo evento, nao registrada.
        $when, $mark = if     ($s.Req)  { $s.Req,  ' ' }
                       elseif ($s.Last) { $s.Last, '~' }
                       else             { $s.Boot, '?' }

        $up = if ($when -gt $s.Boot) {
            '{0,5:0.0}h' -f (New-TimeSpan -Start $s.Boot -End $when).TotalHours
        } else { '     -' }

        Write-Host ('  {0}{1}  {2}  {3}' -f
            $mark, $when.ToString('dd/MM/yyyy HH:mm'), $up, $verdict) -ForegroundColor $col
    }

    # Os dois modos de falha tem causas diferentes -- somar tudo num numero so
    # esconde justamente a informacao util, que e qual deles esta acontecendo
    # agora. Ver os "Dois problemas diferentes" no README.
    $hung  = @($sessions | Where-Object { $_.Req -and (-not $_.Reached13 -or $_.DirtyNext) }).Count
    $crash = @($sessions | Where-Object { $_.Dead }).Count
    $clean = @($sessions | Where-Object { $_.Req -and $_.Reached13 -and -not $_.DirtyNext }).Count

    Write-Host ''
    Write-Host ('  {0,3}  limpos' -f $clean) -ForegroundColor $(if ($clean) { 'Green' } else { 'DarkGray' })
    Write-Host ('  {0,3}  travados no desligamento' -f $hung)  -ForegroundColor $(if ($hung)  { 'Yellow' } else { 'DarkGray' })
    Write-Host ('  {0,3}  quedas em uso' -f $crash)            -ForegroundColor $(if ($crash) { 'Red' }    else { 'DarkGray' })
    Write-Host ("       de $($sessions.Count) sessoes") -ForegroundColor DarkGray

    # O total acumula meses e esconde mudancas recentes: foi olhando so as
    # ultimas sessoes que ficou visivel que os travamentos de desligamento
    # pararam e as quedas em uso comecaram.
    $n = [Math]::Min(10, $sessions.Count)
    $recent = @($sessions[($sessions.Count - $n)..($sessions.Count - 1)])
    $rHung  = @($recent | Where-Object { $_.Req -and (-not $_.Reached13 -or $_.DirtyNext) }).Count
    $rCrash = @($recent | Where-Object { $_.Dead }).Count
    Write-Host ''
    Write-Host ("  Ultimas $n sessoes: $($n - $rHung - $rCrash) limpas, $rHung travadas, $rCrash quedas em uso") -ForegroundColor White

    if ($hung) {
        Write-Host '  Travamento de desligamento -> secao "Travamento de desligamento" no README.' -ForegroundColor DarkGray
    }
    if ($crash) {
        Write-Host '  Queda em uso -> secao "Congelamento com o PC ocioso" no README.' -ForegroundColor DarkGray
    }
}
