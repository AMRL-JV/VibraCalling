<p align="center">
  <img src="docs/icone.png" width="128" alt="Ícone do Vibra">
</p>

<h1 align="center">Vibra</h1>

<p align="center">
  <b>O trackpad do seu Mac vibra quando chega notificação e quando o Claude Code precisa de você.</b><br>
  App de barra de menus para macOS · Swift · roda 100% local
</p>

---

Você está de fone, concentrado ou com as mãos ocupadas, e a notificação passa batida.
O som foi desligado, o banner sumiu em 5 segundos e a resposta que você esperava ficou parada.

O **Vibra** usa o motor háptico do trackpad Force Touch do MacBook, o mesmo que simula o clique,
para dar um **toque físico no seu dedo** quando algo pede atenção. Não toca som e não abre janela
na sua frente. E se você não estava com a mão no trackpad, ele **guarda o aviso e vibra assim que
você encosta de novo**.

<p align="center">
  <img src="docs/painel.png" width="420" alt="Painel do Vibra">
</p>

## O que ele faz

- **Vibra com as notificações do macOS.** WhatsApp, Mensagens, Mail, Slack, Calendário: qualquer app
  que mostre um banner faz o trackpad vibrar. Cada app aparece no painel depois da primeira
  notificação, e dá pra escolher um padrão próprio, uma potência própria ou "Não vibrar".
- **Avisa quando o Claude Code precisa de você.** Pelos ganchos (hooks) do Claude Code, o Vibra
  separa quatro situações, cada uma com sua vibração:

  | Evento | Padrão inicial |
  |---|---|
  | Precisa de permissão | Insistente |
  | Fez uma pergunta | Triplo |
  | Esperando você | Duplo |
  | Terminou a resposta | Toque |

  O mesmo pedido de permissão que chega por dois caminhos vibra uma vez só, e a notificação do
  app Claude não repete o aviso que o gancho já deu.
- **Vibra de novo quando você encosta.** Se o dedo não estava no trackpad quando o aviso chegou,
  o Vibra espera e repete a vibração no seu próximo toque (por até 30 minutos, ajustável).
- **Nove padrões de vibração:** Toque, Duplo, Triplo, Insistente, Zumbido, Grupinhos, Pulsar,
  Batida e Alerta. Cada um tem ritmo e forma de onda próprios, pensados para não parecer o clique
  normal do trackpad.
- **Barra de potência** de 5 níveis, geral ou por app e por evento.
- **Fica na barra de menus**, com um ícone que acompanha a barra clara ou escura e uma chave para
  ligar e desligar tudo. Clicar no app no Finder ou no Spotlight abre o mesmo painel numa janela,
  útil quando o ícone some atrás do notch.
- **Abre junto com o Mac** (dá pra desligar no painel) e mostra os últimos avisos que vibraram.

### Sem permissões especiais, sem nada saindo do Mac

O Vibra **não pede** Acessibilidade, Acesso Total ao Disco nem Gravação de Tela. Ele não usa nem
guarda o título ou o texto das notificações: só olha **qual app** enviou e se ela apareceu como banner.
Não tem rede, conta nem telemetria. As configurações ficam num arquivo JSON no seu Mac.

<p align="center">
  <img src="docs/barra.png" width="560" alt="Ícone do app e da barra de menus, nas versões clara e escura">
</p>

## Requisitos

- MacBook com trackpad **Force Touch** (o trackpad embutido). Magic Trackpad externo não foi testado.
- **macOS 14** ou mais novo (desenvolvido e testado no macOS 27, Apple Silicon).
- **Xcode Command Line Tools** para compilar (`xcode-select --install`).

## Instalação

```bash
git clone https://github.com/AMRL-JV/VibraCalling.git
cd VibraCalling
./instalar-app.sh
```

O script compila o app, gera o ícone, instala em `~/Applications/Vibra.app` e abre. Na primeira
vez, o Vibra se registra para abrir junto com o Mac.

### Ligar no Claude Code

