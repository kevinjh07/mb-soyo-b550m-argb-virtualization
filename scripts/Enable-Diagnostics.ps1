<#
.SYNOPSIS
    Liga a instrumentacao necessaria para identificar o travamento de
    desligamento e o congelamento com o PC ocioso. Exige Administrador.
    ALTERA o sistema.

.DESCRIPTION
    O diagnostico original esbarrou em quatro limitacoes:

      1. VerboseStatus desligado -- a tela de desligamento nao diz o que esta
         travando, so mostra "Desligando...".
      2. Logs pequenos demais -- Diagnostics-Performance e Kernel-Boot tinham
         1 MB (17 e 30 registros). O log System, mesmo com 20 MB, nao guardava
         nem um dia. Para um problema intermitente isso e inutil.
      3. CrashDumpEnabled = 3 (minidump). O minidump do 0x133 nao guarda a
         lista de modulos em formato utilizavel, entao nao da para nomear o
         driver culpado sem um dump de kernel.
      4. Pagefile pequeno demais para o despejo. O despejo automatico escreve
         no pagefile, e um pagefile menor que o necessario faz o volmgr
         registrar o Event 46 ("Falha na inicializacao do despejo de memoria")
         no boot: o dump prometido nunca sai. Nesta maquina eram 4864 MB para
         32 GB de RAM. O -FullDump agora cria um arquivo de despejo dedicado,
         que contorna o problema sem mexer no pagefile.

    Todas as mudancas sao reversiveis com -Revert.

.PARAMETER FullDump
    Muda o tipo de despejo para "Automatico" (dump de kernel) em vez de
    minidump, e cria o arquivo de despejo dedicado que garante que ele saia.
    E o que permite ao WinDbg nomear o driver no !analyze -v.
    Custa espaco em disco: o arquivo dedicado e dimensionado pela RAM.

.PARAMETER CrashKey
    Liga o CrashOnCtrlScroll: durante um congelamento, Ctrl direito +
    ScrollLock duas vezes forca um bugcheck com dump.

    E o unico instrumento que serve para o congelamento com o PC ocioso
    (Problema 3 do README), que trava sem gerar bugcheck nenhum e portanto
    nao deixa dump para analisar. Depende do teclado ainda responder, o que
    num congelamento duro pode nao acontecer -- mas e barato tentar.

    Use junto com -FullDump: sem o despejo configurado, o bugcheck forcado
    tambem nao gera arquivo. Exige reiniciar para valer.

.PARAMETER Revert
    Desfaz tudo, voltando aos valores originais.

.EXAMPLE
    .\Enable-Diagnostics.ps1

.EXAMPLE
    .\Enable-Diagnostics.ps1 -FullDump

.EXAMPLE
    .\Enable-Diagnostics.ps1 -FullDump -CrashKey

.EXAMPLE
    .\Enable-Diagnostics.ps1 -Revert
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [switch] $FullDump,
    [switch] $CrashKey,
    [switch] $Revert
)

$ErrorActionPreference = 'Stop'

$isAdmin = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host ''
    Write-Host '  Este script precisa de Administrador.' -ForegroundColor Red
    Write-Host '  Abra o PowerShell como Administrador e rode de novo.' -ForegroundColor Gray
    Write-Host ''
    exit 1
}

$CONTROL = 'HKLM:\SYSTEM\CurrentControlSet\Control'
$CRASH   = 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl'

# O VerboseStatus e lido daqui, e so daqui. Uma versao anterior deste script
# gravava em $CONTROL, que o Windows nao le para esse fim: o valor entrava sem
# erro nenhum e o recurso continuava desligado. $CONTROL_LEGACY existe so para
# o -Revert limpar quem rodou aquela versao.
$POLICY         = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
$CONTROL_LEGACY = $CONTROL

# Nome do log -> tamanho alvo em bytes
$LOGS = [ordered]@{
    'System'                                                 = 64MB
    'Microsoft-Windows-Diagnostics-Performance/Operational'   = 16MB
    'Microsoft-Windows-Kernel-Boot/Operational'               = 16MB
}

$DEFAULTS = @{
    SystemLog   = 20MB
    SmallLog    = 1MB
    MiniCount   = 5
    DumpMini    = 3   # small memory dump
    DumpAuto    = 7   # automatic memory dump
}

$DEDICATED = 'C:\dedicateddump.sys'

# Os dois drivers de teclado que implementam o CrashOnCtrlScroll: kbdhid para
# USB, i8042prt para PS/2. Escrever nos dois e inofensivo -- a chave so tem
# efeito no driver que realmente atende o teclado em uso.
$KBD = @(
    'HKLM:\SYSTEM\CurrentControlSet\Services\kbdhid\Parameters'
    'HKLM:\SYSTEM\CurrentControlSet\Services\i8042prt\Parameters'
)

