# Guia: Docker + Virtualização + RAM 3200 na SOYO SY-YL B550M ARGB

![Motherboard](https://img.shields.io/badge/Motherboard-SOYO_SY--YL_B550M_ARGB-blue)
![OS](https://img.shields.io/badge/OS-Windows_11-0078D4)
![License](https://img.shields.io/badge/License-MIT-yellow.svg)

Guia de configuração para habilitar Docker Desktop (WSL2 / Hyper-V), virtualização (SVM),
NX Mode e memória a 3200 MHz nesta placa-mãe específica. Escrito depois de resolver, na
marra, o problema de "Falha na inicialização do hipervisor" (Event ID 44).

> **Instalação limpa:** vá para [Setup do zero](#setup-do-zero-instalação-limpa).
>
> **Funcionava e parou:** rode [`Check-VirtHealth.ps1`](#diagnóstico-rápido) antes de qualquer
> outra coisa. Ele diz em 2 segundos se você precisa da BIOS ou só de um ciclo de energia —
> e na maioria das vezes é só o ciclo de energia.

---

## Hardware de referência

Este guia foi validado neste conjunto. Coisas podem mudar em outras revisões de BIOS/CPU.

| Componente | Valor |
|---|---|
| Placa-mãe | SOYO **SY-YL B550M ARGB** (Mother Board Name: `SY-YL B550M ARGB`) |
| BIOS | AMI, Core 5.17 — Project Version `AB5N1 0.03` (Build 12/06/2025) |
| Interface BIOS | Version 2.22.1286 (C) 2025 AMI |
| CPU | AMD Ryzen 7 5700X (também validado com Ryzen 5 5600) |
| AGESA | ComboAm4v2PI 1.2.0.Ca |
| RAM | 2×16 GB DDR4 genérica (SPD sem fabricante/PN), base JEDEC 2667, XMP 3200 MHz @ 1.35V |
| GPU | AMD RX 9060 XT (o problema também ocorria com NVIDIA — ver [causa raiz](#travamento-de-desligamento-a-causa-raiz-do-problema-2)) |
| SO | Windows 11 Pro (25H2, build 26200.x) |

---

## São três problemas diferentes

Este é o ponto que custou mais tempo para entender. Não confunda um com o outro — as causas e
os tratamentos são diferentes:

**Problema 1 — configuração inicial.** Nesta placa o **NX Mode vem DESABILITADO de fábrica**.
Sem ele o hypervisor não sobe e o Docker falha com *"Virtualization support not detected"*,
mesmo com o SVM ligado. E ativar o NX com o VBS do Windows ainda ligado causa tela preta de
boot. Resolve-se uma vez, na ordem certa — é a seção [Setup do zero](#setup-do-zero-instalação-limpa).

**Problema 2 — a quebra que volta sempre.** Depois de configurado, o Docker morre de novo
periodicamente. **A causa não é o VBS ressuscitando, e quase nunca exige mexer na BIOS.**
É consequência de um desligamento que trava e é cortado na força. Ver
[Troubleshooting](#troubleshooting).

**Problema 3 — congelamento com o PC ocioso.** A máquina trava de tela preta enquanto está
bloqueada (Win+L) e sem uso, e só volta com corte de energia. **Não é o Problema 2**: aqui não
existe pedido de desligamento nenhum, a máquina morre em uso. Ver
[Congelamento com o PC ocioso](#congelamento-com-o-pc-ocioso-tela-preta).

> **Como saber qual é o seu:** rode `Check-VirtHealth.ps1 -History`. O placar separa
> `travados no desligamento` (Problema 2) de `quedas em uso` (Problema 3).

---

## Diagnóstico rápido

```powershell
.\scripts\Check-VirtHealth.ps1
```

Somente leitura, não altera nada. Roda sem privilégio, mas como Administrador verifica também
o `bcdedit` e o log `Kernel-Boot`.

Ele termina com um veredito de três estados:

| Veredito | Significa | O que fazer |
|---|---|---|
| `[OK]` | Hipervisor ativo | Nada |
| `[AÇÃO]` | Hipervisor caído, **mas o XMP intacto** | [Ciclo de energia](#o-ciclo-de-energia). Não vá na BIOS. |
| `[BIOS]` | Hipervisor caído **e o XMP caiu junto** | A placa resetou de verdade — aí sim, BIOS |

O critério que separa `[AÇÃO]` de `[BIOS]` é a frequência da RAM. Se o XMP ainda está em 3200,
a BIOS não voltou aos defaults, o NX continua *Enabled* lá, e entrar na BIOS não vai consertar nada.

Use `-History` para ver como cada sessão terminou. O placar separa `travados no desligamento`
(Problema 2) de `quedas em uso` (Problema 3) — é assim que se sabe qual dos dois você tem:

```powershell
.\scripts\Check-VirtHealth.ps1 -History
```

---

## Setup do zero (instalação limpa)

### Etapa 1 — BIOS (antes de instalar/entrar no Windows)

Entre na BIOS com **DEL** e configure:

| Caminho na BIOS | Ajuste |
|---|---|
| `Advanced → CPU Configuration → SVM Mode` | **Enabled** |
| `Advanced → CPU Configuration → NX Mode` | **deixe DISABLED por enquanto** (liga na Etapa 4) |
| `OC → Memory Overclock → XMP` | **Profile 1** (RAM a 3200 MHz) |

`F10` para salvar e sair.

> **Por que deixar o NX desligado agora?** Porque se o Windows subir com VBS ativo + NX ligado,
> ele dá tela preta. Primeiro preparamos o Windows (Etapas 2–3), depois ligamos o NX.

### Etapa 2 — Windows: desligar VBS e preparar virtualização

Abra o **PowerShell como Administrador** e rode, na ordem:

```powershell
# 1. Desliga a Integridade de Memória (VBS) — a principal causa da tela preta de boot
reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v Enabled /t REG_DWORD /d 0 /f

# 2. Desliga o launch do VBS no bootloader
bcdedit /set vsmlaunchtype off

# 3. Garante que o hypervisor inicia junto com o Windows
bcdedit /set hypervisorlaunchtype auto

# 4. Força o NX sempre ligado no lado do bootloader
bcdedit /set nx AlwaysOn

# 5. Mata hibernação E Fast Startup (essencial para o boot frio funcionar)
powercfg /h off
```

Habilitar os recursos de virtualização (necessário em instalação limpa):

```powershell
dism /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
dism /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
wsl --install
```

### Etapa 3 — Desligamento FRIO (não reiniciar)

```powershell
shutdown /s /t 0
```

Espere ~10 segundos e ligue no botão. Ver [o ciclo de energia](#o-ciclo-de-energia) para
entender por que "reiniciar" não serve.

### Etapa 4 — BIOS: agora sim, ligar o NX

Entre na BIOS (DEL) e ligue:

| Caminho na BIOS | Ajuste |
|---|---|
| `Advanced → CPU Configuration → NX Mode` | **Enabled** |
| `Advanced → CPU Configuration → SVM Mode` | confirme **Enabled** |

`F10` → salvar. Deixe o PC fazer o boot frio.

### Etapa 5 — Blindagem permanente (faça uma vez)

No Windows, vá em:

**Segurança do Windows → Segurança do dispositivo → Isolamento de núcleo → Integridade da memória → Desligado**

Trava o VBS desligado pela interface gráfica, para o Windows não reativá-lo após grandes updates.

### Etapa 6 — Verificação

```powershell
.\scripts\Check-VirtHealth.ps1
docker run hello-world
```

No Docker Desktop, confirme em **Settings → General** que **"Use WSL 2 based engine"** está marcado.

---

## Bloco único (copiar e colar)

Para instalação limpa. Rode como Administrador, depois `shutdown /s /t 0` e ligue o NX na BIOS.

```powershell
reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v Enabled /t REG_DWORD /d 0 /f
bcdedit /set vsmlaunchtype off
bcdedit /set hypervisorlaunchtype auto
bcdedit /set nx AlwaysOn
powercfg /h off
dism /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
dism /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
wsl --install
shutdown /s /t 0
```

---

## O ciclo de energia

Existem três níveis de "desligar", e só o terceiro força um POST realmente frio:

| | O que acontece | Serve? |
|---|---|---|
| **Reiniciar** | O CPU nunca perde energia. Sem POST completo. | Não |
| **Desligar** (`shutdown /s`) | O Windows sai, mas a fonte segue entregando **+5VSB**: placa, chipset e PSP continuam energizados. | Às vezes |
| **Cortar a energia** | Chave da fonte em `O` (ou tirar da tomada), ~30s para drenar, e ligar. | Sim |

Quando o PC está "desligado" no padrão ATX, ele não está sem energia — está em standby. É por
isso que ele acorda pelo teclado e que o LED da placa continua aceso. Esse estado residual é
exatamente onde mora o problema: a informação de NX que o Windows lê vem do handoff do firmware
no POST, e depois de um corte na força seguido de religa rápida esse handoff sai errado.

O `powercfg /h off` é a versão *em software* da mesma ideia — mata o Fast Startup, que faz o
Windows hibernar o kernel em vez de desligar. Necessário, mas não substitui o corte físico,
porque não desenergiza a placa.

**Na prática:** `shutdown /s /t 0` → chave da fonte em `O` → conta até 30 → chave em `I` → ligar.

---

## Troubleshooting

### O Docker parou de funcionar (caso mais comum)

**Não comece pela BIOS.** Rode primeiro:

```powershell
.\scripts\Check-VirtHealth.ps1
```

Se o veredito for `[AÇÃO]` — hipervisor caído mas XMP intacto — faça só o
[ciclo de energia](#o-ciclo-de-energia). A BIOS não está errada.

Se for `[BIOS]`, aí sim a placa resetou aos defaults; reponha NX, SVM e XMP conforme as
[Etapas 1 e 4](#etapa-1--bios-antes-de-instalarentrar-no-windows).

<details>
<summary><b>Por que a BIOS quase nunca é o problema — a evidência</b></summary>

Numa sessão de diagnóstico com os logs reais desta máquina:

- O `bcdedit` estava **intacto** (`nx AlwaysOn`, `hypervisorlaunchtype Auto`, `vsmlaunchtype Off`)
  mesmo depois de várias falhas. Nada os resetou.
- O VBS estava **desligado** o tempo todo (`EnableVirtualizationBasedSecurity = 0`).
- O XMP continuava em **3200 MHz** — ou seja, a BIOS nunca voltou aos defaults.
- Nos boots que falharam, o `Kernel-Boot` registrou `Id=158 BL_LOG_ERROR_OSL_LOAD_HYPERV`
  com `STATUS_INVALID_DEVICE_REQUEST`. Isso vem do `winload.efi`, **antes** do Windows subir.

Consequência prática: **reaplicar `reg add` + `bcdedit` + `powercfg` não conserta nada**, porque
esses valores nunca mudaram. Era placebo. O que resolvia era o ciclo de energia embutido no
ritual (o toggle NX off → boot → NX on força dois POSTs completos).

~~A correlação foi 100% consistente: todo Event 44 veio depois de um desligamento travado, e
nenhum desligamento limpo produziu Event 44.~~

> **Correção (22/08/2026): essa correlação não se sustentou.** Com mais dados ela se inverteu.
> Nos boots de 17, 18, 19, 20 e 21/08 o `Event 44` apareceu — e **todos os cinco vieram depois
> de desligamentos limpos**, confirmados pelo `-History`. Nos três boots de 22/08 não houve
> `Event 44` nenhum, sendo que dois deles vieram de queda em uso.
>
> O que continua valendo, e é o que importa na prática, é o resto do bloco acima: `bcdedit`,
> VBS e XMP permanecem intactos, então **reaplicá-los não conserta nada** e o ciclo de energia
> é o que resolve. O que caiu foi só a explicação de *por que* o `Event 44` aparece — segue em
> aberto.

</details>

### Travamento de desligamento (a causa raiz do Problema 2)

Nesta máquina, **14 de 35 desligamentos travaram**. Para medir:

```powershell
.\scripts\Check-VirtHealth.ps1 -History
```

Ele separa os modos de falha, que têm causas diferentes:

| Resultado | O que aconteceu | Problema |
|---|---|---|
| `TRAVOU (não chegou a desligar)` | Pedido (`1074`) registrado, mas nunca chegou ao `Event 13` | 2 |
| `TRAVOU no power-off final` | Chegou ao `Event 13`, mas o boot seguinte logou `Event 41` | 2 |
| `QUEDA em uso (sem pedido de desligamento)` | Sem `1074` — ninguém mandou desligar | 3 |

A hora marcada com `~` no placar é **inferida** do último evento do log, não registrada: uma
queda em uso não deixa pedido de desligamento para datar o fim. A coluna `Ativa` diz há quanto
tempo a sessão estava de pé — é o que denuncia queda com a máquina parada.

> **Nesta máquina os travamentos de desligamento pararam em 16/08/2026.** De 16 a 21/08 foram
> seis desligamentos limpos seguidos, logo após a instalação do **KB5121003** (16/08). Não há
> prova de causalidade — só a coincidência de datas. O que apareceu no lugar foi o Problema 3.

> **Chegar ao `Event 13` não significa desligamento limpo.** O `13` é registrado quando o SO
> *começa* a desligar; o power-off final vem depois, e é lá que esta placa falha. Quem denuncia
> é o `Event 41` do boot **seguinte**. Uma versão anterior deste script classificava esses casos
> como limpos e subestimava o problema.

Para investigar, ligue a instrumentação (exige Administrador):

```powershell
.\scripts\Enable-Diagnostics.ps1 -FullDump
```

Isso liga o `VerboseStatus` (a tela de desligamento passa a dizer **qual** componente está
segurando, em vez de só "Desligando..."), aumenta a retenção dos logs e muda o despejo para
dump de kernel — com arquivo de despejo dedicado, porque só mudar o `CrashDumpEnabled` não
basta se o pagefile for pequeno demais (ver
[instrumentar](#testes-do-mais-barato-ao-mais-caro)).

#### Primeiro, elimine metade do espaço de busca

Antes de suspeitar de qualquer software, pergunte: **o problema sobreviveu a quê?**

Nesta máquina ele atravessou uma troca de GPU (NVIDIA RTX 5050 → AMD RX 9060 XT) e **duas
instalações limpas do Windows**. Isso descarta de uma vez o driver de vídeo, sujeira de driver,
deriva de registro e qualquer teoria de estado acumulado do sistema. Sobra o que não mudou:
placa-mãe e firmware, CPU, RAM, fonte, armazenamento, e o Hyper-V/WSL2 que você sempre instala.

Esse raciocínio vale mais que qualquer log. Faça-o primeiro.

#### Causa identificada nesta máquina: o stack GPIO da AMD

Dois bugchecks `0x133` (DPC_WATCHDOG_VIOLATION) foram capturados, e a pilha do dump de kernel
mostra a cadeia:

```
rsp+0x00020  ntoskrnl.exe+0xfc53c8   <- a rotina da DPC do bugcheck (param3)
rsp+0x00558  amdgpio2.sys+0x93c0     <- driver GPIO da AMD
rsp+0x00a40  msgpioclx.sys+0x13420   <- extensao de classe GPIO da Microsoft
rsp+0x00a70  msgpioclx.sys+0x1287a
rsp+0x00aa0  Wdf01000.sys+0x48ae6    <- framework KMDF
```

Uma DPC do controlador GPIO não termina, o watchdog dispara, e o desligamento morre. O GPIO
participa justamente do tratamento de eventos ACPI na transição para S5 — por isso falha no
desligamento e não durante o uso.

Duas coisas sustentam a leitura:

- O endereço do `param3` do bugcheck aparece em `rsp+0x20`, no topo da pilha. Confirma que é a
  pilha certa, não sobra de frames antigos.
- Os dois travamentos têm o **mesmo offset** `+0xFC53C8` dentro do ntoskrnl — só a base muda,
  por KASLR. Mesmo caminho de código nas duas vezes.

**Correção a testar:** o `amdgpio2` vem do pacote de chipset da AMD e costuma ter uma versão
anterior guardada no DriverStore. Reverta em *Gerenciador de Dispositivos → Dispositivos de
sistema → **AMD GPIO Controller** (`ACPI\AMDI0030`) → Propriedades → Driver → Reverter Driver*,
use a máquina alguns dias e compare o placar do `-History`.

```powershell
# Versoes de GPIO instaladas e qual esta em uso
Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceName -match 'GPIO' |
  Select-Object DeviceName, DriverVersion, DriverDate, InfName
Get-CimInstance Win32_SystemDriver | Where-Object Name -match 'gpio' |
  Select-Object Name, State, PathName
```

> **Cuidado com um detalhe que engana:** pode haver cópias antigas de `amdgpio2.sys` em
> `C:\Windows\System32\drivers\` que **não** são as carregadas. O serviço aponta para o
> DriverStore — confira o `PathName` do serviço, não o arquivo em `System32\drivers`.

#### Como achar o driver no dump

Depois de `Enable-Diagnostics.ps1 -FullDump`, o próximo bugcheck gera `C:\Windows\MEMORY.DMP`.

O caminho normal é o **WinDbg** (grátis na Microsoft Store): abra o dump e rode `!analyze -v`.
Com símbolos ele nomeia a função, não só o módulo.

Se o WinDbg não estiver disponível, dá para chegar ao módulo culpado lendo o dump direto. O
essencial:

- O cabeçalho traz `DirectoryTableBase` (`0x10`), `PsLoadedModuleList` (`0x20`), o código do
  bugcheck (`0x38`) e os quatro parâmetros (`0x40`).
- Dumps modernos usam o formato **bitmap**: em `0x2000` há a assinatura `SDMPDUMP`, e as páginas
  presentes são indicadas por um bitmap de PFNs. O deslocamento de uma página no arquivo é a
  posição ordinal do seu bit, não o endereço físico.
- Com o `DirectoryTableBase` dá para traduzir endereços virtuais pelas tabelas de página de 4
  níveis (tratando páginas grandes de 1 GB e 2 MB) e percorrer o `PsLoadedModuleList` para
  mapear endereço → módulo.
- Varrer a pilha do `CONTEXT` (offset `0x348` no cabeçalho; `Rsp` em `+0x98`) e resolver cada
  valor contra a lista de módulos dá uma pilha aproximada, suficiente para atribuir o culpado.

O sinal de que a pilha é a certa: o **`param3` do bugcheck aparece no topo dela**. Se não
aparecer, você está olhando frames obsoletos e a atribuição não vale.

#### Se não for o seu caso, na ordem

1. **Teardown do WSL2/Hyper-V.** Teste `wsl --shutdown` antes de desligar.
2. **Instabilidade de RAM com o hypervisor ligado.** Desligue o XMP, deixe em JEDEC e compare o
   placar. `Speed` é a base JEDEC do SPD e `ConfiguredClockSpeed` é o que está rodando; se o
   segundo é maior, você está em overclock.
   > Ausência de erros em **WHEA não inocenta a RAM**: memória não-ECC de consumo não reporta
   > erro de bit por esse caminho.
3. **Fonte.** Explicaria travamento na transição de energia. Só testável com uma sobressalente.
4. **Firmware da placa.** Esta BIOS falha em gravar a variável UEFI `SBAT` em *todo* boot
   (`Kernel-Boot Id=292`) e não suporta **nenhum** estado de suspensão — nem S3. Uma interrupção
   GPIO mal declarada nas tabelas ACPI seria a causa de fundo do item anterior, mas não há
   utilitário de flash na interface.

> **Não perca tempo com serviços de usuário.** O `WaitToKillServiceTimeout` desta máquina é de
> 5 segundos. Um travamento de vários minutos não pode ser um serviço em modo usuário — é
> driver ou hardware, em modo kernel.

> **Driver de vídeo: descartado aqui, mas verifique no seu caso.** Se os travamentos começaram
> logo depois de uma atualização de driver, o rollback é um teste de um clique. Cuidado com um
> falso positivo: **numa instalação recente do Windows todos os drivers têm a mesma data**, então
> "o driver foi instalado pouco antes do problema" não significa nada. E ver dois pacotes do
> mesmo driver no DriverStore é normal — o Windows retém a versão anterior de propósito.

### Congelamento com o PC ocioso (tela preta)

Sintoma: você bloqueia a tela (Win+L), sai, e ao voltar a máquina está congelada com tela preta.
Não responde a nada e só volta cortando a energia. O boot seguinte frequentemente também falha —
aí vale o [ciclo de energia](#o-ciclo-de-energia).

**Não confunda com o [travamento de desligamento](#travamento-de-desligamento-a-causa-raiz-do-problema-2).**
A diferença é objetiva e está no log:

| | Travamento de desligamento | Congelamento com o PC ocioso |
|---|---|---|
| `1074` (pedido de desligamento) | presente | **ausente** |
| `Event 13` (SO desligando) | presente ou não | **ausente** |
| Como o `-History` classifica | `TRAVOU ...` | `QUEDA em uso` |

Se não há `1074`, ninguém mandou desligar: a máquina morreu em uso. Todo o roteiro do Problema 2
(dump de desligamento, `VerboseStatus`, teardown do WSL2) não se aplica aqui.

#### O que os logs dizem

Os dois congelamentos de 22/08/2026 nesta máquina:

| | Congelamento 1 | Congelamento 2 |
|---|---|---|
| Último evento antes de morrer | 13:10:24 | 14:50:54 |
| Sinal de agonia | — | `7011` WerSvc: timeout de 30 s às 14:52:37 e 14:53:07 |
| Religou em | 14:07:33 | 15:03:27 |
| `Kernel-Power 41` no boot | sim | sim |

**Não houve bugcheck.** O `Event 41` traz `BugcheckCode=0`, `PowerButtonTimestamp=0`,
`SleepInProgress=0`. Sem BSOD, sem dump, sem nada em `C:\Windows\LiveKernelReports`. O kernel
nem chegou na rotina de crash — é congelamento total, e não crash de driver como os `0x133`
de 03 e 07/08.

Para conferir isso no seu caso:

```powershell
Get-WinEvent -FilterHashtable @{LogName='System'; Id=41} -MaxEvents 5 | ForEach-Object {
  $x = [xml]$_.ToXml(); $h = @{}
  $x.Event.EventData.Data | ForEach-Object { $h[$_.Name] = $_.'#text' }
  [pscustomobject]@{ Quando = $_.TimeCreated; Bugcheck = $h['BugcheckCode']
                     PowerBtn = $h['PowerButtonTimestamp']; Sleep = $h['SleepInProgress'] }
} | Format-Table -AutoSize
```

> **`Bugcheck=0` é informação, não ausência de informação.** Quer dizer que o congelamento foi
> duro o bastante para o próprio caminho de crash não rodar. Isso já exclui a família inteira de
> falhas que produzem BSOD — e portanto exclui procurar dump, que não vai existir.

#### O que já está descartado

- **Não é suspensão.** Esta placa não suporta **nenhum** estado de baixo consumo. O
  `powercfg /a` responde S1, S2, S3, hibernação e S0-idle todos com *"o firmware do sistema não
  oferece suporte"*. A máquina não tem como suspender, então não pode travar suspendendo.
- **Não é erro de hardware reportado.** Zero eventos WHEA, zero erros de storage, ambos os SSDs
  em `Healthy`.
- **Não é um aplicativo.** Nada no log de Aplicativo nas horas em volta. E o `WaitToKillServiceTimeout`
  de 5 s já descarta serviço em modo usuário, como no Problema 2.

#### A hipótese principal: a transição de energia do monitor

Como não há suspensão possível e o plano de energia é o "Desempenho Máximo" (disco nunca
desliga, ASPM desligado na tomada), sobra **uma única** transição de energia com o PC bloqueado
e ocioso: **o monitor desligando** — `VIDEOIDLE = 900 s`, 15 minutos. Isso encaixa com o
sintoma de travar depois de ~30 minutos bloqueado.

Confira o que o seu plano faz no ocioso:

```powershell
powercfg /a
powercfg /q SCHEME_CURRENT SUB_VIDEO
powercfg /q SCHEME_CURRENT SUB_DISK
powercfg /q SCHEME_CURRENT SUB_PCIEXPRESS
```

> **Ressalva honesta:** um congelamento duro não deixa rastro, então isto é hipótese, não
> conclusão. O `Kernel-Power 566` que aparece pouco antes dos dois travamentos é evento
> rotineiro (4 a 28 por dia nesta máquina) — ele é só a última coisa logada porque a máquina
> estava ociosa, e **não prova causalidade**. O que é sólido: morreu ociosa e bloqueada, sem
> bugcheck e sem pedido de desligamento.

#### Testes, do mais barato ao mais caro

**1. Eliminar a transição de display.** Um comando, reversível, e decide a hipótese acima:

```powershell
powercfg /setacvalueindex SCHEME_CURRENT SUB_VIDEO VIDEOIDLE 0
powercfg /setactive SCHEME_CURRENT
```

Desligue o monitor pelo botão dele ao sair. Use a máquina uma semana com a mesma rotina e
compare o placar do `-History`. Para reverter, troque `0` por `900`.

**2. Reverter o driver GPIO da AMD.** Vale mesmo tendo sido levantado para o Problema 2: o
GPIO participa do tratamento de eventos ACPI, que é exatamente o que uma transição de energia
de display exercita. Ver [o stack GPIO](#causa-identificada-nesta-máquina-o-stack-gpio-da-amd).

```powershell
Get-CimInstance Win32_PnPEntity | Where-Object Name -match 'GPIO' | ForEach-Object {
  $d = Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceID -eq $_.PnPDeviceID
  [pscustomobject]@{ HWID = $_.PNPDeviceID; Versao = $d.DriverVersion; Data = $d.DriverDate }
}
```

**3. Instrumentar antes do próximo travamento.** Um congelamento que não gera bugcheck não
deixa nada para analisar. O instrumento certo é o `CrashOnCtrlScroll`: com ele ligado, **Ctrl
direito + ScrollLock duas vezes** força um bugcheck com dump durante o travamento — o que
nomearia o driver culpado. Depende do teclado ainda responder, o que num congelamento duro pode
não acontecer, mas é barato tentar.

```powershell
.\scripts\Enable-Diagnostics.ps1 -FullDump -CrashKey
```

O `-CrashKey` liga o `CrashOnCtrlScroll`; o `-FullDump` garante que o bugcheck forçado gere
arquivo. Reinicie para valer. Reverte com `-Revert`.

> **Por que os dois juntos.** Nesta máquina o `CrashDumpEnabled` já era `7` (automático), mas
> com **pagefile de 4864 MB para 32 GB de RAM** — daí o `volmgr Event 46` *"Falha na
> inicialização do despejo de memória"* nos boots. O despejo estava configurado e mesmo assim
> não sairia. O `-FullDump` agora cria um arquivo de despejo dedicado, que contorna o pagefile.

Para conferir como está o seu:

```powershell
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl' |
  Select-Object CrashDumpEnabled, DumpFile, DedicatedDumpFile, DumpFileSize
Get-CimInstance Win32_PageFileUsage | Select-Object Name, AllocatedBaseSize
```

**4. O SSD de boot.** Nesta máquina é um `HS-SSD-FUTURE Lite 1024G`, NVMe econômico sem DRAM.
Drive barato que cai em estado de baixo consumo no ocioso e não volta é causa clássica de
congelamento sem bugcheck que só sai com corte de energia. Fica por último porque os testes
1 e 2 são muito mais baratos, não porque é improvável.

```powershell
Get-Partition -DriveLetter C | Get-Disk | Select-Object FriendlyName, FirmwareVersion, BusType
```

### Tela preta de boot: "Seu dispositivo encontrou um problema" (SrtTrail.txt)

Esse é o cenário do **setup inicial**: VBS ativo colidindo com o NX recém-ligado. Se aparecer
o **Reparo de Inicialização**, recuse — escolha continuar para o Windows. Depois:

1. BIOS → `NX Mode → Disabled` → F10.
2. No Windows, PowerShell Administrador:
   ```powershell
   reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v Enabled /t REG_DWORD /d 0 /f
   bcdedit /set vsmlaunchtype off
   powercfg /h off
   ```
3. [Ciclo de energia](#o-ciclo-de-energia).
4. BIOS → `NX Mode → Enabled` → boot frio.
5. Aplique a [blindagem permanente](#etapa-5--blindagem-permanente-faça-uma-vez).

### RAM não fecha 3200 (volta pra 2667) ou não boota com XMP

Nesta placa o XMP às vezes não "treina" sozinho (o SPD do kit traz um `tRC 74` inflado). Se o
XMP Profile 1 não estabilizar:

- **Não insista em subir voltagem** — falha de treino não se resolve com voltagem de DRAM.
- Vá em `OC → AMD Overclocking → DDR and Infinity Fabric Frequency/Timings` e ajuste **ProcODT**
  (`DRAM Controller Configuration → ProcODT`), testando um por vez: **40 → 43.6 → 36.9 → 48 ohm**.
  Isto resolve a maioria dos "3200 não treina" em AM4.
- Mantenha **Memory Voltage 1.35V**.
- Se nada resolver, aceite **3000 ou 2933** manual — de 2667 pra 2933 já se pega a maior parte do
  ganho, com FCLK 1:1.

> Se você baixar a frequência da RAM permanentemente, ajuste o script:
> `.\scripts\Check-VirtHealth.ps1 -ExpectedRamMhz 2933`. Senão ele vai achar que a BIOS resetou.

> **Atenção:** com o hypervisor ligado, a RAM fica **muito** menos tolerante a instabilidade.
> Uma config "quase estável" que rodava sem Docker pode dar tela preta com o NX ligado.
> Se travar só depois de ligar o NX, teste com a RAM em 2667 para isolar.

### `systeminfo` ainda lista requisitos do Hyper-V

Se aparece o bloco "Requisitos do Hyper-V" com uma lista, o hypervisor **não** subiu. Quando ele
sobe, esse bloco vira "Um hipervisor foi detectado".

---

## VirtualBox e emuladores Android

Com o Hyper-V ligado (obrigatório para WSL2/Docker), ele é dono exclusivo do AMD-V. Outros
hipervisores só funcionam através da **Plataforma do Hipervisor do Windows (WHP)**, que roda
por cima do Hyper-V em vez de brigar por acesso direto.

```powershell
dism /online /enable-feature /featurename:HypervisorPlatform /all /norestart
```

Depois, [ciclo de energia](#o-ciclo-de-energia). Convive sem conflito com Hyper-V, WSL2 e Docker.

**Emulador Android:** no Ryzen, WHP não é opção, é o único caminho — o HAXM da Intel não existe
para AMD. O Android Emulator suporta WHPX oficialmente e roda bem.

**VirtualBox:** funciona sob WHP desde a série 6, com perda de desempenho perceptível. A
alternativa (desligar o Hyper-V para rodar nativo) mataria Docker e WSL2. Se as VMs forem
exigentes, considere migrá-las para o próprio Hyper-V, onde rodam nativas.

> **Alerta:** habilitar o WHP amplia o estrago do problema recorrente. Hoje um boot ruim derruba
> Docker e WSL2; com WHP no jogo derruba também o emulador e o VirtualBox, porque tudo depende do
> mesmo hipervisor subir. Resolva o travamento de desligamento antes de empilhar coisas em cima.

---

## Onde fica cada coisa nesta BIOS (mapa rápido)

| O que | Caminho |
|---|---|
| NX Mode | `Advanced → CPU Configuration → NX Mode` |
| SVM Mode | `Advanced → CPU Configuration → SVM Mode` |
| XMP / RAM 3200 | `OC → Memory Overclock → XMP → Profile 1` |
| Timings / ProcODT | `OC → AMD Overclocking → DDR and Infinity Fabric Frequency/Timings` |
| Memory Voltage | `OC → Memory Voltage` |
| PBO | `OC → AMD Overclocking → Precision Boost Overdrive` |
| IOMMU (para VM/passthrough) | `OC → AMD CBS → NBIO Common Options → IOMMU` |
| Above 4G / Resize BAR | `Advanced → PCI Subsystem Settings` |
| Versão da BIOS | `Main → Project Version` |

---

## Notas honestas sobre esta placa

- A interface da BIOS é enxuta e os menus AGESA vêm "crus" (o XMP aparece dentro de
  *Memory Overclock*, não como "DOCP"; timings ficam no submenu AMD Overclocking).
- **Não existe utilitário de flash de BIOS na interface gráfica.** O flash, se necessário, é feito
  por método externo — confirme que a versão nova é **maior** que a sua (`Main → Project Version`)
  para não arriscar brick à toa.
- **O firmware falha ao gravar variável UEFI em todo boot.** O log registra
  `Kernel-Boot Id=292: "Falha ao atualizar o valor SBAT no FW"` em 100% dos boots, bons e ruins.
  O Windows tenta escrever a variável SBAT na NVRAM e a placa recusa. É evidência independente de
  que o tratamento de variáveis UEFI aqui é frágil — e combina com a placa reportar NX errado
  depois de um corte de energia sujo.
- **A placa não suporta nenhum estado de baixo consumo.** O `powercfg /a` recusa S1, S2, S3,
  hibernação e S0-idle, todos com *"o firmware do sistema não oferece suporte"*. Consequências
  práticas: não adianta procurar bug de suspensão, e a única transição de energia que sobra com
  o PC ocioso é o monitor desligando — ver
  [Congelamento com o PC ocioso](#congelamento-com-o-pc-ocioso-tela-preta).
- **O NX quebrando após troca de CPU** é esperado: a troca reseta a BIOS aos defaults. Esse caso
  é real e o script vai acusar `[BIOS]` (porque o XMP cai junto). É diferente da quebra
  recorrente do dia a dia.
- ARGB (header JARGB): controlado pelo **software da SOYO** — OpenRGB/SignalRGB não reconhecem
  o controlador.

---

## Scripts

| Script | Altera o sistema? | Para quê |
|---|---|---|
| [`Check-VirtHealth.ps1`](scripts/Check-VirtHealth.ps1) | Não | Diagnóstico. Diz se é caso de ciclo de energia ou de BIOS; com `-History`, separa desligamento travado de queda em uso |
| [`Enable-Diagnostics.ps1`](scripts/Enable-Diagnostics.ps1) | **Sim** (reversível com `-Revert`) | Liga `VerboseStatus`, retenção de log e, com `-FullDump`, dump de kernel com arquivo dedicado; com `-CrashKey`, o `CrashOnCtrlScroll` |

Ambos são escritos para Windows PowerShell 5.1 e detectam eventos por **ID + Provider**, nunca
por texto de mensagem — este Windows está em pt-BR e casar por string quebraria em outra
localização.

---

*Documento gerado a partir de sessões reais de troubleshooting. Ajuste conforme sua revisão de
BIOS/CPU mudar.*
