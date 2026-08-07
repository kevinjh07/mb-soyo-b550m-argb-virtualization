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
| GPU | AMD RX 9060 XT (o problema também ocorria com NVIDIA — ver [causa raiz](#travamento-de-desligamento-a-causa-raiz)) |
| SO | Windows 11 Pro (25H2, build 26200.x) |

---

## São dois problemas diferentes

Este é o ponto que custou mais tempo para entender. Não confunda os dois:

**Problema 1 — configuração inicial.** Nesta placa o **NX Mode vem DESABILITADO de fábrica**.
Sem ele o hypervisor não sobe e o Docker falha com *"Virtualization support not detected"*,
mesmo com o SVM ligado. E ativar o NX com o VBS do Windows ainda ligado causa tela preta de
boot. Resolve-se uma vez, na ordem certa — é a seção [Setup do zero](#setup-do-zero-instalação-limpa).

**Problema 2 — a quebra que volta sempre.** Depois de configurado, o Docker morre de novo
periodicamente. **A causa não é o VBS ressuscitando, e quase nunca exige mexer na BIOS.**
É consequência de um desligamento que trava e é cortado na força. Ver
[Troubleshooting](#troubleshooting).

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

Use `-History` para ver quantos desligamentos travaram — é assim que se acompanha a causa raiz:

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

A correlação foi 100% consistente: todo Event 44 veio depois de um desligamento travado, e
nenhum desligamento limpo produziu Event 44.

</details>

### Travamento de desligamento (a causa raiz)

O gatilho de tudo. Nesta máquina, **8 de 12 desligamentos não completaram**. Para medir:

```powershell
.\scripts\Check-VirtHealth.ps1 -History
```

Ele separa três modos de falha, que têm causas diferentes:

| Resultado | O que aconteceu |
|---|---|
| `TRAVOU (não chegou a desligar)` | Pedido (`1074`) registrado, mas nunca chegou ao `Event 13` |
| `TRAVOU no power-off final` | Chegou ao `Event 13`, mas o boot seguinte logou `Event 41` |
| `QUEDA (sem pedido)` | Sem `1074` — bugcheck ou perda de energia |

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
dump de kernel.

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
- **O NX quebrando após troca de CPU** é esperado: a troca reseta a BIOS aos defaults. Esse caso
  é real e o script vai acusar `[BIOS]` (porque o XMP cai junto). É diferente da quebra
  recorrente do dia a dia.
- ARGB (header JARGB): controlado pelo **software da SOYO** — OpenRGB/SignalRGB não reconhecem
  o controlador.

---

## Scripts

| Script | Altera o sistema? | Para quê |
|---|---|---|
| [`Check-VirtHealth.ps1`](scripts/Check-VirtHealth.ps1) | Não | Diagnóstico. Diz se é caso de ciclo de energia ou de BIOS |
| [`Enable-Diagnostics.ps1`](scripts/Enable-Diagnostics.ps1) | **Sim** (reversível com `-Revert`) | Liga `VerboseStatus`, retenção de log e dump de kernel |

Ambos são escritos para Windows PowerShell 5.1 e detectam eventos por **ID + Provider**, nunca
por texto de mensagem — este Windows está em pt-BR e casar por string quebraria em outra
localização.

---

*Documento gerado a partir de sessões reais de troubleshooting. Ajuste conforme sua revisão de
BIOS/CPU mudar.*