Acrescente estas entradas aos ganchos do seu `~/.claude/settings.json`. Se você já tem ganchos
nesses eventos, junte com os seus em vez de substituir:

```json
{
  "hooks": {
    "Stop": [
      { "hooks": [{ "type": "command", "command": "\"$HOME/Applications/Vibra.app/Contents/MacOS/Vibra\" hook", "timeout": 5, "async": true }] }
    ],
    "Notification": [
      { "hooks": [{ "type": "command", "command": "\"$HOME/Applications/Vibra.app/Contents/MacOS/Vibra\" hook", "timeout": 5, "async": true }] }
    ],
    "PermissionRequest": [
      { "hooks": [{ "type": "command", "command": "\"$HOME/Applications/Vibra.app/Contents/MacOS/Vibra\" hook", "timeout": 5, "async": true }] }
    ]
  }
}
```

O gancho não imprime nada e não decide nada: a tela de aprovação do Claude Code continua normal.
O painel mostra "ganchos ligados" quando encontra essas entradas.

### Testar sem esperar notificação

```bash
~/Applications/Vibra.app/Contents/MacOS/Vibra testar insistente 5        # padrão e potência
~/Applications/Vibra.app/Contents/MacOS/Vibra evento claude.permissao    # simula um evento do Claude Code
```

### Desinstalar

Desligue "Abrir junto com o Mac" no painel, clique em Sair, apague `~/Applications/Vibra.app` e
remova as entradas com `Vibra.app` do `~/.claude/settings.json`. Para levar as configurações junto,
apague `~/Library/Application Support/Vibra` e `~/Library/Logs/Vibra.log`.

## Como funciona

- **Detecção de notificações:** o Vibra acompanha o `log stream` do processo `usernoted`. Cada
  notificação entregue gera uma linha `Delivering <NotificationRecord app:"<bundle id>" …> to [ .alert … ]`.
  O Vibra só vibra quando a notificação aparece como banner (`.alert`), ignora atualizações de
  notificações que já estavam na tela e junta rajadas (1,5 s entre vibrações).
- **Vibração:** o app abre o atuador do trackpad pelo framework privado `MultitouchSupport`
  (`MTActuatorCreateFromDeviceID` / `MTActuatorActuate`). Isso funciona com o app em segundo plano,
  coisa que o `NSHapticFeedbackManager` público não faz.
- **Toque:** o mesmo framework informa quantos dedos estão no trackpad. Assim o Vibra sabe se você
  sentiu a vibração ou se deve repetir no próximo toque.
- **Claude Code:** o gancho roda `Vibra hook`, que lê o JSON do evento e avisa o app por uma
  notificação distribuída do macOS (`local.vibra.evento`).

### O que descobrimos sobre o atuador

Foi mapeado com `lldb` no macOS 27, porque nada disso é documentado:

- `MTActuatorActuate(atuador, id, flags, escala, extra)` termina com **dois floats**. A forma de onda
  vira um relatório HID `[01, B1, B2]`.
- **Formas de onda aceitas:** 1–6, 15 e 16 (as outras, de 1 a 36, não existem). 1 é clique fraco,
  2 clique forte, 3 zumbido, 4–6 toque leve, médio e forte, e 15/16 baque.
- `escala` controla a amplitude (B1) e a Apple limita a 0…2. Na forma 6, escala 1 dá `0x32`.
  O Vibra usa **no máximo 1**. A barra de potência vai de 0,25 a 1.
- `extra` escolhe B2 em três degraus: abaixo de 1 dá `0x60`, 0 e 1 dão `0x90`, e de 1,5 pra cima
  dá `0xc0`. Parece ser nitidez, não força: o `0xc0` faz mais barulho, mas foi sentido mais fraco.
  O Vibra usa `0x90`.
- **O atuador é de um tiro só.** Depois de um pulso, o mesmo handle responde sucesso, mas não vibra
  mais. Por isso cada pulso cria, abre, dispara e fecha um handle novo (uns 42 ms), o que limita a
  cerca de 20 pulsos por segundo.