# Sob -WhatIf os cmdlets nao aplicam nada, entao a mensagem tem que dizer
# "faria" em vez de "fez" -- senao a saida do dry-run mente.
function Write-Applied {
    param([string] $Text)
    if ($WhatIfPreference) {
        Write-Host ("  ? {0}   (dry-run)" -f $Text) -ForegroundColor DarkYellow
    }
    else {
        Write-Host ("  + {0}" -f $Text) -ForegroundColor Green
    }
}

function Set-LogSize {
    param([string] $Name, [long] $Bytes)
    try {
        $log = Get-WinEvent -ListLog $Name -ErrorAction Stop
        $from = [int] ($log.MaximumSizeInBytes / 1MB)
        $to   = [int] ($Bytes / 1MB)

        if ($log.MaximumSizeInBytes -eq $Bytes) {
            Write-Host ("  = {0,-52} ja em {1} MB" -f $Name, $to) -ForegroundColor DarkGray
            return
        }
        # SaveChanges() e metodo .NET: nao herda -WhatIf, precisa do guard manual.
        if ($PSCmdlet.ShouldProcess($Name, "tamanho $from MB -> $to MB")) {
            $log.MaximumSizeInBytes = $Bytes
            $log.SaveChanges()
            Write-Host ("  + {0,-52} {1} -> {2} MB" -f $Name, $from, $to) -ForegroundColor Green
        }
        else {
            Write-Host ("  ? {0,-52} {1} -> {2} MB" -f $Name, $from, $to) -ForegroundColor DarkYellow
        }
    }
    catch {
        Write-Host ("  ! {0,-52} falhou: {1}" -f $Name, $_.Exception.Message) -ForegroundColor Yellow
    }
}

