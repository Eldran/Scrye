[English](README.md) · [Svenska](README.sv.md) · **Italiano**

# Scrye

Un client MUD moderno nello spirito di MUSHclient, scritto in C# / .NET con interfaccia [Avalonia](https://avaloniaui.net/).

Scrye è *ispirato a* MUSHclient ma **non** punta alla compatibilità binaria né a quella dei plugin. Ripensa il client per oggi: Unicode nativo, GMCP prima di tutto, asincrono e verificabile con i test, con un modello di scripting e di plugin ridisegnato.

> Il programma è in inglese, come il gioco. Per questo pulsanti, menu e comandi restano in inglese anche in questo testo, così corrispondono a quello che vedi sullo schermo.

## Schermate

![Scrye su Windows: l'output del MUD a sinistra, i pannelli HUD dei plugin a destra e un pannello della chat in basso](docs/images/desktop-main-window.png)

Una sessione dal vivo su 3Scapes. L'output a sinistra; a destra i pannelli HUD disegnati dai
plugin: Viking Status con la sua barra di schede, un controllo per le razzie automatiche, una
mappa del mare del caos, uno stepper di area e le barre dei parametri vitali. In basso, un
**capture pane** (pannello di cattura) che raccoglie tutti i canali di chat perché non scorrano
via, e la barra dei pulsanti per orari, TTS, idle guard e il resto.

### Sul telefono

Il **companion mobile** porta la stessa sessione dal vivo in un browser sul telefono. Il computer
mantiene la connessione, esegue i trigger e fa girare i plugin; il telefono è un'altra vista della
stessa sessione, quindi puoi chiuderlo e riprendere un'ora dopo da dove eri rimasto.

| Output | Chat | Pannelli HUD |
|:--:|:--:|:--:|
| ![La scheda output del companion, con testo di combattimento a colori e un prompt con i parametri vitali](docs/images/companion-output.png) | ![La scheda chat del companion, con il pannello di cattura Chats e i messaggi dei canali](docs/images/companion-chat.png) | ![La scheda pannelli del companion, con il pannello del plugin della mappa del mare del caos](docs/images/companion-panels.png) |
| Colori completi, e il prompt come lo invia il MUD | I tuoi pannelli di cattura, separati dal flusso principale | Gli stessi pannelli dei plugin, disegnati per il telefono |

## Download

**[Ultima versione](../../releases/latest)** – build autonome per Windows, Linux e macOS. Niente da installare: né .NET né runtime.

| Piattaforma | File | Poi |
|---|---|---|
| Windows 10/11 (x64) | `Scrye-<version>-win-x64.zip` | Estrai, esegui `Scrye.App.exe` |
| Linux (x64) | `Scrye-<version>-linux-x64.tar.gz` | Estrai con `tar -xzf`, esegui `./Scrye.App` |
| macOS 14 o successivo (Apple silicon e Intel) | `Scrye-<version>-macos.dmg` | Aprilo e trascina Scrye in Applicazioni (*Applications*) |

La build per Windows non è firmata, quindi al primo avvio SmartScreen mostra "PC protetto da Windows": scegli **Ulteriori informazioni → Esegui comunque** (*More info → Run anyway*). A ogni versione è allegato `SHA256SUMS.txt`, se preferisci verificare invece di fidarti. L'app per Mac non è registrata presso Apple, quindi la prima volta macOS la blocca: fai clic su **Fine** (*Done*), poi autorizzala in **Impostazioni di Sistema → Privacy e sicurezza → Apri comunque** (*System Settings → Privacy & Security → Open Anyway*). Si fa una volta per versione.

Per il resto, compilare dai sorgenti serve solo se vuoi modificare qualcosa: vedi **Compilare ed eseguire**.

## Documentazione

- **[docs/Scrye-Guide.it.md](docs/Scrye-Guide.it.md)** – per iniziare, in italiano: connessione,
  la finestra principale, comandi, profili, automazione, plugin e il companion mobile.
- **[docs/Scrye-Guide.md](docs/Scrye-Guide.md)** – il manuale completo (in inglese). In più ogni
  plugin incluso in dettaglio, GMCP e MXP, la console di script e un riferimento completo per chi
  scrive plugin.
- **[docs/Scrye-Companion-Setup.it.md](docs/Scrye-Companion-Setup.it.md)** – raggiungere Scrye dal telefono.
- **[docs/Scrye-Companion-Design.md](docs/Scrye-Companion-Design.md)** – come funziona il companion mobile, e perché (in inglese).

Se ne leggi uno solo, leggi la guida per iniziare: non presuppone alcuna conoscenza di MUSHclient.

In `docs/` trovi anche, per chi lavora *sul* codice di Scrye più che con il client (tutto in
inglese): [il sistema di colori dei plugin](docs/Plugin-Color-System.md) (i colori d'accento
validati e come sono stati verificati), [l'ABI dei plugin wasm](docs/scrye-wasm-abi.md), una
[revisione della superficie dei comandi](docs/Command-Surface-Audit.md), le
[lacune note](docs/Backlog.md) e due documenti di progetto e pianificazione:
[la migrazione a KeraLua](docs/Plan-KeraLua-Migration.md) e [i plugin wasm](docs/Plan-Wasm-Plugins.md).
**Questi ultimi due sono documenti di lavoro scritti prima che il lavoro fosse completato**,
conservati per il ragionamento e non come descrizione del codice di oggi; ciascuno ha in testa
un'intestazione di stato che dice che cosa è stato effettivamente rilasciato.

## Stato

Scrye è un client funzionante, usato ogni giorno su [3Scapes](https://www.3scapes.org/). Connessione, automazione, scripting, plugin, pannelli HUD e profili sono tutti implementati e messi alla prova nel gioco reale: non un'impalcatura.

Che cosa c'è oggi:

- **Connessione** – TCP con TLS, negoziazione telnet, compressione MCCP, riconnessione automatica con attese crescenti (e un pulsante Reconnect che conserva lo storico della scheda quando i tentativi finiscono), e accesso automatico facoltativo con la password custodita nell'archivio credenziali del sistema operativo.
- **Protocolli** – ANSI (16 / 256 / truecolor), MXP con link di comando cliccabili, GMCP, audio MSP e MIP, con i report `.gmcp` e `.mxp` che mostrano che cosa invia davvero il server.
- **Più mondi** – più mondi collegati insieme come schede, ciascuno con il proprio storico, la propria automazione e i propri plugin. Volendo, un comando può essere inviato a tutti.
- **Automazione** – trigger (testo semplice o regex), alias, timer, sequenze, evidenziazioni e macro da tastiera, con un debugger degli eventi e un ispettore dello stato per capire perché una regola è scattata oppure no. Un trigger, un alias, un timer, una sequenza o una macro possono valere per tutti i personaggi, per un account o solo per i personaggi che indichi. Un pattern può contenere una variabile (`${target} arrives.`), così la regola segue ciò che la variabile contiene in quel momento.
- **Profili** – una cascata a quattro livelli (Global → MUD → Account → Character). I valori singoli vengono presi dal livello più profondo che li imposta; le raccolte si fondono tra i livelli.
- **Scripting** – una console Lua (`/…` nella riga di comando) e un'API `world.*`, eseguite sul loop di sessione, così l'ordine resta deterministico.
- **Plugin** – plugin in Lua, JavaScript e WebAssembly con manifest, attivazione per personaggio, ricaricamento a caldo, archiviazione persistente per mondo e pannelli HUD dichiarativi. Un **catalogo** integrato li installa e li aggiorna dalla versione rilasciata, con verifica dei checksum, e all'avvio Scrye avvisa quando un plugin che usi ha una versione più recente.
- **Aggiornamenti** – Scrye conosce la propria versione e avvisa quando ne esce una più recente.
- **Per chi arriva da MUSHclient** – `.import` legge un file mondo o un plugin esportato da MUSHclient e porta con sé trigger, alias, timer, macro e variabili, dicendo che cosa ha lasciato indietro e perché.
- **Idle guard** – un dispositivo "uomo morto": quando nessuno è alla tastiera da un po', timer, sequenze e bot dei plugin si fermano. Il suo opposto, l'**anti-idle**, preme Invio per te quando al MUD non è stato inviato nulla per qualche minuto (disattivato per impostazione predefinita).
- **Output** – un renderer virtualizzato, ricerca nello storico, completamento con Tab dalle parole già viste, cronologia dei comandi, pannelli di cattura per le righe instradate (chat, tell), log di sessione, registrazione e riproduzione.
- **Aspetto** – temi, un selettore di caratteri solo a spaziatura fissa con anteprima dal vivo, e la scelta tra la tavolozza moderna xterm e quella ANSI classica di MUSHclient.
- **Sintesi vocale** per l'output in arrivo (solo su Windows, in esecuzione).

## Architettura

Una separazione netta tra motore e interfaccia, una catena di ricezione a stadi (byte → telnet → decodifica → ANSI/MXP → riga formattata), un loop di sessione a thread singolo per dare a trigger e script un ordine deterministico, e output inviato a blocchi al thread dell'interfaccia.

| Progetto | Che cos'è |
|---|---|
| `Scrye.PluginContracts` | Il contratto verso i plugin: la superficie API `IPluginHost`, i widget dichiarativi `PanelSpec`, il vocabolario dei token semantici del tema, lo schema del manifest e la versione dell'API dei plugin. Niente NuGet, niente motore: a un plugin basta riferirsi a questo. |
| `Scrye.Core` | Il motore senza interfaccia: connessione, telnet, MCCP, analisi ANSI/MXP, automazione, archivio dello stato, profili, host dei plugin, log, riproduzione. Dipende solo dal framework di base e da `Scrye.PluginContracts`: **nessun riferimento NuGet**. |
| `Scrye.Scripting` | L'host Lua (Lua 5.4 nativo tramite KeraLua), l'host JavaScript (Jint), l'host WebAssembly (Wasmtime), la facciata `world.*` e il gestore dei plugin. |
| `Scrye.App` | L'interfaccia Avalonia (MVVM): schede dei mondi, vista dell'output, pannelli HUD, impostazioni, albero dei profili, debugger. |
| `Scrye.Cli` | Un banco di prova senza dipendenze; `--selftest` fa passare byte preparati nella catena telnet + ANSI e stampa le righe analizzate. |
| `Scrye.Companion.Protocol` | Il contratto di rete del companion mobile: DTO dei messaggi, raggruppamento e configurazione JSON. Si riferisce solo a `Scrye.Core`: niente NuGet. |
| `Scrye.Companion.Server` | Host Kestrel + WebSocket che gira dentro `Scrye.App`, più il client PWA e Web Push. Kestrel arriva dal framework condiviso: niente NuGet. |
| `Scrye.Core.Tests` | Test xUnit sul motore (parser, telnet, automazione, evidenziazioni, profili, archivio dello stato, MIP, plugin, sequenze, riproduzione, log, riconnessione) e il runtime Lua su Lua vero. |
| `tests/plugins` | Il banco di prova Lua di ciascun plugin incluso: carica il plugin vero in un host fittizio. `bash tests/plugins/run.sh` li esegue tutti. |

Che `Scrye.Core` resti senza NuGet è voluto: mantiene il motore portabile e rende poco costoso ospitarlo altrove che nell'app desktop.

`Scrye.PluginContracts` è separato per un motivo affine: l'API dei plugin deve potersi
referenziare senza portarsi dietro il motore. Oggi non serve a nessuno (i plugin di script sono
file di testo e non referenziano alcun assembly), ma è quel confine a mantenere onesta l'API. Se
un tipo non può vivere in un assembly che non sa nulla di disco, sessioni o Avalonia, non fa parte
del contratto. Il namespace resta `Scrye.Core.Plugins`: è un confine tra assembly, non una
rinomina, quindi nient'altro nella soluzione è dovuto cambiare.

## Compilare ed eseguire

Richiede il **.NET 10 SDK**. La prima compilazione scarica i pacchetti NuGet (Avalonia 12, KeraLua, Jint, Wasmtime, xUnit).

```
dotnet build
dotnet test                                          # test del motore
bash tests/plugins/run.sh                            # banchi di prova dei plugin (serve lua5.4)
dotnet run --project src/Scrye.Cli -- --selftest     # demo della catena, senza rete
dotnet run --project src/Scrye.App                   # l'interfaccia grafica
```

Per produrre una build autonoma, impacchettata per essere condivisa:

```
./publish-win.ps1                    # Windows x64 (predefinito) -> dist/Scrye-win-x64.zip
./publish-win.ps1 -Rid linux-x64     # Linux x64                 -> dist/Scrye-linux-x64.tar.gz
./publish-win.ps1 -Rid win-arm64     # qualsiasi RID con un .pubxml corrispondente
```

Un'app per Mac va creata su un Mac, con il .NET 10 SDK e gli strumenti da riga di comando di Xcode:

```
bash packaging/macos/make-app.sh     # -> dist/Scrye-v<version>-macos.dmg
```

Il workflow di rilascio fa lo stesso su GitHub.

Chi la riceve non deve installare nulla. Su Windows si estrae e si esegue `Scrye.App.exe`; le build non firmate mostrano un avviso di SmartScreen al primo avvio. Su Linux si estrae e prima si esegue `chmod +x Scrye.App`: NTFS non ha il bit di esecuzione, quindi nulla di ciò che viene impacchettato su Windows lo porta con sé.

Quello script serve per consegnare una build direttamente a qualcuno. **I rilasci sono automatizzati**: il push di un tag `v*` avvia `.github/workflows/release.yml`, che pubblica ogni piattaforma *su* quella piattaforma (così l'archivio Linux conserva il bit di esecuzione e non ha bisogno di `chmod`), allega gli archivi e le loro somme SHA-256 a una bozza di GitHub Release e prende le istruzioni di installazione da `.github/release-body.md`.

**Una nota sulle piattaforme.** Il motore e l'interfaccia Avalonia sono multipiattaforma per costruzione, e tutte e tre le piattaforme desktop sono state compilate ed eseguite. L'audio funziona ovunque (winmm su Windows, `afplay` su macOS, `paplay`/`aplay` su Linux), e le password dell'accesso automatico sono custodite nell'archivio credenziali del sistema operativo su Windows (Credential Manager) e su Linux (Secret Service, cioè GNOME Keyring o KWallet, tramite `secret-tool` di `libsecret-tools`). Restano due lacune. **La sintesi vocale c'è solo su Windows.** E **le password salvate non sono implementate su macOS**: servirebbe Security.framework, perché lo strumento da riga di comando `security` riceve la password in `argv`, dove qualsiasi altro processo può leggerla con `ps`. Entrambe le lacune sono protette, quindi rifiutano invece di andare in crash: salvare una password che non può essere custodita lo dice subito, invece di fallire in silenzio all'accesso successivo.

- **Windows** è la piattaforma principale: qui si sviluppa, si compila e si gioca ogni giorno.
- **Linux** funziona. La build autonoma `linux-x64` è stata eseguita su Ubuntu e appare identica a Windows, caratteri compresi. Viene provata rapidamente quando cambia qualcosa di sensibile alla piattaforma, non a ogni commit: consideralo funzionante ma poco collaudato.
- **macOS** funziona: compilato dai sorgenti ed eseguito lì, nessun problema segnalato. Dalla 1.22.0 c'è un download, un'unica app per Apple silicon e Intel. La build di rilascio la avvia in entrambi i modi e controlla che la finestra si apra, ma non ha un Developer ID e non è notarizzata, quindi macOS chiede conferma prima di aprirla la prima volta. È meno usata di Windows e Linux, e lì mancano la sintesi vocale e le password salvate.

La CI compila l'intera soluzione ed esegue i test su Linux e Windows a ogni push (macOS una volta a settimana), ed esegue il banco di prova di ogni plugin incluso, così una build rotta o una regressione di un plugin emerge in pochi minuti. `WinExe` in `Scrye.App.csproj` non ostacola una build non Windows: imposta solo il sottosistema PE di Windows ed è ignorato per gli altri RID.

## Plugin

Un plugin è una cartella con un manifest `plugin.json` e uno script di ingresso:

```json
{
  "id": "3s-viking-status-gmcp",
  "name": "3S Viking Status (GMCP)",
  "version": "2.29.1",
  "author": "Joakim",
  "description": "Tabbed Viking status HUD panel fed by the Guild.* GMCP packages",
  "mudIds": ["*"],
  "entry": "main.lua",
  "lang": "lua",
  "enabled": true,
  "requires": { "scryeApi": ">=1.1 <2.0" },
  "permissions": ["output.read", "state.write", "ui.panels"]
}
```

**L'API dei plugin ha una versione indipendente da quella del client** (oggi 1.28, e coincide con
la versione dell'assembly `Scrye.PluginContracts`), quindi un plugin dichiara ciò di cui ha bisogno
e una build incompatibile lo rifiuta con un messaggio chiaro, invece di fallire misteriosamente a
metà script. I `permissions` sono dichiarazioni mostrate all'utente prima di attivare un plugin:
oggi informative, non una sandbox; il manuale spiega che cosa è davvero limitato e che cosa no.

I plugin vengono caricati da `plugins/` accanto all'eseguibile e dalla tua cartella personale dei plugin (`%APPDATA%/Scrye/plugins` su Windows, `~/.config/Scrye/plugins` su Linux e macOS), e si attivano per personaggio. Quelli inclusi in Scrye sono quasi tutti per [3Scapes](https://www.3scapes.org/):

- **Muoversi** – `3s-map-gmcp`, la mappa automatica (stanze secondo il numero assegnato dal server, con esplorazione automatica, camminata veloce e una vista 3D di tutti i livelli); `3s-farmer`, un bot che fa farming in un'area e sa anche cercarvi un giocatore; `3s-stepper`, percorsi registrati; `3s-chaossea`, il bot del mare del caos, con `3s-pathfinder` che esegue la ricerca del percorso in Rust compilato in WebAssembly; `3s-warfields`, le battaglie oltre la War Gate, lette e percorse per te; e `3k-chaossea`, il bot classico mantenuto per 3K-3Kingdoms.
- **HUD delle gilde** – la gilda dei Vichinghi in quattro plugin (`3s-viking-status-gmcp` per l'insediamento, `3s-viking-world` per la flotta, `3s-viking-kingdom` per la dinastia, `3s-viking-fx` per i timer degli effetti) più `3s-raid-gmcp`, il razziatore automatico; e uno ciascuno per Bladesinger, Changeling, Cyborg, Elemental, Gentech, Juggernaut, Mage, Necromancer, Priest, Shaman e Warder, oltre a `3s-merc` per un mercenario assoldato.
- **Tutti i giorni** – `3s-chat`, tutti i canali e i tell in un unico pannello di cattura, con sorveglianza dei nomi; `3s-vitals`, indicatori compatti; `3s-craft`, un HUD per il sistema di crafting (magazzino, costruzioni, abilità, token, il mercato dei token); `3s-compendium`, un registro di caccia che si compila da solo: dove vive ogni mostro, quanto dura un combattimento con ciascuno dei tuoi personaggi, quanto rende un'uccisione in XP e monete, e le tue note e i tuoi tag; `3s-corpses`, che cosa fa un Necromancer con un cadavere fresco (bara, conservazione, assorbimento); `3s-loot`, che cosa raccogliere dopo un'uccisione, con regole per area e per personaggio; `3s-balatro`, un tavolo per il gioco di carte Balatro del MUD; `3s-worldevents`, gli eventi mondiali annunciati da 3Scapes, segnalati con una notifica e conservati in un elenco.

I pannelli HUD sono **dichiarativi**: un plugin descrive i widget e li collega a percorsi dello stato, e l'host li disegna:

```lua
scrye.addPanel{
  title = "Viking Status", accent = "accent",
  widgets = {
    { type = "gauge", text = "Health", value = "char.vitals.hp", max = "char.vitals.maxhp" },
    { type = "barlist", bind = "vik.refinery" },
    { type = "table",  bind = "vik.cargo", columns = { "Good", "Qty", "Price" }, align = "lrr" },
    { type = "buttonrow", children = { { type = "button", text = "Raid", action = onRaid } } },
  },
}
```

I colori accettano un letterale `#RRGGBB` oppure un **token semantico** (`accent`, `warning`, `dim`,
`success`, …) che ogni host risolve sulla propria tavolozza, così un'unica specifica segue lo
schema di colori dell'utente sul desktop e la tavolozza del telefono sul mobile. I widget `list` e
`table` si dimensionano sui dati a cui sono collegati, quindi una raccolta di lunghezza variabile
non va più composta in un blocco di testo riempito in anticipo.

Poiché un pannello è un dato e non codice di disegno, la stessa specifica può essere disegnata da qualcosa di diverso dall'interfaccia desktop: è proprio su questo che si regge il companion mobile, più sotto.

I plugin sono anche **misurati e limitati**: tutto ciò che un plugin fa su una riga di output gira
sul loop di sessione, quindi Scrye segnala le callback più lente di 50 ms, stampa gli errori di un
plugin difettoso poche volte al minuto invece che una volta per riga, e scarica un plugin che
fallisce dieci volte di fila o trenta volte in un minuto, piuttosto che lasciare che uno script
difettoso degradi un mondo in silenzio. Lua gira con un budget di istruzioni e un limite di memoria
di 256 MB, JavaScript con limiti di tempo, memoria e ricorsione, WebAssembly con una scadenza e un
tetto di 64 MB.

Vedi **[docs/Scrye-Guide.md](docs/Scrye-Guide.md)** per il manuale d'uso e l'intera API dei plugin `scrye.*` (in inglese).

## Companion mobile

Scrye si gioca anche dal telefono. Il computer mantiene la connessione al MUD e fa tutto il lavoro
(telnet, trigger, script, stato), mentre il telefono fa da interfaccia adatta al tocco su un
WebSocket sicuro. Non è una condivisione dello schermo: il computer trasmette *dati strutturati*
(righe di output formattate, cambi di stato, specifiche dei pannelli HUD) e il telefono disegna la
propria interfaccia.

- **PWA installabile** – aggiungila alla schermata Home e funziona come app a sé: output ANSI con
  link MXP toccabili, un prompt fisso, riga di comando e tastierino direzionale.
- **I tuoi pannelli HUD, disegnati in modo nativo** – indicatori, liste a barre, griglie di colori
  e pulsanti funzionanti, dallo stesso `PanelSpec` usato dal desktop. Ogni plugin ottiene
  un'interfaccia mobile senza lavoro in più.
- **Vista chat** – alimentata dai trigger che già usi per i pannelli di cattura, con il conteggio
  dei non letti per pannello.
- **Notifiche** – Web Push ad app chiusa, collegato al flag `Notify` già presente nei trigger.
  Scrye fa da sé il server push: non c'è alcun servizio da gestire.
- **Riprendere, non ricaricare** – ogni riga di output porta un numero di sequenza, quindi un
  telefono che era in standby riproduce ciò che manca invece di ricominciare da capo.

Due progetti, entrambi senza NuGet: `Scrye.Companion.Protocol` (il contratto di rete) e
`Scrye.Companion.Server` (Kestrel + WebSocket, ospitato dentro `Scrye.App`).

Si avvia dal pannello **📱 Companion** nella barra inferiore di un mondo (o con `.companion`). Per
raggiungerlo da fuori del computer, vedi
**[docs/Scrye-Companion-Setup.it.md](docs/Scrye-Companion-Setup.it.md)**: il server resta legato
al loopback, e Tailscale fornisce il certificato e il percorso.

## Che cosa manca ancora

**[docs/Backlog.md](docs/Backlog.md)** lo elenca con onestà (in inglese). Le lacune più grandi:
un'app per Mac riconosciuta da Apple (non è firmata con un Developer ID né notarizzata), la
sintesi vocale fuori da Windows, le password salvate su macOS e l'abbinamento per dispositivo del
companion mobile. Un client mobile nativo in Avalonia resta facoltativo: la PWA non ha ancora
esaurito le sue possibilità; il ragionamento è in
**[docs/Scrye-Companion-Design.md](docs/Scrye-Companion-Design.md)**.

## Licenza

[MIT](LICENSE).