- O motor se mexe mesmo sem dedo no trackpad: dá pra ouvir o tique.

### Linha de comando (para experimentar)

A pasta `Sources/` também compila uma ferramenta de terminal para testar formas de onda à mão:

```bash
swiftc -O -o build/vibra Sources/*.swift
./build/vibra triplo                          # toque | duplo | triplo | zumbido | grupinhos | pulsar | batida | alerta
./build/vibra zumbido --forca 0.5 --extra 2   # ajuste fino dos dois floats
./build/vibra --seq "3:150 3:150 16"          # sequência livre: forma[:pausa em ms]
./build/vibra ao-tocar triplo                 # espera o dedo encostar e vibra na hora
./build/vibra --varrer                        # testa as formas de onda 1..36
./build/vibra escutar                         # vibra a cada notificação, com regras em ~/.config/vibra/apps.conf
```

## Limites

- **A sensação é sutil.** O atuador foi feito para imitar um clique, não para vibrar como celular.
  Mesmo no máximo, é um toque que você percebe com o dedo apoiado, não um tremor forte.
- **Usa API privada da Apple**, que pode mudar ou sumir numa atualização do macOS.
- Um app com notificações desativadas nos Ajustes ainda pode gerar a linha de entrega no log. Nesse
  caso, marque "Não vibrar" para ele no painel.

## Visual

O ícone (um trackpad com o toque no meio e uma vibração em V de cada lado) e o painel são
desenhados em código, nas cores da identidade Zyion: tinta preta e branca, e verde só no toque e
nos estados ativos. As fontes são **Space Grotesk** e **Inter**, que vão dentro do app (SIL Open
Font License 1.1, licenças em `App/Fonts`).

## ⚠️ Aviso e isenção de responsabilidade

**Leia antes de usar.**

- O Vibra é um projeto independente e **não tem nenhum vínculo com a Apple**. Apple, Mac, MacBook,
  macOS, Force Touch e Taptic Engine são marcas da Apple Inc.
- O app aciona o motor háptico do trackpad por um **framework privado e não documentado**. A Apple
  não dá suporte a esse uso, e acionar o atuador de forma repetida não é o uso para o qual o
  componente foi projetado.
- O Vibra fica dentro dos limites que a própria função do sistema aceita e não tenta forçar o
  hardware além deles. Mesmo assim, **não há garantia de que o uso contínuo seja inofensivo** ao
  trackpad ou a outros componentes.
- **Você usa por sua conta e risco.** O autor e os colaboradores **não se responsabilizam por
  danos ao trackpad**, ao motor háptico ou a qualquer outro componente do Mac, nem por perda de
  dados, perda de garantia, custos de reparo ou qualquer outro prejuízo, direto ou indireto, que
  venha do uso, do mau uso ou da impossibilidade de uso deste software.
- O software é fornecido **"no estado em que se encontra"**, sem garantia de nenhum tipo. Veja a
  [LICENSE](LICENSE).
- Se notar ruído estranho, aquecimento ou mudança no clique do trackpad, **pare de usar e
  desinstale**.

## Licença

Código sob a [licença MIT](LICENSE). Fontes Space Grotesk e Inter sob a SIL Open Font License 1.1.

---

### In English

**Vibra** makes your MacBook's Force Touch trackpad vibrate on macOS notifications and when
Claude Code needs you (permission requests, questions, idle prompts, finished replies). It's a
menu bar app with nine vibration patterns, per-app and per-event rules, a 5-level power bar, and
it re-buzzes on your next touch if your finger wasn't on the trackpad. It runs fully local and
needs no Accessibility, Full Disk Access or Screen Recording permission.

**Disclaimer:** Vibra is not affiliated with Apple. It drives the trackpad's haptic actuator
through a private, undocumented framework (`MultitouchSupport`). It stays within the limits the
system function accepts, but **use it at your own risk**: the authors are **not liable for any
damage to your trackpad**, haptic engine or any other hardware, or for data loss, voided
warranty or any other harm. The software is provided "as is", without warranty of any kind
(see [LICENSE](LICENSE)).