# O tamanho segue a regra pratica da MS para despejo de kernel: metade da RAM
# costuma sobrar, com piso de 8 GB para maquinas pequenas e teto de 32 GB para
# nao torrar disco a toa. O MEMORY.DMP real desta maquina tinha 2,2 GB.
function Get-DedicatedDumpSizeMB {
    $ram  = [double] (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
    $want = [Math]::Min([Math]::Max($ram / 2, [double] 8GB), [double] 32GB)
    [int] ($want / 1MB)
}

function Set-DedicatedDump {
    $sizeMB = Get-DedicatedDumpSizeMB
    $freeMB = [int] ((Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'").FreeSpace / 1MB)

    # Reservar o arquivo sem espaco sobrando trocaria um dump que nao sai por
    # um disco cheio, que e pior. Melhor recusar e dizer o porque.
    if ($freeMB -lt ($sizeMB + 10240)) {
        Write-Host ("  ! Espaco insuficiente em C: para o despejo dedicado" ) -ForegroundColor Yellow
        Write-Host ("    precisa de {0} MB + 10 GB de folga, ha {1} MB livres." -f $sizeMB, $freeMB) -ForegroundColor Gray
        Write-Host  '    Libere espaco ou aumente o pagefile manualmente.' -ForegroundColor Gray
        return
    }

    Set-ItemProperty -Path $CRASH -Name DedicatedDumpFile -Value $DEDICATED -Type String
    Set-ItemProperty -Path $CRASH -Name DumpFileSize      -Value $sizeMB    -Type DWord
    Write-Applied ('Despejo dedicado em {0} ({1} MB)' -f $DEDICATED, $sizeMB)

    # Mostrar o pagefile explica por que o arquivo dedicado e necessario: e o
    # numero que produzia o Event 46.
    $pf = Get-CimInstance Win32_PageFileUsage | Select-Object -First 1
    if ($pf) {
        Write-Host ('    (pagefile atual: {0} MB -- pequeno demais para o despejo)' -f $pf.AllocatedBaseSize) -ForegroundColor DarkGray
    }
}

Write-Host ''
if ($Revert) {
    Write-Host '  Revertendo instrumentacao' -ForegroundColor Cyan
    Write-Host '  -------------------------' -ForegroundColor DarkGray

    # Set-/Remove-ItemProperty ja suportam -WhatIf: o parametro se propaga
    # sozinho a partir do CmdletBinding, sem guard manual.
    Remove-ItemProperty -Path $POLICY         -Name verbosestatus -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path $CONTROL_LEGACY -Name VerboseStatus -ErrorAction SilentlyContinue
    Write-Applied 'verbosestatus removido (inclusive a chave errada da versao anterior)'

    Set-LogSize -Name 'System' -Bytes $DEFAULTS.SystemLog
    Set-LogSize -Name 'Microsoft-Windows-Diagnostics-Performance/Operational' -Bytes $DEFAULTS.SmallLog
    Set-LogSize -Name 'Microsoft-Windows-Kernel-Boot/Operational' -Bytes $DEFAULTS.SmallLog

    Set-ItemProperty -Path $CRASH -Name CrashDumpEnabled -Value $DEFAULTS.DumpMini  -Type DWord
    Set-ItemProperty -Path $CRASH -Name MinidumpsCount   -Value $DEFAULTS.MiniCount -Type DWord
    Write-Applied 'Despejo de volta para minidump (5 arquivos)'

    # Ler o caminho antes de apagar a chave: so removemos o arquivo que o
    # proprio script criou, nunca um caminho que alguem tenha customizado.
    $dumpPath = (Get-ItemProperty -Path $CRASH -Name DedicatedDumpFile -ErrorAction SilentlyContinue).DedicatedDumpFile
    Remove-ItemProperty -Path $CRASH -Name DedicatedDumpFile -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path $CRASH -Name DumpFileSize      -ErrorAction SilentlyContinue
    Write-Applied 'Despejo dedicado desconfigurado'

    if ($dumpPath -eq $DEDICATED -and (Test-Path $DEDICATED)) {
        # O arquivo fica em uso pelo kernel ate o proximo boot; falhar aqui e
        # esperado e nao e erro.
        try {
            Remove-Item $DEDICATED -Force -ErrorAction Stop
            Write-Applied ('{0} apagado' -f $DEDICATED)
        }
        catch {
            Write-Host ('  ! {0} em uso; apague depois de reiniciar.' -f $DEDICATED) -ForegroundColor Yellow
        }
    }

    foreach ($k in $KBD) {
        Remove-ItemProperty -Path $k -Name CrashOnCtrlScroll -ErrorAction SilentlyContinue
    }
    Write-Applied 'CrashOnCtrlScroll removido'

    Write-Host ''
    Write-Host '  Reverta concluida. Reinicie para aplicar o VerboseStatus.' -ForegroundColor Gray
    Write-Host ''
    exit 0
}

Write-Host '  Habilitando instrumentacao' -ForegroundColor Cyan
Write-Host '  --------------------------' -ForegroundColor DarkGray

# 1. VerboseStatus: mostra qual servico/componente esta segurando o desligamento.
# O DisableStatusMessages, se presente, vence o VerboseStatus -- entao sai fora.
Set-ItemProperty -Path $POLICY -Name verbosestatus -Value 1 -Type DWord
Remove-ItemProperty -Path $POLICY -Name DisableStatusMessages -ErrorAction SilentlyContinue
Write-Applied 'verbosestatus = 1  (mensagens detalhadas no desligamento)'

# 2. Retencao de log
Write-Host ''
foreach ($name in $LOGS.Keys) { Set-LogSize -Name $name -Bytes $LOGS[$name] }

# 3. Guardar mais minidumps -- eles sao pequenos e o problema e intermitente
Write-Host ''
Set-ItemProperty -Path $CRASH -Name MinidumpsCount -Value 50 -Type DWord
Write-Applied 'MinidumpsCount = 50  (era 5)'

if ($FullDump) {
    Set-ItemProperty -Path $CRASH -Name CrashDumpEnabled -Value $DEFAULTS.DumpAuto -Type DWord
    Write-Applied 'CrashDumpEnabled = 7 (despejo automatico de kernel)'
    Set-DedicatedDump
    Write-Host '    O proximo 0x133 vai gerar C:\Windows\MEMORY.DMP, que o' -ForegroundColor DarkGray
    Write-Host '    WinDbg consegue analisar com !analyze -v.' -ForegroundColor DarkGray
}
else {
    Write-Host '  = CrashDumpEnabled inalterado (minidump).' -ForegroundColor DarkGray
    Write-Host '    Use -FullDump para conseguir nomear o driver do 0x133.' -ForegroundColor DarkGray
}

# 5. CrashOnCtrlScroll: o unico jeito de tirar dump de um congelamento que nao
#    gera bugcheck sozinho.
if ($CrashKey) {
    Write-Host ''
    foreach ($k in $KBD) {
        if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
        Set-ItemProperty -Path $k -Name CrashOnCtrlScroll -Value 1 -Type DWord
    }
    Write-Applied 'CrashOnCtrlScroll = 1  (kbdhid e i8042prt)'
    Write-Host '    Durante um congelamento: Ctrl DIREITO + ScrollLock 2x.' -ForegroundColor DarkGray
    if (-not $FullDump) {
        Write-Host '  ! Sem -FullDump o bugcheck forcado nao gera dump util.' -ForegroundColor Yellow
    }
}

Write-Host ''
if ($WhatIfPreference) {
    Write-Host '  Dry-run: nada foi alterado. Rode sem -WhatIf para aplicar.' -ForegroundColor DarkYellow
}
else {
    Write-Host '  Pronto. O VerboseStatus so vale a partir do proximo boot.' -ForegroundColor White
    Write-Host ''
    Write-Host '  No proximo travamento de desligamento, anote o que a tela mostrar' -ForegroundColor Gray
    Write-Host '  em "Desligando..." -- e o componente que esta segurando.' -ForegroundColor Gray
    if ($CrashKey) {
        Write-Host ''
        Write-Host '  Num congelamento com o PC ocioso, tente Ctrl DIREITO + ScrollLock 2x' -ForegroundColor Gray
        Write-Host '  antes de cortar a energia: e a unica chance de sair dump.' -ForegroundColor Gray
    }
}
Write-Host ''
