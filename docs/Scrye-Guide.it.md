[English](Scrye-Guide.md) · [Svenska](Scrye-Guide.sv.md) · **Italiano**

# Scrye – per iniziare

Scrye è un client MUD multipiattaforma (C# / .NET 10, interfaccia Avalonia). Si collega ai MUD testuali, ne mostra l'output ANSI/MXP e ti offre la consueta automazione (trigger, alias, timer, macro, evidenziazioni), più un sistema di profili, temi, pannelli di cattura, il flusso MIP, un sistema di **plugin** in Lua/JavaScript che può aggiungere comandi e **pannelli HUD** aggiornati dal vivo, e un **companion mobile** che riporta tutto questo sul telefono.

**Questa è una selezione del manuale, tradotta in italiano** (2026-12-01, da Scrye 1.11.1; aggiornata il 2026-12-25). Copre ciò che ti serve la prima volta che configuri il client. Il resto del manuale è in inglese, in [Scrye-Guide.md](Scrye-Guide.md):

- [la console di script](Scrye-Guide.md#the-script-console) e come una regola raggiunge un plugin
- le funzioni avanzate dei trigger (variabili nei pattern, trigger su più righe, Copy Lua)
- la chat dagli altri tuoi mondi, GMCP e MXP
- [la descrizione di ogni plugin incluso](Scrye-Guide.md#the-plugins-that-ship-with-scrye) e la suite dei Vichinghi
- la parte 2, su come scrivere i propri plugin

> Il programma è in inglese, come il gioco. Per questo pulsanti, menu e comandi restano in inglese nel testo, così corrispondono a quello che vedi sullo schermo.

Indice: [Collegarsi a un mondo](#collegarsi-a-un-mondo) · [La finestra principale](#la-finestra-principale) · [Più comandi in una volta](#più-comandi-in-una-volta) · [Comandi del client](#comandi-del-client) · [I profili e la cascata](#i-profili-e-la-cascata) · [Automazione](#automazione) · [Aspetto](#aspetto) · [Pannelli HUD](#pannelli-hud) · [Pannelli di cattura](#pannelli-di-cattura) · [Plugin](#plugin) · [Companion mobile](#companion-mobile) · [Dove si trovano i file](#dove-si-trovano-i-file)

---

## Collegarsi a un mondo

Un "mondo" è una connessione a un MUD. Puoi collegarti in due modi:

- **Quick connect** – scrivi un host e una porta e parti. Vale solo per la sessione: non viene salvato nulla.
- **Profili salvati** – un mondo definito da un MUD e, facoltativamente, da un account (Account) e un personaggio (Character) sotto di esso. I mondi salvati ricordano le proprie impostazioni e si ricollegano ogni volta allo stesso modo. Seleziona un nodo nella barra laterale e premi **Connect**, oppure fai semplicemente **doppio clic su un personaggio**.

Ogni mondo collegato ha la propria scheda, con un pannello dell'output e una riga di comando.

Quando un mondo perde la connessione, Scrye riprova da solo con pause sempre più lunghe, e dopo
un po' rinuncia. Finché è scollegato, a sinistra nella barra inferiore c'è il pulsante
**⟳ Reconnect** (oppure scrivi `.reconnect`): ricollega nella stessa scheda, storico compreso, e
se non ci riesce dice perché. Il doppio clic su un personaggio la cui scheda è già aperta porta a
quella scheda e, se la connessione era caduta, la ricollega con il profilo com'è adesso (quindi
viene usato l'host o la password che nel frattempo hai corretto), invece di aprire una seconda
scheda.

Se non vuoi che Scrye riprovi da solo, togli la spunta a **Reconnect automatically when the
connection drops**, sotto i campi dell'accesso automatico nella scheda Connection del profilo.

**La parte finale della sessione resta anche se chiudi la scheda o Scrye.** Per un profilo salvato,
la cronologia dei comandi (Su/Giù) e le ultime 1000 righe di output, colori compresi, vengono
salvate per personaggio quando ti scolleghi o chiudi la scheda. Le ritrovi la volta successiva che
apri quel personaggio, sopra una riga *end of saved output*. Ciò che scrivi a un prompt della
password non viene salvato. I pannelli di cattura non ne fanno parte (3S Chat conserva le proprie
righe: vedi `chat history` nel manuale inglese), e nemmeno Quick connect. `.history off` lo
disattiva per quel personaggio ed elimina ciò che era stato salvato.

**TLS** cifra la connessione e verifica il certificato del server. Un server che usa un
certificato fatto in proprio non supera quella verifica; per un server che sai essere così, spunta
**Accept self-signed** accanto a TLS (in un profilo o in Quick Connect). È disattivato per
impostazione predefinita, perché accetta altrettanto volentieri il certificato di un impostore.
(Prima della 1.10.7 spuntare TLS attivava anche questo; un profilo salvato allora ce l'ha ancora
spuntato, quindi si collega come prima finché non togli la spunta.)

**Delete** nella barra laterale rimuove il MUD, l'account o il personaggio selezionato *e tutto
ciò che contiene* (ogni account, personaggio, trigger, alias, timer e impostazione), quindi chiede
due volte: la prima pressione dice che cosa sparirebbe e trasforma il pulsante in **Confirm
delete**, e una seconda pressione entro otto secondi lo fa davvero. Se selezioni qualcos'altro, o
aspetti, il pulsante torna com'era.

**Un "premi Invio" prima dell'accesso.** Alcuni MUD si fermano tra il messaggio di benvenuto e
il prompt di accesso e aspettano Invio: 3Scapes lì stampa `<Entering 3Scapes.  Enter your character name or press enter
to continue>`.
Scrye lo preme per te, una volta per connessione, e lo dice (`* connect: pressed Enter for you`).
Risponde solo a una riga che dice che Invio fa proseguire ("press enter to continue", o un
semplice `[Hit return]`) e solo sulla soglia: dopo la prima cosa che scrivi, la prima risposta
dell'accesso automatico o sessanta righe di testo, ogni successivo "press return" tocca a te.
*(Novità della 1.11.1.)*

**Un prompt che non chiude la riga.** Alcuni MUD inviano un prompt senza a capo e senza il
marcatore telnet GA/EOR che dice "questo è un prompt" (`What is your name: ` e un semplice `> `
sono i casi tipici). Scrye mostra una riga del genere quando il server è rimasto in silenzio per
circa un terzo di secondo, come prompt, così trigger, accesso automatico e plugin la vedono subito
e non quando arriva il testo successivo. Viene mostrato in anticipo solo ciò che ha l'aspetto di
un prompt, cioè che termina con `>`, `:`, `?`, `]`, `)` o `#`; una frase a metà non viene mai
tagliata, e l'a capo che il server invia dopo il prompt non aggiunge una riga vuota. Su un MUD che
marca i propri prompt con GA/EOR questo meccanismo si fa da parte.

**Testo che finisce sulla riga del prompt.** Sugli stessi MUD, qualcosa che accade subito dopo la
risposta a un comando può arrivare prima che sia passato quel terzo di secondo, e senza un proprio
a capo: `> Erm arrives, following Akida.`, cioè una riga sola e nessun prompt per chi lo sta
aspettando. Il testo che arriva dietro un semplice `> ` in attesa chiude quindi prima il prompt come
riga a sé, così il testo ha la propria riga e i trigger ancorati all'inizio della riga lo trovano.
Vale solo per il semplice `> ` (non `HP: 100 >`, non `>text`), e non su un MUD che marca i propri
prompt con GA/EOR.

## La finestra principale

- **Pannello dell'output** – il testo del MUD, con i colori ANSI, i link MXP e i link di comando cliccabili. Ha un proprio storico; scorri verso l'alto per rileggere, e torna in fondo quando arriva nuovo output.
  I pannelli dell'output e della chat di ogni mondo mantengono la posizione quando passi alla scheda di un altro personaggio e torni indietro: sull'ultima riga se eri lì, oppure sulla riga che stavi leggendo se avevi scorso verso l'alto (e le righe arrivate nel frattempo sono contate sull'etichetta **▼ new lines**).
  Trascina per selezionare, poi **Ctrl+C** o clic destro per copiare. Il menu offre anche **Copy as ANSI** e **Copy as HTML**, che conservano i colori: utile per incollare un combattimento in un forum o in una segnalazione di errore. **Ctrl+A** seleziona tutto lo storico.
- **Riga di comando** – scrivi un comando e premi **Invio** per mandarlo. Tasti utili:
  - **Su / Giù** – scorri avanti e indietro tutta la cronologia dei comandi. Lo stesso comando
    non compare mai due volte, per quante volte tu l'abbia eseguito.
  - **Ctrl+Su / Alt+Su** (e Giù) – lo stesso scorrimento, **filtrato su ciò che hai già
    scritto**: scrivi `vtrade `, tieni premuto Ctrl o Alt e premi Su, e scorri solo i comandi
    vtrade. Il filtro è il testo *prima del cursore*, quindi puoi fermarti a metà riga e filtrare
    su un inizio, ed è fissato quando lo scorrimento comincia: se modifichi la casella ne parte
    uno nuovo. Alt+Su è il tasto di MUSHclient per questa funzione; Ctrl+Su fa la stessa cosa.
  - **Tab** – completa la parola sotto il cursore con le parole già viste nell'output.
  - **PagSu / PagGiù** – scorri lo storico a pagine. Funzionano da qualunque punto della finestra
    (la riga di comando, il pannello dell'output, un pannello HUD), quindi non devi mai cliccare
    prima nell'output. Dentro un pannello di cattura scorrono *quel* pannello, che mantiene la
    propria posizione. Fanno eccezione i controlli che hanno pagine proprie (una casella a più
    righe, un elenco, l'albero dei mondi) e le finestre Settings/Edit world, che si tengono i
    tasti finché sono aperte. Tra una pagina e l'altra si sovrappone una riga; tornando in fondo
    il pannello riprende a seguire le righe più recenti.
  - **Ctrl+Fine** – torna al presente: l'etichetta **▼ back to bottom** senza il mouse.
    **Ctrl+Home** salta alla riga più vecchia conservata. Come PagSu/PagGiù, muovono il pannello
    in cui ti trovi, altrimenti lo storico di questo mondo.
  - **Ctrl+F** – apre la barra di ricerca per cercare nello storico.
  - **Esc** – svuota la riga. Premilo di nuovo sulla riga vuota e torni anche al presente.
  - Global Settings → Appearance ha **Keep the last command in the input box**: dopo Invio il
    comando resta lì con il testo selezionato, così Invio da solo lo ripete e ciò che scrivi lo
    sostituisce. Disattivato per impostazione predefinita: la casella si svuota, come ha sempre
    fatto.
  - **Incollare più righe** – se incolli un testo di più righe, le righe restano in attesa
    finché non premi Invio su una riga di comando vuota (Esc le scarta). Vengono inviate così
    come sono, senza alias e senza divisione sui `;`: comodo per un'intera nota da bacheca.
    *(Novità della 1.11.1.)*
- **Clicca quasi ovunque e comincia a scrivere.** La riga di comando riprende il focus dopo un
  clic che non aveva di meglio da fare: l'output, un pannello HUD, la scheda di un mondo. I
  controlli che usano la tastiera se la tengono: caselle di testo, pulsanti, l'elenco dei mondi,
  le barre di scorrimento, e il pannello dell'output finché c'è una selezione, così Ctrl+C copia
  ancora ciò che hai appena trascinato. L'etichetta **▼ back to bottom** è l'eccezione tra i
  pulsanti: restituisce la tastiera, perché "riportami al presente" è il momento in cui vuoi
  scrivere.
- **F11** – schermo intero, attiva e disattiva.
- **Ctrl+Tab** – passa alla scheda del mondo collegato successivo; **Ctrl+Maiusc+Tab** a quello
  precedente. Entrambi ricominciano dal capo opposto, quindi con due personaggi collegati l'uno o
  l'altro tasto passa da uno all'altro. Il mondo su cui arrivi ha la tastiera, pronto per
  scrivere. (Questi due tasti sono del client: una macro associata a Ctrl+Tab non scatta.)
- **Esc** in Settings, nell'editor dei profili o in Quick Connect vale **Cancel** (non viene
  salvato nulla). **Invio** in Quick Connect collega. Finché uno di questi è aperto le tue macro
  sono disattivate, quindi scrivere nei loro campi scrive e basta.
- **Quale Scrye, e se ce n'è uno più recente.** L'ultima riga dell'elenco dei MUD dice quale
  versione stai usando (`Scrye v1.9.1`). Pochi secondi dopo l'avvio Scrye chiede a GitHub se è
  uscita una versione più recente e, in tal caso, sopra il pulsante Settings compare un avviso:
  *Scrye v1.9.2 is out* (passaci sopra con il mouse per la nota di rilascio), con **Get it** (apre
  la pagina della versione nel browser), **Later** (lo nasconde fino al prossimo avvio) e **Skip**
  (non nomina più quella versione; la successiva sì). Un clic sulla riga della versione controlla
  di nuovo all'istante e dice che cosa ha trovato. Legge sempre e solo un piccolo file; nulla viene
  scaricato o installato al posto tuo, e un avvio senza rete semplicemente non mostra niente.

## Più comandi in una volta

Un punto e virgola separa i comandi, quindi una riga può valerne diversi:

```
vtrade refine smithy transfer all;vtrade refine smelter transfer all;vtrade refine all fill
```

Ogni parte fa il proprio passaggio attraverso gli alias, quindi `n;gg;s` fa scattare l'alias `gg`
in mezzo esattamente come se l'avessi scritto da solo. Gli spazi attorno a un separatore vengono
tolti e un `;` finale viene ignorato, quindi `n; s;` sono soltanto due comandi.

Per inviare un vero punto e virgola, raddoppialo: `say I went there;; it was fun` parte come un
solo comando con un solo `;` dentro.

Due cose non vengono mai divise, perché lì il punto e virgola significa già qualcosa: le righe
della console di script (`/`), dove `;` separa le istruzioni Lua, e le righe `.walk`/`.seq`, dove
se ne occupa l'interprete delle sequenze. Nemmeno ciò che un trigger, un timer o un plugin invia a
**World**: il separatore è per quello che scrive una persona, e un plugin che invia `say a;b`
intende un solo comando. Una regola la cui destinazione è **Client** è l'unica eccezione (vedi
[Reaching a plugin from a rule](Scrye-Guide.md#reaching-a-plugin-from-a-rule) nel manuale
inglese). I link cliccabili inviati dal *MUD* (MXP `<SEND>`) sono presi alla lettera: un clic deve
essere un comando.

## Comandi del client

Una manciata di comandi è gestita da Scrye stesso invece di essere inviata al MUD. Cominciano
tutti con un punto, e vengono intercettati prima che i plugin li vedano, quindi un plugin non può
sovrapporsi a uno di essi.

| Comando | Che cosa fa |
|---|---|
| `.log` | **Inizia a registrare su file l'output di questa sessione.** Tutto ciò che appare nel pannello dell'output, come testo semplice. |
| `.log html` | Lo stesso, ma in un file HTML autonomo che conserva i colori. |
| `.log off` | Ferma la registrazione. Anche un semplice `.log` mentre si sta già registrando la ferma. |
| `.history` | Se i comandi e l'output di questo personaggio vengono conservati quando la scheda si chiude. `.history on` / `.history off` lo attiva e disattiva (attivo per impostazione predefinita); off elimina anche ciò che era stato salvato. |
| `.walk north;north;east x3;wait 2` | Esegue un percorso improvvisato. `x3` ripete un passo, `wait N` fa una pausa. |
| `.seq <nome>` | Esegue una sequenza salvata; oppure sceglila nella **barra delle sequenze** sopra la riga di comando e premi Run. |
| `.stop` · `.pause` · `.resume` | Controllano il percorso o la sequenza in esecuzione. Gli stessi tre pulsanti compaiono nella barra delle sequenze mentre qualcosa è in esecuzione. |
| `.all <comando>` | Invia un comando a **tutti** i mondi collegati. |
| `.idle` | Mostra o imposta l'idle guard (`.idle on`, `.idle off`, `.idle 300`, `.idle 10m`). Il pulsante **Idle** nella barra inferiore lo attiva e disattiva; il comando serve a impostare il limite. |
| `.antiidle` | Mostra o imposta l'anti-idle, che preme Invio per te quando al MUD non è stato inviato nulla per tre minuti (`.antiidle on`, `.antiidle off`, `.antiidle 180`, `.antiidle 3m`, `.antiidle away 30`, `.antiidle away off`). Disattivato per impostazione predefinita. Il pulsante **Anti-idle** nella barra inferiore lo attiva e disattiva; il resto è nel [manuale inglese](Scrye-Guide.md#the-anti-idle). |
| `.tts` | Attiva o disattiva la sintesi vocale (solo Windows). |
| `.ts` / `.timestamps` | Attiva o disattiva la colonna HH:mm:ss nei pannelli dell'output e di cattura (oppure il pulsante **⏱ Time** nella barra inferiore). |
| `.companion` | Il companion mobile: vedi la sua sezione più sotto. |
| `.mip` | Controlla se la struttura del flusso MIP è cambiata (vedi il manuale inglese). |
| `.mip fields` | Elenca ciò che questo personaggio riceve davvero: ogni campo, chiave e tipo di frame. |
| `.gmcp` · `.mxp` · `.profile` | Che cosa contiene il flusso GMCP, quali tag MXP invia il server e dove va il tempo dei plugin (vedi il manuale inglese). |
| `.import <file>` | Legge un file mondo di MUSHclient (`.mcl`) o un plugin esportato e dice che cosa verrebbe importato. Aggiungi `apply` per tenerlo. |
| `.reconnect` | Ricollega subito questo mondo: dopo una caduta, mentre la riconnessione automatica è in attesa, o per sostituire una connessione che si comporta in modo strano. Il pulsante **⟳ Reconnect** a sinistra nella barra inferiore fa lo stesso e compare quando il mondo è scollegato. |

### Portare le regole da MUSHclient

`.import <percorso di un .mcl>` legge un file mondo di MUSHclient e riferisce che cosa ha trovato,
senza cambiare nulla. Aggiungi `apply` per tenerlo:

```
.import C:\mush\worlds\3scapes.mcl
.import C:\mush\worlds\3scapes.mcl apply
```

La maggior parte di un insieme di regole scritto a mano passa invariata: `match`, `regexp`,
`sequence`, `group`, `keep_evaluating`, `one_shot`, `repeat` e `omit_from_output` significano la
stessa cosa nei due client, i caratteri jolly `*` e `?` di MUSHclient (senza regex) sono quelli
che Scrye compila già, e `%1`–`%9` nel testo da inviare non va riscritto. Trigger, alias, timer a
intervallo, macro e variabili passano tutti, comprese le regole *Send to Execute* di MUSHclient,
che finiscono sulla destinazione **Client** di Scrye. Tutto ciò che il file non aveva già messo in
un gruppo viene messo in uno che porta il nome del file, così in Settings è una sola intestazione
richiusa e una sola cosa da eliminare se cambi idea. Importare due volte lo stesso file aggiorna
le sue regole invece di raddoppiarle.

Ciò che **non** passa viene elencato, con il motivo, invece di essere importato a metà:

- **Regole con script.** L'XML indica solo il nome della funzione; il codice Lua sta nel blocco
  `<script>` del plugin e va portato a mano. Un trigger che scatta e non fa nulla è peggio di un
  trigger che sai mancare.
- **Timer a orario fisso** – i timer di Scrye si ripetono a intervallo.
- **Le destinazioni notepad, riga di stato e file di log**, per cui Scrye non ha un equivalente.
  Anche un invio di tipo speedwalk viene saltato, rimandandoti a `.walk` e alle sequenze.

Tre cose vengono importate ma segnalate nel rapporto: i trigger su più righe (passano con il loro
numero di righe; Scrye ne fa scattare uno una volta sola, quando arriva l'ultima riga del blocco,
mentre MUSHclient può farlo scattare ancora finché il blocco è nella sua finestra), le regole che
usano l'espansione `@variabile` (convertite per te: `@name` diventa `${name}` e `@!name` diventa
`${!name}`, nel pattern e nell'invio; controlla che siano passate anche le variabili stesse), e le
regole regex senza l'impostazione `ignore_case`, che passano come sensibili a maiuscole e
minuscole perché in questo formato un flag assente è una risposta vera. I trigger di colore
stampano il colore ottenuto accanto al numero da cui proviene, così puoi confrontarne uno con il
campione di MUSHclient prima di tenere gli altri.

Inoltre, tutto ciò che comincia con **`/`** è Lua e non un comando del MUD: vedi
[The script console](Scrye-Guide.md#the-script-console) nel manuale inglese.

I log vengono scritti nella cartella dei log (`%APPDATA%/Scrye/logs`, oppure `~/.config/Scrye/logs`
su Linux e macOS). Il log contiene **solo l'output mostrato**: è la trascrizione di ciò che hai
visto, quindi il traffico di protocollo fuori banda, come MIP e GMCP, non c'è. I comandi che invii
al MUD *vengono* registrati, come righe `> comando`, allo stesso modo in cui appaiono sullo
schermo; i comandi `.` del client e le righe di script `/` no, perché non arrivano mai alla
sessione.

### Registrare automaticamente ogni sessione

Invece di ricordarti di `.log`, spunta **Log every session** nelle impostazioni di un profilo (con
**as HTML** accanto se vuoi conservare i colori). È una normale impostazione della cascata, quindi
è impostarla su un **Character** che la rende specifica del personaggio; ed è lì che serve di più,
perché il file prende il nome dal personaggio:

```
2026-08-14-Bjorn.log
2026-08-14-Bjorn-2.log     <- una seconda sessione nello stesso giorno
2026-08-14-Freya.html
```

Prima la data, così una cartella ordinata per nome è ordinata anche per giorno. Una seconda
sessione nello stesso giorno riceve `-2`, `-3` e così via, invece di sovrascrivere la prima.

Due cose le fa di proposito: una **riconnessione automatica continua a scrivere nello stesso
file** invece di cominciare un frammento per ogni caduta, e **`.log off` resta spento** per il
resto della sessione: un singhiozzo della linea non riattiva la registrazione dopo che l'hai
fermata esplicitamente. Un successivo `.log` riattiva entrambe le cose.

Se il log non può più essere scritto (il disco si è riempito, la cartella è sparita) si ferma da
solo e lo dice una volta (`[log] transcript stopped - could not write ...`), e il gioco continua a
essere mostrato normalmente. `.log` ne comincia uno nuovo, e la registrazione automatica ne
comincia uno alla connessione successiva.

## I profili e la cascata

Le impostazioni si risolvono attraverso una cascata a quattro livelli, dal più generale al più specifico:

**Global → MUD → Account → Character**

I livelli più profondi prevalgono per i valori singoli (tema, carattere), mentre le raccolte (trigger, alias, macro, variabili) si fondono tra i livelli. Significa che puoi impostare una cosa una volta a livello globale e cambiarla per un solo personaggio. Il livello **Global** si modifica in **Settings**; i livelli MUD/Account/Character si modificano dall'interfaccia dei mondi e dei profili.

Un MUD, un account o un personaggio non può essere creato o rinominato con un nome già in uso lì
(un account e un personaggio direttamente sotto il MUD condividono lo stesso insieme di nomi):
Save lo dice e non scrive nulla, invece di sostituire il profilo che ha quel nome.

**Fin dove arriva una regola.** Il punto in cui aggiungi un trigger, un alias, un timer, una
sequenza o una macro decide per chi viene eseguita:

| Aggiunta in | Eseguita per |
|---|---|
| **Settings** (il livello Global) | tutti i mondi: ogni personaggio di ogni account e MUD |
| **Edit** di un MUD | tutti su quel MUD |
| **Edit** di un account | ogni personaggio di quell'account |
| **Edit** di un personaggio | solo quel personaggio |

**Only for – alcuni personaggi, non tutti.** Ogni regola ha una casella **Only for** (per le
macro è la terza casella della riga). Lasciala vuota e la regola raggiunge tutti quelli che
raggiunge il suo livello; scrivi nomi di personaggi separati da virgole (`Eldran, Nille`) e viene
eseguita solo per quelli. Così un trigger per due dei tuoi tre personaggi va sull'account con
*Only for: Eldran, Nille*: una copia, non due. I nomi si confrontano senza distinguere maiuscole e
minuscole e per intero. Per tutti gli altri la regola semplicemente non c'è: non viene eseguita, e
non sostituisce una regola con lo stesso nome di un livello meno profondo. Una scheda collegata da
un account (o da un semplice MUD) invece che da un personaggio non ha nessuno da confrontare,
quindi le regole ristrette lì non valgono. Sotto ogni elenco di regole l'editor indica i
personaggi raggiunti dal suo livello, così vedi che cosa scrivere.

**Spostare una regola.** Sotto ogni elenco di trigger, alias, timer e sequenze ci sono un
selettore **move to…** e un pulsante **Move**: scegli un livello (Global, un MUD, un account o un
personaggio) e premi Move, e la regola selezionata lascia questo elenco. Nulla viene scritto
finché non premi **Save**: a quel punto la regola viene prima aggiunta al nuovo livello, e questo
livello viene salvato senza di essa, così non può mai andare persa per strada (se un salvataggio
fallisce a metà ottieni una copia in entrambi i posti, non nessuna). **Cancel** la rimette dov'era.
Se il nuovo livello ha già una regola con quel nome, quella spostata diventa `nome (2)`. Le macro
restano in Settings (l'editor dei profili non ha una scheda Macros in cui mostrarne una spostata
altrove), quindi limita una macro con la sua casella **Only for**. Settings dice in alto che tutto
ciò che contiene vale per tutti i mondi.

## Automazione

- **Trigger** – corrispondono a righe dell'output del MUD (testo semplice o regex) e reagiscono: inviano comandi e/o eseguono script. Un trigger può inviare **più comandi**: scrivili ciascuno su una riga.
- **Alias** – corrispondono a ciò che scrivi *tu* e lo riscrivono o agiscono di conseguenza. Un alias che corrisponde consuma ciò che hai scritto.
- **Timer** – vengono eseguiti a intervallo.
- **Sequenze** – un elenco di comandi con un nome, da eseguire insieme (per esempio un percorso).
- **Evidenziazioni** (highlights) – ricolorano il testo corrispondente nell'output senza cambiare altro.
- **Macro / tasti rapidi** – associa un tasto (per esempio `F1`, `Ctrl+K`, `NumPad1`) all'invio di un comando o a un'azione. I tasti di operazione del tastierino numerico si chiamano `NumPlus`, `NumMinus`, `NumMultiply`, `NumDivide` e `NumDecimal` (nomi a parole, perché `+` e `-` separano le parti di un tasto come `Ctrl+K`). Un tasto senza macro scrive il proprio carattere come al solito. Le macro scattano dalla riga di comando e dal resto della finestra, ma **non mentre scrivi in un'altra casella di testo** (il campo di un pannello di un plugin, un filtro, un campo di Settings), quindi lì un tasto del tastierino associato a una macro scrive la sua cifra invece di farti camminare.
- **Un limite di tempo per i tuoi pattern.** Un'espressione regolare può essere scritta in modo da impiegare praticamente un'eternità su certe righe: `(a+)+$` è l'esempio classico, ed è facile portarsene dietro una da MUSHclient senza accorgersene. Un trigger o un alias il cui pattern impiega più di 250 ms su una riga viene saltato per quella riga (gli altri vengono eseguiti comunque), e Scrye dice una volta di quale regola si trattava. Riscrivila; fino ad allora semplicemente non corrisponde mai alle righe su cui si blocca.

Tutto questo si modifica in Settings (Global) oppure per mondo/personaggio.

Gli argomenti più avanzati sono nel manuale inglese:
[variabili in un pattern](Scrye-Guide.md#variables-in-a-pattern),
[trigger su più righe](Scrye-Guide.md#triggers-over-several-lines),
[scattare per ogni corrispondenza su una riga](Scrye-Guide.md#firing-for-every-match-on-a-line) e
come spostare una regola in un plugin con **Copy Lua**.

### Trovare le cose in un elenco lungo

Ogni elenco di regole in Settings e nell'editor di un mondo è **ordinato dalla A alla Z** e ha sopra una **casella di filtro** che cerca nel nome, nel pattern e nel gruppo mentre scrivi.

Trigger, alias e timer hanno anche un campo **Group**, e l'elenco disegna un'intestazione richiudibile per gruppo con le regole ordinate al suo interno: clicca su un'intestazione per richiuderla. Tutto ciò che non ha un gruppo si raccoglie sotto *(no group)* in fondo. I gruppi sono solo un'etichetta scelta da te, quindi usa le suddivisioni con cui ragioni davvero: `combat`, `travel`, `guild`. Servono due volte, perché un plugin o uno script può attivare e disattivare un intero gruppo in una volta invece di andare a cercare ogni regola.

Due cose da sapere sull'ordinamento. Riguarda **solo la visualizzazione**: il file conserva l'ordine in cui hai aggiunto le cose, e l'ordine di corrispondenza non è comunque mai dipeso da questo elenco: il motore ordina le regole per il loro numero **Sequence** (il più basso viene eseguito prima), ed è quello il campo da usare quando un trigger deve davvero precederne un altro. E l'elenco si riordina quando *lasci* una regola, non mentre scrivi, quindi rinominare qualcosa non lo fa saltare sotto il cursore a metà modifica.

## Aspetto

In **Settings → Appearance**:

- **Theme** – diversi schemi di colori scuri e chiari con accenti differenti. Il **pannello dell'output del gioco resta quasi nero in ogni schema**, così i colori del MUD si leggono sempre correttamente, anche con Light. Lo schema **Void (black on black)** porta l'idea fino in fondo: output nero puro *e* pannelli neri puri, con i bordi a dare la struttura.
- **MUD colors (ANSI palette)** – scegli come vengono resi i codici di colore ANSI del MUD:
  - **Modern (xterm)** – la tavolozza xterm/VGA, più morbida (predefinita).
  - **MUSHclient (classic)** – la tavolozza predefinita di MUSHclient (colori brillanti primari puri, giallo oliva), se vuoi che appaia esattamente come MUSHclient. Vale per il nuovo output.
- **Font** – un elenco dei caratteri **a spaziatura fissa** installati sul tuo computer, con anteprima dal vivo. L'output di un MUD richiede un carattere a larghezza fissa perché le colonne si allineino; il selettore elenca solo quelli, così non puoi rovinare l'allineamento per sbaglio. C'è anche una casella "Advanced" per una catena di riserva personalizzata, separata da virgole.
- **Font size** – la dimensione del carattere.

Scrye inoltre schiarisce il testo quasi nero inviato dal MUD, così resta leggibile sullo sfondo scuro; i colori brillanti non vengono toccati.

## Pannelli HUD

I plugin possono aggiungere **pannelli HUD**: piccoli riquadri fluttuanti (barre di stato, indicatori, mappe, pulsanti) che stanno sopra l'output e restano sincronizzati con lo stato del gioco. Puoi **trascinare i pannelli** dal titolo per riposizionarli in modo che non si sovrappongano, e **ridimensionarli** trascinando la maniglia nell'angolo in basso a destra; un pannello più piccolo del suo contenuto scorre, e un **doppio clic sulla maniglia** lo riporta alla dimensione automatica. Sia il trascinamento sia il ridimensionamento **si agganciano agli allineamenti** (i bordi dell'area dell'output e i bordi degli altri pannelli), così le pile si allineano senza andare a caccia di pixel; **tieni premuto Alt** mentre trascini per un posizionamento libero, al pixel. Posizioni e dimensioni vengono ricordate per mondo.

### Libri – più pannelli nello stesso posto

Su uno schermo più piccolo i pannelli si affollano. Un **libro** ne impila diversi nello stesso
posto e ne mostra uno alla volta, con una fila di **schede** sotto il titolo per passare dall'uno
all'altro: i pannelli dei Vichinghi in un libro e, per esempio, Farmer, Map e Vitals in un altro.

- **Crea un libro** trascinando un pannello dal titolo e rilasciandolo sul **titolo di un altro
  pannello**: il bordo di quel pannello si illumina quando il rilascio verrà accettato. I due
  diventano un libro, con in vista quello che hai rilasciato. Rilascia altri pannelli sul titolo
  del libro per aggiungere pagine. Rilasciando altrove il pannello viene solo spostato, come
  prima.
- **Cambia pagina** cliccando su una scheda. La pagina si apre dov'è il libro, con le dimensioni
  del libro.
- **Sposta, ridimensiona o arrotola** la pagina in vista e tutto il libro la segue.
- **Togli una pagina** con **⤴** accanto al suo titolo; viene posata accanto al libro. Un libro
  rimasto con una sola pagina torna a essere un pannello singolo.
- **Le pagine continuano a funzionare.** Una pagina non in vista semplicemente non viene
  disegnata: il plugin, i suoi valori e i suoi timer vanno avanti, quindi è aggiornata nel momento
  in cui ci passi. Una pagina il cui plugin disattivi lascia le schede e torna nel suo libro
  quando lo riattivi.
- Un pannello che ha schede proprie (Viking Status, Farmer) le mantiene dentro la sua pagina.
- Un plugin può tenere il proprio pannello fuori dai libri, se deve restare sempre in vista.

I libri vengono salvati per mondo insieme al resto della disposizione.

## Pannelli di cattura

Un **capture pane** (pannello di cattura) è un pannello scorrevole separato che raccoglie determinate righe: per esempio tutti i canali di chat e i tell instradati in un unico pannello "Chats". I plugin (e i trigger) possono instradare righe in pannelli con un nome. Mostra e nascondi le aree dei pannelli, sopra e sotto l'output, con il pulsante **Panes** nella barra inferiore.

I pannelli compaiono da soli. Un plugin che cattura in un pannello lo dichiara nel proprio manifest, quindi attivando il plugin il pannello viene creato subito: non devi aprire l'area dei pannelli e aspettare che arrivi qualcosa. Un pannello in cui instrada un trigger viene creato la prima volta che vi arriva una riga. In entrambi i casi la disposizione viene ricordata per mondo, quindi torna dove l'avevi lasciata.

**Chiudi un pannello e resta chiuso**, anche tra un riavvio e l'altro, e anche se un plugin lo dichiara. Ritorna solo se vi viene davvero instradata una riga, e a quel punto dentro c'è qualcosa che vale la pena leggere.

**Clic destro sulla scheda di un pannello** per ciò che non si può fare in altro modo:

- **Move to top** / **Move to bottom** / **Move to right side** – ancora il pannello sopra l'output, lungo il fondo o lungo il bordo destro. L'area superiore compare quando vi viene spostato un pannello (e scompare quando l'ultimo se ne va); trascina la linea tra essa e l'output per renderla più alta o più bassa.
- **Float as window** – lo stacca in una finestra propria, comodo su un secondo monitor.
- **Close pane** – chiude il pannello.

**Un ⚙ sulla scheda di un pannello** apre le impostazioni del plugin che lo riempie: per Chats, i canali
e i loro colori. Fai di nuovo clic su ⚙, oppure su **✕**, per chiuderle.

Chiudere la finestra di un pannello staccato lo rimette dov'era ancorato prima (in alto, in basso o a destra).

## Plugin

I plugin aggiungono comandi e pannelli HUD. Si gestiscono nel pannello **Plugins** di un mondo:

- I plugin sono **facoltativi per personaggio**: attivarne uno per un personaggio non lo aggiunge a tutti i personaggi.
- Ogni plugin può essere **attivato / disattivato / ricaricato / rimosso** (enable / disable / reload / remove).
- **Reload** rilegge dal disco lo script del plugin, quindi puoi modificare un plugin Lua e ricaricarlo al volo: non serve riavviare.
- **New plugin** crea un `plugin.json` e un `main.lua` funzionanti nella tua cartella personale dei plugin (con nome `my-plugin`, `my-plugin-2`, …): il modo più rapido per cominciarne uno senza scrivere un manifest a mano. **Open folder** apre quella cartella, e **↻** riesamina il disco cercando ciò che è stato aggiunto o rimosso al di fuori di Scrye. Un plugin in esecuzione di cui ↻ trova sul disco una nuova versione viene ricaricato dalla nuova copia.

### Il catalogo

**Catalogue**, in alto nel pannello Plugins, elenca i plugin pubblicati con le versioni di Scrye e adatti a questo mondo, ciascuno con la versione, la dimensione, ciò che dichiara di fare e la tua situazione:

- *not installed* – **Install** lo scarica nella tua cartella personale dei plugin. Arriva disattivato, come ogni plugin nuovo: attivalo nell'elenco degli installati per i personaggi che lo vogliono.
- *installed v1.4.0 → v1.5.0* – **Update** sostituisce la tua copia. Se era in esecuzione viene ricaricato subito.
- *installed* – hai questa versione. *you have v…, newer than this* – la tua copia è più avanti di quella pubblicata (una su cui stai lavorando).
- *cannot run on this Scrye* – richiede un'API dei plugin più recente di quella di questa build; aggiorna prima Scrye.

**Vieni avvisato degli aggiornamenti.** Pochi secondi dopo l'avvio Scrye legge il catalogo una volta e, se un plugin che usi ha lì una versione più recente, lo dice nella barra laterale sotto l'avviso della versione: "2 plugin updates: 3S Viking Status 2.27.5, 3S Viking Kingdom 1.1.0", con tutti elencati nel suggerimento. **Show** apre Plugins → Catalogue nel mondo che stai guardando, dove ci sono i pulsanti Update; **Later** lo nasconde fino al prossimo avvio. "Plugin che usi" significa attivati per almeno un profilo (un plugin incluso che nessuno ha attivato non viene mai nominato), e nulla viene installato senza il clic. Un plugin caricato dalla cartella aggiuntiva resta fuori: il catalogo non aggiorna quelli.

Ogni file viene verificato rispetto alla dimensione e allo SHA‑256 indicati dal catalogo prima che venga scritto qualcosa, e il plugin viene sostituito tutto insieme: un download fallito o manomesso lascia intatto ciò che avevi. **Refresh** rilegge l'elenco.

Aggiornare un plugin incluso in Scrye non tocca la cartella di Scrye: l'aggiornamento finisce nella tua cartella personale dei plugin, e viene caricata la copia con la **versione più alta**. Quindi oggi vince un aggiornamento, e quando una versione successiva di Scrye includerà una versione ancora più recente, sarà quella a subentrare senza che tu faccia nulla. **Remove** sulla copia aggiornata torna a quella inclusa (riattivala dopo: rimuovere disattiva un plugin). La cartella aggiuntiva dei plugin impostata in Global Settings prevale comunque su entrambe: il catalogo non aggiorna un plugin che carichi da lì.

Che cosa fa ciascun plugin incluso è descritto nel manuale inglese, in
[The plugins that ship with Scrye](Scrye-Guide.md#the-plugins-that-ship-with-scrye).

## Companion mobile

Scrye può mostrare una piccola app web sul telefono, così puoi leggere l'output, inviare comandi, tenere d'occhio i tuoi pannelli HUD e ricevere notifiche push quando sei lontano dal PC. Il computer resta al comando: mantiene la connessione ed esegue trigger e plugin, e il telefono è solo un'altra vista. Chiudi il telefono, torna un'ora dopo, e riprende da dove era rimasto; oppure prende una nuova istantanea se è stato via troppo a lungo.

### Attivarlo

Clicca su **📱 Companion** nella barra inferiore. Il pannello mostra se il server è in esecuzione, un **codice QR** da inquadrare con la fotocamera del telefono, il token di accesso e tutto ciò che in questo mondo può generare una notifica, e ti permette di cambiarlo. I trigger hanno una **casella Notify** (la modifica viene salvata nel profilo del personaggio collegato e vale subito, senza ricollegarsi); le impostazioni dei plugin compaiono sotto con interruttori attivi, e dove un plugin riporta un elenco (i nomi sorvegliati e i canali con notifica del plugin della chat) puoi aggiungere voci e toglierle con ✕. Da lì avvii e fermi il server.

Due tipi di trigger non si possono modificare dal pannello: uno **senza nome** ereditato da un livello di profilo meno profondo, perché la cascata fonde le regole per nome e non ci sarebbe nulla a cui agganciare la modifica, e qualsiasi trigger in un mondo **quick connect**, che non ha un profilo in cui salvare. Entrambi lo dicono sulla riga.

Il token è mostrato di proposito solo nel pannello. Un tempo veniva stampato nel pannello dell'output, il che significava che il log di sessione scriveva su disco una credenziale valida: il pannello lo evita del tutto.

Le stesse cose sono disponibili dalla riga di comando, più rapida in pieno combattimento:

| Comando | Che cosa fa |
|---|---|
| `.companion` | Avvia il server e apre il pannello. Stampa l'indirizzo e l'id di sessione di questo mondo. |
| `.companion status` | Se è in esecuzione, dove, e quanti telefoni sono registrati per le notifiche. |
| `.companion tailscale` | Come raggiungerlo da fuori casa: stampa il comando `tailscale serve` esatto da eseguire. |
| `.companion notify` | Elenca tutto ciò che in questo mondo può generare una notifica. |
| `.companion notify test` | Invia una notifica di prova a tutti i telefoni registrati. |
| `.companion off` | Ferma il server. |

Il server si lega **solo al loopback**. Sullo stesso computer è `http://127.0.0.1:4747`; per raggiungerlo da un telefono ti serve [Tailscale](https://tailscale.com) davanti, che ti dà anche HTTPS (senza, iOS non consente né le notifiche né l'installazione sulla schermata Home). `.companion tailscale` stampa l'unico comando che ti serve; la procedura completa, compresi i passaggi di accesso e di consenso che non sono ovvi, è in **[Scrye-Companion-Setup.it.md](Scrye-Companion-Setup.it.md)**.

Quando Tailscale è attivo, l'indirizzo per il telefono ha l'aspetto `https://desktop-xxxx.your-tailnet.ts.net/`: inquadra il codice QR del pannello invece di scriverlo. Se il telefono ha effettuato l'accesso alla stessa tailnet, Scrye lo riconosce dal suo accesso Tailscale e **non devi nemmeno digitare il token**. Il token è il ripiego per tutto ciò che è fuori dalla tailnet, e cambia a ogni avvio del server.

### Metterlo sulla schermata Home

**Su iPhone / iPad** fallo in **Safari**: Chrome su iOS non può installare app web, e su iOS le notifiche funzionano solo da un'app installata.

1. Apri l'indirizzo `https://…ts.net/` in Safari.
2. Tocca il pulsante **Condividi**, scorri verso il basso e tocca **Aggiungi alla schermata Home**.
3. Avvialo dall'icona sulla schermata Home. Funziona a schermo intero, senza la cornice del browser.

**Su Android** l'installazione è facoltativa. Chrome dà a una normale scheda tutto ciò che serve al companion, notifiche comprese: non esiste un equivalente della restrizione di iOS. Se vuoi comunque l'icona e la finestra a schermo intero, apri l'indirizzo in Chrome e usa **⋮ → Aggiungi a schermata Home** (oppure la richiesta di installazione che Chrome propone da sé). Funzionano anche Firefox e Samsung Internet.

### Usarlo

Tre schede in alto:

- **Output** – il testo del gioco, a colori, con una riga di comando, un pulsante **↑** per la cronologia e sotto un tastierino dei comandi.
- **Chat** – i tuoi pannelli di cattura (Chats, e gli altri in cui instradano i plugin), ciascuno in una propria sottoscheda.
- **Panels** – i tuoi pannelli HUD, disegnati dalle stesse specifiche usate dal desktop. Indicatori, barre e testo si aggiornano dal vivo; pulsanti, campi di inserimento e celle delle griglie di colori si possono toccare e richiamano le stesse funzioni dei plugin che sul desktop. I link cliccabili nel testo di un plugin funzionano con un tocco, quindi le azioni di un rapporto di un plugin (inviare una spedizione commerciale, prendere di mira una città, scegliere una rotta) si possono usare. Due eccezioni, solo per il desktop: le micro-icone delle griglie di colori sono sostituite dalla griglia di caratteri, e ciò che appare al passaggio del mouse non esiste su uno schermo tattile.

L'intestazione mostra il pallino della connessione, il personaggio e i parametri vitali. Il menu **⋯** cambia mondo e attiva le notifiche.

Una restrizione voluta: il telefono **non può eseguire script**. I comandi che cominciano con `/` (la console di script) vengono rifiutati da un dispositivo companion. Tutto il resto (comandi, alias, sequenze, pulsanti dei pannelli) funziona normalmente.

### Notifiche

Tocca **⋯ → Enable notifications** sul telefono e accetta la richiesta di autorizzazione. Poi esegui `.companion notify test` dal computer per verificare che arrivi. Su iOS il pulsante funziona solo quando Scrye è sulla schermata Home; su Android funziona subito.

Che cosa genera davvero una notifica:

- I **trigger** con **Notify** spuntato. `.companion notify` li elenca per il mondo corrente, compresi quelli al momento disattivati.
- I **plugin** che chiamano `scrye.notify()`. Non si possono elencare (il codice di un plugin può fare qualsiasi cosa), quindi l'elenco li menziona ma non può nominarli.

Su 3Scapes la fonte abituale è il plugin **3s-chat**. Notifica **i tell per impostazione predefinita** e nient'altro, così la tasca resta tranquilla durante le normali chiacchiere dei canali:

| Comando | Che cosa fa |
|---|---|
| `chat notify` | Mostra che cosa notifica in questo momento. |
| `chat notify tells off` \| `on` | Disattiva o riattiva le notifiche dei tell. |
| `chat notify <canale>` | Notifica anche per quel canale. |
| `chat unnotify <canale>` | Smette di notificare per quel canale. |
| `chat cooldown <secondi>` | Al massimo una notifica per canale sottoscritto in quel tempo (predefinito 30; 0 = ogni riga). |
| `chat watch <nome>` | Notifica (e fa un bip) quando quel nome compare in un messaggio di chat. |
| `chat unwatch <nome>` / `chat watched` | Ne toglie uno / li elenca. |
| `chat sound off` \| `on` | Silenzia solo il bip del PC: il telefono vibra comunque e il pannello segnala comunque. |

Tutto questo viene salvato per personaggio. L'interruttore del suono esiste perché il bip e la
notifica push servono a momenti diversi: seduto al PC potresti volere silenzio, mentre il telefono
deve comunque vibrare quando ti allontani.

**Il pannello Companion è il quadro d'insieme.** La sezione NOTIFICATIONS elenca i trigger con
Notify, e la sezione PLUGIN SOURCES sotto di essa mostra per che cosa ciascun plugin può far
vibrare il telefono, con un **pulsante on/off per riga** che esegue il comando del plugin stesso,
così cambi le fonti senza ricordare alcuna sintassi. Le fonti incluse:

| Plugin | Fonte | Predefinito | Comando |
|---|---|---|---|
| 3s-chat | Tell / suono / canali / nomi sorvegliati | tell attivi | `chat notify …` (tabella qui sopra) |
| 3s-raid-gmcp | Rientro della flotta; ogni invio automatico | spento | `araid notify fleet\|send on\|off` |
| 3s-chaossea | Il bot si ferma: obiettivo trovato, wimpy, stanze finite, idle guard | attivo | `cs notify on\|off` |
| 3s-stepper | Percorso finito / arrivato a casa / idle guard | attivo | `.set notify on\|off` |
| 3s-viking-status-gmcp | Ogni carro inviato dal commercio automatico | spento | `atrade notify on\|off` |
| 3s-viking-fx | Un effetto che sta per scadere | spento | `vfx notify on\|off` |
| 3k-chaossea | Il bot classico si ferma: obiettivo trovato, wimpy, bloccato, stanze finite, idle guard | attivo | `csc notify on\|off` |

Anche **3S Farmer** invia notifiche (quando si ferma o si parcheggia, e quando trova il giocatore che
gli hai chiesto di cercare), ma non ha un interruttore proprio e quindi non ha una riga nella sezione.

I plugin dei bot sono **attivi** per impostazione predefinita perché le loro notifiche arrivano
proprio quando il bot si è fermato e ti aspetta; quelle delle razzie e del commercio automatico
sono **spente** perché arrivano durante il funzionamento ordinario.

**Se non arriva nulla**, cerca il problema in quest'ordine:

1. `.companion status` – se dice **0 devices registered**, il telefono non si è mai iscritto. Gli
   interruttori nelle Impostazioni di iOS non creano un'iscrizione; tocca **Enable notifications**
   *dentro* l'app companion installata.
2. `.companion notify test` – il risultato è un verdetto vero, per esempio `delivered 1, pruned 0
   expired, 0 failed`. Un errore riporta la sua causa parola per parola dal servizio push
   (`403 from web.push.apple.com: {"reason":"BadJwtToken"}`), quindi una chiave guasta, un
   orologio sfasato o un messaggio troppo grande diventano una frase visibile invece di un
   silenzio.
3. Se la prova arriva ma il gioco non notifica mai, allora nulla è *configurato* per notificare.
   Imposta il flag **Notify** su un trigger o usa i comandi della chat qui sopra.

## Dove si trovano i file

Scrye conserva i propri dati sotto il tuo profilo utente:

| Che cosa | Posizione |
|---|---|
| Profili | `%APPDATA%/Scrye/profiles` |
| Archivio dei plugin (`scrye.store`) | `%APPDATA%/Scrye/plugin-data/<mondo>/<plugin-id>.json` |
| Log dei plugin (`scrye.log`) | `%APPDATA%/Scrye/logs/plugins/<mondo>/<plugin-id>.log` |
| Dati dei plugin condivisi dai personaggi di un MUD (per esempio 3S Map) | `%APPDATA%/Scrye/plugin-shared/<host>/<plugin-id>.json` |
| File che i plugin esportano per te | `%APPDATA%/Scrye/exports` |
| Disposizione dei pannelli | `%APPDATA%/Scrye/layouts/<mondo>.json` |
| Comandi e output salvati | `%APPDATA%/Scrye/session-history/<host>/<personaggio>.json` |
| Log di crash e di sessione | `%APPDATA%/Scrye/logs` |
| Plugin personali | `%APPDATA%/Scrye/plugins` (caricati anche dalla cartella `plugins` accanto al programma) |
| Suoni | `%APPDATA%/Scrye/sounds` |
| Chiave di firma push del companion | `%APPDATA%/Scrye/companion-vapid.json` (generata una volta; eliminandola si annulla la registrazione di tutti i telefoni) |
| Telefoni registrati | `%APPDATA%/Scrye/companion-push.json` |

(Su macOS/Linux "%APPDATA%" corrisponde alla cartella dei dati delle applicazioni della piattaforma, `~/.config` su Linux.)

---

Il seguito (ogni plugin in dettaglio, GMCP e MXP, la console di script e come scrivere i propri
plugin) è nel manuale inglese: **[Scrye-Guide.md](Scrye-Guide.md)**.
