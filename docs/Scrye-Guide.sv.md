[English](Scrye-Guide.md) · **Svenska** · [Italiano](Scrye-Guide.it.md)

# Scrye – kom igång

Scrye är en MUD-klient för flera plattformar (C# / .NET 10, gränssnitt i Avalonia). Den ansluter till textbaserade MUD:ar, visar deras ANSI/MXP-utdata och ger dig den vanliga automatiseringen – triggrar, alias, timrar, makron, markeringar – plus ett profilsystem, teman, fångstpaneler, MIP-flödet, ett **plugin**-system i Lua/JavaScript som kan lägga till kommandon och levande **HUD-paneler**, och en **mobilkompanjon** som speglar alltihop till telefonen.

**Det här är ett urval ur handboken, översatt till svenska** (2026-12-01, från Scrye 1.11.1; uppdaterat 2026-12-25). Det täcker det du behöver första gången du sätter upp klienten. Resten av handboken finns på engelska i [Scrye-Guide.md](Scrye-Guide.md):

- [skriptkonsolen](Scrye-Guide.md#the-script-console) och hur en regel når en plugin
- de avancerade triggerfunktionerna (variabler i mönster, triggrar över flera rader, Copy Lua)
- chatt från dina andra världar, GMCP och MXP
- [genomgången av varje medföljande plugin](Scrye-Guide.md#the-plugins-that-ship-with-scrye) och vikingasviten
- del 2, om att skriva egna plugins

> Själva programmet är på engelska, precis som spelet. Därför står knappar, menyer och kommandon på engelska i texten, så att de stämmer med det du ser på skärmen.

Innehåll: [Ansluta till en värld](#ansluta-till-en-värld) · [Huvudfönstret](#huvudfönstret) · [Flera kommandon på en gång](#flera-kommandon-på-en-gång) · [Klientkommandon](#klientkommandon) · [Profiler och kaskaden](#profiler-och-kaskaden) · [Automatisering](#automatisering) · [Utseende](#utseende) · [HUD-paneler](#hud-paneler) · [Fångstpaneler](#fångstpaneler) · [Plugins](#plugins) · [Mobilkompanjon](#mobilkompanjon) · [Var filerna ligger](#var-filerna-ligger)

---

## Ansluta till en värld

En "värld" är en anslutning till en MUD. Du kan ansluta på två sätt:

- **Quick connect** – skriv en värd och en port och kör. Det gäller bara för sessionen: inget sparas.
- **Sparade profiler** – en värld som består av en MUD, och valfritt ett konto (Account) och en karaktär (Character) under den. Sparade världar kommer ihåg sina inställningar och ansluter på samma sätt varje gång. Markera en nod i sidofältet och tryck **Connect**, eller **dubbelklicka på en karaktär**.

Varje ansluten värld får en egen flik med en utdatapanel och en kommandorad.

När en värld tappar anslutningen försöker Scrye igen på egen hand med allt längre pauser, och ger
upp efter ett tag. Så länge den är nere finns knappen **⟳ Reconnect** längst till vänster i den
nedre raden (eller skriv `.reconnect`): den ansluter igen i samma flik, med historiken kvar, och om
det inte går säger den varför. Att dubbelklicka på en karaktär vars flik redan är öppen går till
den fliken – och, om den har tappat anslutningen, återansluter den med profilen som den ser ut nu,
så att en värd eller ett lösenord du rättat sedan dess är det som används – i stället för att
öppna en andra flik.

Vill du inte att Scrye försöker igen på egen hand avmarkerar du **Reconnect automatically when the
connection drops**, under fälten för automatisk inloggning på profilens flik Connection.

**Slutet av sessionen finns kvar även när du stänger fliken eller Scrye.** För en sparad profil
sparas kommandohistoriken (Upp/Ner) och de senaste 1000 raderna utdata, med färger, per karaktär när
du kopplar från eller stänger fliken. Nästa gång du öppnar karaktären finns de där, ovanför en rad
som säger *end of saved output*. Det du skriver vid en lösenordsprompt sparas inte. Fångstpaneler
ingår inte (3S Chat sparar sina egna rader – se `chat history` i den engelska handboken), och inte
heller Quick connect. `.history off` stänger av det för karaktären och tar bort det som sparats.

**TLS** krypterar anslutningen och kontrollerar serverns certifikat. En server som använder ett
certifikat den själv har utfärdat klarar inte den kontrollen; för en server du vet gör så, kryssa
i **Accept self-signed** bredvid TLS (i en profil eller i Quick Connect). Det är avstängt som
standard, eftersom det godtar en bedragares certifikat lika gärna. (Före 1.10.7 slog TLS-krysset
på detta också; en profil som sparades då har det fortfarande ikryssat, så den ansluter som förut
tills du kryssar ur det.)

**Delete** i sidofältet tar bort den markerade MUD:en, kontot eller karaktären *och allt under
den* – varje konto, karaktär, trigger, alias, timer och inställning – så den frågar två gånger:
första tryckningen säger vad som skulle försvinna och gör om knappen till **Confirm delete**, och
en andra tryckning inom åtta sekunder genomför det. Markerar du något annat, eller väntar, går
knappen tillbaka.

**Ett "tryck Enter" före inloggningen.** Vissa MUD:ar stannar mellan sin välkomsttext och
inloggningsprompten och väntar på Enter – 3Scapes skriver `<Entering 3Scapes.  Enter your
character name or press enter to continue>` där. Scrye trycker åt dig, en gång per anslutning, och säger det (`* connect: pressed Enter for
you`). Den svarar bara på en rad som säger att Enter går vidare – "press enter to continue", eller ett ensamt
`[Hit return]` – och bara vid ytterdörren: efter det första du
skriver, det första svaret från den automatiska inloggningen eller sextio rader text är varje
senare "press return" ditt att svara på. *(Nytt i 1.11.1.)*

**En prompt som inte avslutar sin rad.** Vissa MUD:ar skickar en prompt utan både radbrytning och
telnet-markören GA/EOR som säger "det här är en prompt" (`What is your name: ` och ett ensamt `> `
är de vanliga). Scrye visar en sådan rad när servern har varit tyst i ungefär en tredjedels
sekund, som en prompt, så att triggrar, automatisk inloggning och plugins ser den direkt och inte
först när nästa text kommer. Bara sådant som ser ut som en prompt – som slutar på `>`, `:`, `?`,
`]`, `)` eller `#` – visas i förväg; en halv mening klipps aldrig, och radbrytningen som servern
skickar efter prompten ger ingen tom rad. På en MUD som markerar sina prompter med GA/EOR kliver
det här åt sidan.

**Text som hamnar på promptens rad.** På samma MUD:ar kan något som händer precis efter ett
kommandos svar komma innan den tredjedels sekunden har gått, utan egen radbrytning:
`> Erm arrives, following Akida.` – en enda rad, och ingen prompt för det som väntar på en. Text som
kommer efter ett ensamt väntande `> ` avslutar därför prompten som en egen rad först, så att texten
får sin egen rad och triggrar som är förankrade vid radens början hittar den. Det gäller bara det
ensamma `> ` (inte `HP: 100 >`, inte `>text`), och inte på en MUD som markerar sina prompter med
GA/EOR.

## Huvudfönstret

- **Utdatapanelen** – MUD:ens text, med ANSI-färger, MXP-länkar och klickbara kommandolänkar. Den har sin egen historik; rulla uppåt för att läsa bakåt, så hoppar den tillbaka till botten när ny text kommer.
  Varje världs utdata- och chattpaneler behåller sin plats när du byter till en annan karaktärs flik och tillbaka: vid den nyaste raden om det var där du var, eller vid raden du läste om du hade rullat upp (och raderna som kom under tiden räknas på brickan **▼ new lines**).
  Dra för att markera, och sedan **Ctrl+C** eller högerklicka för att kopiera. Menyn har också **Copy as ANSI** och **Copy as HTML**, som behåller färgerna – praktiskt när en strid ska klistras in på ett forum eller i en felrapport. **Ctrl+A** markerar hela historiken.
- **Kommandoraden** – skriv ett kommando och tryck **Enter** för att skicka det. Bra tangenter:
  - **Upp / Ner** – gå fram och tillbaka genom hela kommandohistoriken. Samma kommando kommer
    aldrig upp två gånger, hur många gånger du än har kört det.
  - **Ctrl+Upp / Alt+Upp** (och Ner) – samma vandring, **filtrerad på det du redan har skrivit**:
    skriv `vtrade `, håll Ctrl eller Alt och tryck Upp, så bläddrar du bara bland
    vtrade-kommandona. Filtret är texten *före markören*, så du kan stanna mitt i raden och
    filtrera på en början, och det låses när vandringen startar – ändrar du i rutan börjar en ny.
    Alt+Upp är MUSHclients tangent för detta; Ctrl+Upp gör samma sak.
  - **Tab** – komplettera ordet under markören från ord som setts i utdatan.
  - **PgUp / PgDown** – bläddra sidvis i historiken. De fungerar var som helst i fönstret –
    kommandoraden, utdatapanelen, en HUD-panel – så du behöver aldrig klicka i utdatan först. I
    en fångstpanel bläddrar de i *den* panelen, som håller sin egen plats. Undantagen är
    kontroller med egna sidor (en flerradig ruta, en lista, världsträdet) och fönstren
    Settings/Edit world, som behåller tangenterna medan de är öppna. En rad överlappar mellan
    sidorna; bläddrar du tillbaka till botten följer panelen de nyaste raderna igen.
  - **Ctrl+End** – tillbaka till nuet: brickan **▼ back to bottom** utan mus. **Ctrl+Home**
    hoppar till den äldsta raden som finns kvar. Liksom PgUp/PgDn flyttar de panelen du står i,
    annars den här världens historik.
  - **Ctrl+F** – öppna sökfältet för att söka i historiken.
  - **Esc** – töm inmatningen. Tryck igen på den tomma raden så är du också tillbaka i nuet.
  - Global Settings → Appearance har **Keep the last command in the input box**: efter Enter
    står kommandot kvar med texten markerad, så Enter ensamt upprepar det och det du skriver
    ersätter det. Avstängt som standard – rutan töms, som den alltid har gjort.
  - **Klistra in flera rader** – klistrar du in text med flera rader hålls raderna kvar tills du
    trycker Enter på en tom kommandorad (Esc kastar dem). De skickas precis som de är, utan
    alias och utan `;`-delning – bra för en hel anslagstavleanteckning. *(Nytt i 1.11.1.)*
- **Klicka nästan var som helst och börja skriva.** Kommandoraden tar tillbaka fokus efter ett
  klick som inte hade något bättre för sig – utdatan, en HUD-panel, en världsflik. Kontroller som
  använder tangentbordet behåller det: textrutor, knappar, världslistan, rullningslister, och
  utdatapanelen medan något är markerat, så Ctrl+C kopierar fortfarande det du just drog över.
  Brickan **▼ back to bottom** är undantaget bland knapparna – den lämnar tillbaka tangentbordet,
  eftersom "ta mig tillbaka till nuet" är ögonblicket då du vill skriva.
- **F11** – helskärm av och på.
- **Ctrl+Tab** – byt till nästa anslutna världsflik; **Ctrl+Shift+Tab** till den föregående. Båda
  går runt, så med två karaktärer anslutna växlar båda tangenterna mellan dem. Världen du hamnar
  i har tangentbordet, redo att skriva. (De två tangenterna är klientens: ett makro bundet till
  Ctrl+Tab utlöses inte.)
- **Esc** i Settings, profilredigeraren eller Quick Connect är **Cancel** (inget sparas).
  **Enter** i Quick Connect ansluter. Medan något av dem är öppet är dina makron avstängda, så
  att skriva i deras fält alltid bara skriver.
- **Vilken Scrye, och finns det en nyare.** Sista raden i MUD-listan säger vilken version du kör
  (`Scrye v1.9.1`). Några sekunder efter start frågar Scrye GitHub om en nyare version finns ute,
  och i så fall visas ett meddelande ovanför Settings-knappen: *Scrye v1.9.2 is out* (håll muspekaren
  över det för versionsanteckningen), med **Get it** (öppnar versionssidan i webbläsaren),
  **Later** (döljer det till nästa start) och **Skip** (nämner aldrig den versionen igen – nästa
  nämns fortfarande). Ett klick på versionsraden kontrollerar igen på stället och säger vad den
  hittade. Den läser aldrig mer än en liten fil; inget laddas ner eller installeras åt dig, och en
  start utan nät visar helt enkelt ingenting.

## Flera kommandon på en gång

Ett semikolon skiljer kommandon åt, så en rad kan vara flera:

```
vtrade refine smithy transfer all;vtrade refine smelter transfer all;vtrade refine all fill
```

Varje del går sin egen väg genom aliasen, så `n;gg;s` utlöser aliaset `gg` i mitten precis som om
du hade skrivit det för sig. Mellanslag runt en avgränsare tas bort och ett avslutande `;`
ignoreras, så `n; s;` är bara två kommandon.

För att skicka ett riktigt semikolon, dubbla det: `say I went there;; it was fun` går ut som ett
kommando med ett `;` i.

Två saker delas aldrig, eftersom ett semikolon redan betyder något där: rader till skriptkonsolen
(`/`), där `;` skiljer Lua-satser åt, och rader med `.walk`/`.seq`, där sekvenstolken äger det.
Inte heller sådant som en trigger, en timer eller en plugin skickar till **World** – avgränsaren
är till för det en människa skriver, och en plugin som skickar `say a;b` menar ett kommando. En
regel vars mål är **Client** är det enda undantaget (se
[Reaching a plugin from a rule](Scrye-Guide.md#reaching-a-plugin-from-a-rule) i den engelska
handboken). Klickbara länkar som *MUD:en* skickar (MXP `<SEND>`) tas bokstavligt: ett klick ska
vara ett kommando.

## Klientkommandon

En handfull kommandon hanteras av Scrye självt i stället för att skickas till MUD:en. De börjar
alla med en punkt, och de fångas upp innan plugins ser dem, så en plugin kan inte skugga ett.

| Kommando | Vad det gör |
|---|---|
| `.log` | **Börja logga sessionens utdata till en fil.** Allt som visas i utdatapanelen, som ren text. |
| `.log html` | Samma sak, men en fristående HTML-fil som behåller färgerna. |
| `.log off` | Sluta logga. Ett ensamt `.log` medan loggning pågår stoppar den också. |
| `.history` | Om karaktärens kommandon och utdata ska finnas kvar när fliken stängs. `.history on` / `.history off` slår på och av (påslaget som standard); av tar också bort det som sparats. |
| `.walk north;north;east x3;wait 2` | Kör en tillfällig vandring. `x3` upprepar ett steg, `wait N` pausar. |
| `.seq <namn>` | Kör en sparad sekvens – eller välj den i **sekvensraden** ovanför inmatningen och tryck Run. |
| `.stop` · `.pause` · `.resume` | Styr den vandring eller sekvens som körs. Samma tre knappar finns i sekvensraden medan något körs. |
| `.all <kommando>` | Skicka ett kommando till **alla** anslutna världar. |
| `.idle` | Visa eller ställ in idle guard (`.idle on`, `.idle off`, `.idle 300`, `.idle 10m`). Knappen **Idle** i den nedre raden slår av och på; kommandot är sättet att ställa in gränsen. |
| `.antiidle` | Visa eller ställ in anti-idle, som trycker Enter åt dig när inget har skickats till MUD:en på tre minuter (`.antiidle on`, `.antiidle off`, `.antiidle 180`, `.antiidle 3m`, `.antiidle away 30`, `.antiidle away off`). Avstängt som standard. Knappen **Anti-idle** i den nedre raden slår av och på; mer står i [den engelska handboken](Scrye-Guide.md#the-anti-idle). |
| `.tts` | Slå av eller på text till tal (endast Windows). |
| `.ts` / `.timestamps` | Slå av eller på kolumnen med HH:mm:ss i utdata- och fångstpanelerna (eller knappen **⏱ Time** i den nedre raden). |
| `.companion` | Mobilkompanjonen – se dess eget avsnitt nedan. |
| `.mip` | Granska MIP-flödet efter strukturförändringar (se den engelska handboken). |
| `.mip fields` | Lista vad den här karaktären faktiskt tar emot – varje fält, nyckel och ramtyp. |
| `.gmcp` · `.mxp` · `.profile` | Vad GMCP-flödet innehåller, vilka MXP-taggar servern skickar och var pluginernas tid går (se den engelska handboken). |
| `.import <fil>` | Läs en världsfil från MUSHclient (`.mcl`) eller en exporterad plugin och säg vad som skulle följa med. Lägg till `apply` för att behålla det. |
| `.reconnect` | Anslut den här världen igen nu – efter att den tappats, medan den automatiska återanslutningen väntar, eller för att ersätta en anslutning som blivit konstig. Knappen **⟳ Reconnect** längst till vänster i den nedre raden gör samma sak och visas när världen är nere. |

### Ta med regler från MUSHclient

`.import <sökväg till en .mcl>` läser en världsfil från MUSHclient och rapporterar vad den hittade,
utan att ändra något. Lägg till `apply` för att behålla det:

```
.import C:\mush\worlds\3scapes.mcl
.import C:\mush\worlds\3scapes.mcl apply
```

Det mesta av en handskriven regeluppsättning följer med oförändrat – `match`, `regexp`,
`sequence`, `group`, `keep_evaluating`, `one_shot`, `repeat` och `omit_from_output` betyder samma
sak i båda klienterna, MUSHclients jokertecken `*` och `?` (utan regex) är de som Scrye redan
kompilerar, och `%1`–`%9` i sändtexten behöver inte skrivas om. Triggrar, alias, intervalltimrar,
makron och variabler följer alla med, även MUSHclients regler med *Send to Execute*, som hamnar på
Scryes mål **Client**. Allt som filen inte redan lagt i en grupp läggs i en som heter som filen,
så det blir en enda hopfälld rubrik i Settings och en enda sak att ta bort om du ångrar dig.
Importerar du samma fil två gånger uppdateras dess regler i stället för att dubbleras.

Det som **inte** följer med listas, med skälet, i stället för att importeras halvfungerande:

- **Skriptregler.** XML-filen namnger bara funktionen; Lua-koden ligger i pluginens
  `<script>`-block och måste flyttas över för hand. En trigger som utlöses och inte gör något är
  värre än en trigger du vet saknas.
- **Klockslagstimrar** – Scryes timrar upprepas med ett intervall.
- **Målen notepad, statusrad och loggfil**, som Scrye inte har någon motsvarighet till. En
  speedwalk-sändning hoppas också över, med en hänvisning till `.walk` och sekvenser.

Tre saker importeras men flaggas i rapporten: flerradiga triggrar (de följer med sitt radantal;
Scrye utlöser en sådan en gång, när blockets sista rad kommer, där MUSHclient kan utlösa den igen
medan blocket fortfarande är inom fönstret), regler som använder `@variabel` (omvandlas åt dig:
`@name` blir `${name}` och `@!name` blir `${!name}`, i mönstret och i sändtexten; kontrollera att
själva variablerna följde med), och regex-regler utan inställningen `ignore_case`, som blir
skiftlägeskänsliga eftersom en utelämnad flagga i det här formatet är ett verkligt svar.
Färgtriggrar skriver ut färgen de gav bredvid numret den kom från, så du kan jämföra en mot
MUSHclients egen färgruta innan du behåller resten.

Dessutom: allt som börjar med **`/`** är Lua och inget MUD-kommando – se
[The script console](Scrye-Guide.md#the-script-console) i den engelska handboken.

Loggar skrivs till loggmappen (`%APPDATA%/Scrye/logs`, eller `~/.config/Scrye/logs` på Linux och
macOS). Loggen innehåller **bara visad utdata** – den är en utskrift av det du såg, så
protokolltrafik vid sidan av, som MIP och GMCP, finns inte med. Kommandon du skickar till MUD:en
*sparas*, som rader med `> kommando`, på samma sätt som de ekas på skärmen; klientens `.`-kommandon
och skriptrader med `/` sparas inte, eftersom de aldrig når sessionen.

### Logga varje session automatiskt

I stället för att komma ihåg `.log` kan du kryssa i **Log every session** i en profils
inställningar (med **as HTML** bredvid om du vill behålla färgerna). Det är en vanlig
kaskadinställning, så att sätta den på en **Character** är det som gör den karaktärsspecifik – och
där gör den mest nytta, eftersom filen får namn efter karaktären:

```
2026-08-14-Bjorn.log
2026-08-14-Bjorn-2.log     <- en andra session samma dag
2026-08-14-Freya.html
```

Datumet först, så en mapp sorterad på namn är också sorterad på dag. En andra session samma dag
får `-2`, `-3` och så vidare i stället för att skriva över den första.

Två saker gör den med flit: en **automatisk återanslutning fortsätter skriva i samma fil** i
stället för att börja ett fragment per tappad anslutning, och **`.log off` förblir av** resten av
sessionen – ett hack i förbindelsen slår inte på loggningen igen när du uttryckligen har stoppat
den. Ett senare `.log` aktiverar båda igen.

Om loggen inte längre går att skriva – disken blev full, mappen försvann – stoppar den sig själv
och säger det en gång (`[log] transcript stopped - could not write ...`), och spelet fortsätter
visas som vanligt. `.log` börjar en ny, och den automatiska loggningen börjar en vid nästa
anslutning.

## Profiler och kaskaden

Inställningar bestäms genom en kaskad i fyra lager, från det mest allmänna till det mest specifika:

**Global → MUD → Account → Character**

Djupare lager vinner för enskilda värden (tema, typsnitt), och samlingar (triggrar, alias, makron, variabler) slås ihop över lagren. Det betyder att du kan ställa in något en gång globalt och ändra det för en enda karaktär. Lagret **Global** redigeras i **Settings**; lagren MUD/Account/Character redigeras från värld- och profilgränssnittet.

En MUD, ett konto eller en karaktär kan inte skapas eller döpas om med ett namn som redan används
där (ett konto och en karaktär direkt under MUD:en delar på samma namnuppsättning): Save säger
ifrån och skriver ingenting, i stället för att ersätta profilen som har namnet.

**Vart en regel når.** Var du lägger till en trigger, ett alias, en timer, en sekvens eller ett
makro avgör vem den körs för:

| Tillagd i | Körs för |
|---|---|
| **Settings** (lagret Global) | alla världar – varje karaktär på varje konto och MUD |
| en MUD:s **Edit** | alla på den MUD:en |
| ett kontos **Edit** | varje karaktär i det kontot |
| en karaktärs **Edit** | bara den karaktären |

**Only for – vissa karaktärer, inte alla.** Varje regel har en ruta **Only for** (makron har den
som tredje ruta på sin rad). Lämna den tom och regeln når alla som dess lager når; skriv
karaktärsnamn, kommaseparerade (`Eldran, Nille`), och den körs bara för de karaktärerna. En
trigger för två av dina tre karaktärer läggs alltså på kontot med *Only for: Eldran, Nille* – en
kopia, inte två. Namn matchas utan hänsyn till skiftläge och som hela namn. För alla andra finns
regeln helt enkelt inte: den körs inte, och den ersätter inte en regel med samma namn från ett
grundare lager. En flik som anslutits från ett konto (eller en ensam MUD) i stället för en
karaktär har ingen att matcha, så avgränsade regler gäller inte där. Under varje regellista
namnger redigeraren de karaktärer som dess lager når, så du ser vad du ska skriva.

**Flytta en regel.** Under varje lista med triggrar, alias, timrar och sekvenser finns en väljare
**move to…** och en knapp **Move**: välj ett lager – Global, en MUD, ett konto eller en karaktär –
och tryck Move, så lämnar den markerade regeln den här listan. Inget skrivs förrän du trycker
**Save**: då läggs regeln först till i sitt nya lager, och det här lagret sparas utan den, så den
kan aldrig gå förlorad på vägen (om en sparning misslyckas halvvägs får du en kopia på båda
ställena, inte ingen). **Cancel** lägger tillbaka den. Om det nya lagret redan har en regel med
det namnet blir den flyttade `namn (2)`. Makron stannar i Settings – profilredigeraren har ingen
Macros-flik att visa ett flyttat makro i – så begränsa ett makro med rutan **Only for** i
stället. Settings säger överst att allt där gäller för alla världar.

## Automatisering

- **Triggrar** – matchar rader i MUD:ens utdata (vanlig text eller regex) och reagerar: skickar kommandon och/eller kör skript. En trigger kan skicka **flera kommandon** – skriv dem på var sin rad.
- **Alias** – matchar det *du* skriver och skriver om det eller agerar på det. Ett alias som matchar förbrukar din inmatning.
- **Timrar** – körs med ett intervall.
- **Sekvenser** – en namngiven lista med kommandon som du kan köra tillsammans (till exempel en vandring).
- **Markeringar** (highlights) – färgar om matchande text i utdatan utan att ändra något annat.
- **Makron / tangentbindningar** – bind en tangent (till exempel `F1`, `Ctrl+K`, `NumPad1`) till att skicka ett kommando eller utföra en åtgärd. Det numeriska tangentbordets räknetangenter heter `NumPlus`, `NumMinus`, `NumMultiply`, `NumDivide` och `NumDecimal` (ordnamn, eftersom `+` och `-` skiljer delarna i en tangent som `Ctrl+K`). En tangent utan makro skriver sitt tecken som vanligt. Makron utlöses från kommandoraden och från resten av fönstret, men **inte medan du skriver i en annan textruta** – en pluginpanels inmatning, ett filter, ett fält i Settings – så en bunden siffertangent skriver sin siffra där i stället för att gå i väg med dig.
- **En tidsgräns för dina mönster.** Ett reguljärt uttryck kan skrivas så att det tar praktiskt taget en evighet på vissa rader – `(a+)+$` är det klassiska, och det är lätt att få med sig ett sådant från MUSHclient utan att märka det. En trigger eller ett alias vars mönster tar mer än 250 ms på en rad hoppas över för den raden (resten körs ändå), och Scrye säger en gång vilken regel det var. Skriv om den; tills dess matchar den helt enkelt aldrig de rader den fastnar på.

Allt detta kan redigeras i Settings (Global) eller per värld/karaktär.

Mer avancerat står i den engelska handboken:
[variabler i ett mönster](Scrye-Guide.md#variables-in-a-pattern),
[triggrar över flera rader](Scrye-Guide.md#triggers-over-several-lines),
[utlösning för varje träff på en rad](Scrye-Guide.md#firing-for-every-match-on-a-line) och hur du
flyttar en regel till en plugin med **Copy Lua**.

### Hitta i en lång lista

Varje regellista i Settings och i en världs redigerare är **sorterad A–Z** och har en **filterruta** ovanför som matchar på namn, mönster och grupp medan du skriver.

Triggrar, alias och timrar har också ett fält **Group**, och listan ritar en hopfällbar rubrik per grupp med reglerna sorterade inuti – klicka på en rubrik för att fälla ihop den. Allt utan grupp samlas under *(no group)* längst ner. Grupper är bara en etikett du väljer, så använd de indelningar du faktiskt tänker i: `combat`, `travel`, `guild`. De gör dubbel nytta, eftersom en plugin eller ett skript kan slå av och på en hel grupp på en gång i stället för att leta upp varje regel.

Två saker är bra att veta om ordningen. Den gäller **bara visningen** – filen behåller ordningen du lade till saker i, och matchningsordningen har ändå aldrig kommit från den här listan: motorn sorterar regler efter deras **Sequence**-nummer (lägre körs först), och det är det fältet du ska ta till när en trigger verkligen måste gå före en annan. Och listan sorteras om när du *lämnar* en regel, inte medan du skriver, så ett namnbyte får den inte att hoppa runt under markören mitt i redigeringen.

## Utseende

I **Settings → Appearance**:

- **Theme** – flera mörka och ljusa färgscheman med olika accentfärger. Spelets **utdatapanel förblir nästan svart i alla scheman** så att MUD:ens egna färger alltid blir rätt – även under Light. Schemat **Void (black on black)** drar det till sin spets: helsvart utdata *och* helsvarta paneler, där kantlinjerna bär strukturen.
- **MUD colors (ANSI palette)** – välj hur MUD:ens ANSI-färgkoder ska målas:
  - **Modern (xterm)** – den mjukare xterm/VGA-paletten (standard).
  - **MUSHclient (classic)** – MUSHclients standardpalett (rena, starka grundfärger, olivgult), om du vill att det ska se ut precis som i MUSHclient. Gäller ny utdata.
- **Font** – en lista över de typsnitt med **fast bredd** som finns installerade på datorn, med förhandsvisning. MUD-utdata kräver ett typsnitt med fast bredd för att kolumner ska stämma; väljaren listar bara sådana, så du inte kan förstöra justeringen av misstag. Det finns också en ruta "Advanced" för en egen kommaseparerad reservkedja.
- **Font size** – teckenstorlek.

Scrye lyfter också nästan svart text som MUD:en skickar, så att den går att läsa mot den mörka bakgrunden – starka färger lämnas orörda.

## HUD-paneler

Plugins kan bidra med **HUD-paneler** – små flytande rutor (statusrader, mätare, kartor, knappar) som ligger över utdatan och håller sig i takt med spelets tillstånd. Du kan **dra paneler** i titeln för att flytta dem så att de inte överlappar, och **ändra storlek** genom att dra i greppet i nedre högra hörnet – en panel som är mindre än sitt innehåll rullar, och ett **dubbelklick på greppet** återställer automatisk storlek. Både flytt och storleksändring **fäster mot linjer** – utdataytans kanter och de andra panelernas kanter – så staplar hamnar i linje utan pixeljakt; **håll Alt** medan du drar för fri, pixelexakt placering. Lägen och storlekar sparas per värld.

### Böcker – flera paneler på ett ställe

På en mindre skärm trängs panelerna. En **bok** staplar flera av dem på ett ställe och visar en i
taget, med en rad **flikar** under titeln för att växla mellan dem – vikingapanelerna i en bok, och
till exempel Farmer, Map och Vitals i en annan.

- **Gör en bok** genom att dra en panel i titeln och släppa den på **en annan panels titel**: den
  panelens kant lyser upp medan släppet kommer att tas emot. De två blir en bok, med den du
  släppte överst. Släpp fler paneler på bokens titel för att lägga till sidor. Släpper du någon
  annanstans flyttas panelen bara, som förut.
- **Växla** genom att klicka på en flik. Sidan öppnas där boken är, i bokens storlek.
- **Flytta, ändra storlek på eller rulla ihop** sidan som visas, så följer hela boken med.
- **Ta ut en sida** med **⤴** bredvid dess titel; den ställs bredvid boken. En bok som har en
  sida kvar blir en vanlig panel igen.
- **Sidorna fortsätter köra.** En sida som inte visas ritas bara inte – pluginen, dess värden och
  dess timrar fortsätter, så den är aktuell i samma stund du växlar till den. En sida vars plugin
  du stänger av lämnar flikarna och kommer tillbaka till sin bok när du slår på den igen.
- En panel som har egna flikar (Viking Status, Farmer) behåller dem inuti sin sida.
- En plugin kan hålla sin panel utanför böcker, om den alltid ska synas.

Böcker sparas per värld med resten av layouten.

## Fångstpaneler

En **capture pane** (fångstpanel) är en separat rullande panel som samlar vissa rader – till exempel alla chattkanaler och tells styrda till en enda panel, "Chats". Plugins (och triggrar) kan styra rader till namngivna paneler. Visa och dölj panelytorna – ovanför och under utdatan – med knappen **Panes** i den nedre raden.

Paneler dyker upp av sig själva. En plugin som fångar till en panel deklarerar den i sitt manifest, så när pluginen aktiveras skapas panelen direkt – du behöver inte öppna panelytan och vänta på att något ska komma. En panel som en trigger styr till skapas första gången en rad hamnar i den. I båda fallen sparas layouten per värld, så den kommer tillbaka där du lämnade den.

**Stäng en panel så förblir den stängd** – även över omstarter, och även om en plugin deklarerar den. Den kommer bara tillbaka om en rad faktiskt styrs till den, och då finns det något i den som är värt att läsa.

**Högerklicka på en panels flik** för det som inte går att göra på något annat sätt:

- **Move to top** / **Move to bottom** / **Move to right side** – docka panelen ovanför utdatan, längs nederkanten eller längs högerkanten. Den övre ytan visas när en panel flyttas dit (och försvinner när den sista lämnar); dra i linjen mellan den och utdatan för att göra den högre eller lägre.
- **Float as window** – lyft ut den i ett eget fönster, praktiskt på en andra skärm.
- **Close pane** – stäng panelen.

**Ett ⚙ på en panels flik** öppnar inställningarna för den plugin som fyller panelen – för Chats är det
kanalerna och deras färger. Klicka på det igen, eller på **✕**, för att stänga dem.

Stänger du fönstret för en utlyft panel hamnar den där den var dockad förut (uppe, nere eller till höger).

## Plugins

Plugins lägger till kommandon och HUD-paneler. Hantera dem i panelen **Plugins** för en värld:

- Plugins är **valfria per karaktär** – att aktivera en för en karaktär lägger inte till den för alla karaktärer.
- Varje plugin kan **aktiveras / stängas av / laddas om / tas bort** (enable / disable / reload / remove).
- **Reload** läser in pluginens skript från disken igen, så du kan ändra i en Lua-plugin och ladda om den under körning – ingen omstart behövs.
- **New plugin** skapar en fungerande `plugin.json` och `main.lua` i din egen pluginmapp (med namnet `my-plugin`, `my-plugin-2`, …) – det snabbaste sättet att börja på en utan att skriva ett manifest för hand. **Open folder** öppnar den mappen, och **↻** söker igenom disken efter sådant som lagts till eller tagits bort utanför Scrye. En plugin som körs när ↻ hittar en ny version av den på disken laddas om från den nya kopian.

### Katalogen

**Catalogue** överst i Plugins-panelen listar de plugins som publiceras med Scryes versioner och som passar den här världen, var och en med version, storlek, vad den uppger att den kommer att göra, och var du står:

- *not installed* – **Install** laddar ner den till din egen pluginmapp. Den kommer avstängd, som alla nya plugins: slå på den i listan över installerade för de karaktärer som vill ha den.
- *installed v1.4.0 → v1.5.0* – **Update** ersätter din kopia. Om den kördes laddas den om direkt.
- *installed* – du har den här versionen. *you have v…, newer than this* – din kopia är nyare än den publicerade (en du arbetar på).
- *cannot run on this Scrye* – den kräver ett nyare plugin-API än det här bygget har; uppdatera Scrye först.

**Du får veta om uppdateringar.** Några sekunder efter att Scrye startat läser den katalogen en gång och säger, om någon plugin du använder finns i nyare version där, till i sidofältet under versionsmeddelandet – "2 plugin updates: 3S Viking Status 2.27.5, 3S Viking Kingdom 1.1.0", med alla uppräknade i verktygstipset. **Show** öppnar Plugins → Catalogue i världen du tittar på, där Update-knapparna finns; **Later** döljer det till nästa start. "Plugins du använder" betyder påslagna för minst en profil – en medföljande plugin som ingen har aktiverat nämns aldrig – och inget installeras utan klicket. En plugin som laddas från den extra mappen lämnas utanför: katalogen uppdaterar inte sådana.

Varje fil kontrolleras mot storleken och SHA‑256-summan som katalogen anger innan något skrivs, och pluginen byts in som en helhet: en misslyckad eller manipulerad nedladdning lämnar det du hade orört. **Refresh** läser listan igen.

Att uppdatera en plugin som följer med Scrye rör inte Scryes egen mapp: uppdateringen hamnar i din egen pluginmapp, och den kopia som har **högst version** är den som laddas. En uppdatering vinner alltså i dag, och när en senare Scrye-version skickar med en ännu nyare version tar den över utan att du gör något. **Remove** på den uppdaterade kopian går tillbaka till den medföljande (slå på den igen efteråt – att ta bort stänger av en plugin). Den extra pluginmappen från Global Settings går fortfarande före båda – katalogen uppdaterar inte en plugin du laddar därifrån.

Vad varje medföljande plugin gör står i den engelska handboken, under
[The plugins that ship with Scrye](Scrye-Guide.md#the-plugins-that-ship-with-scrye).

## Mobilkompanjon

Scrye kan visa en liten webbapp på telefonen så att du kan läsa utdata, skicka kommandon, hålla ett öga på dina HUD-paneler och få pushaviseringar när du inte sitter vid datorn. Datorn bestämmer fortfarande: den håller anslutningen och kör triggrar och plugins, och telefonen är bara en vy till. Stäng telefonen, kom tillbaka en timme senare, så fortsätter den där den slutade – eller tar en ny ögonblicksbild om den varit borta för länge.

### Slå på den

Klicka på **📱 Companion** i den nedre raden. Panelen visar om servern körs, en **QR-kod** att rikta telefonens kamera mot, åtkomsttoken och allt i den här världen som kan ge en avisering – och låter dig ändra det. Triggrar har en **kryssruta Notify** (ändringen sparas i den anslutna karaktärens profil och gäller direkt, utan återanslutning); pluginernas inställningar visas under med levande reglage, och där en plugin redovisar en lista – chattpluginens bevakade namn och aviserande kanaler – kan du lägga till poster och ta bort dem med ✕. Starta och stoppa servern därifrån.

Två slags triggrar går inte att ändra från panelen: en **namnlös** som ärvts från ett grundare profillager, eftersom kaskaden slår ihop regler på namn och det inte skulle finnas något att fästa ändringen vid, och alla triggrar i en **quick connect**-värld, som inte har någon profil att spara i. Båda säger det på raden.

Token visas med flit bara i panelen. Förut skrevs den ut i utdatapanelen, vilket innebar att sessionsloggningen skrev en giltig inloggningsuppgift till disken – panelen undviker det helt.

Samma saker finns på kommandoraden, vilket går fortare mitt i en strid:

| Kommando | Vad det gör |
|---|---|
| `.companion` | Starta servern och öppna panelen. Skriver ut adressen och den här världens sessions-id. |
| `.companion status` | Körs den, var, och hur många telefoner som är registrerade för aviseringar. |
| `.companion tailscale` | Hur du når den utanför hemmet – skriver ut det exakta `tailscale serve`-kommandot att köra. |
| `.companion notify` | Lista allt i den här världen som kan ge en avisering. |
| `.companion notify test` | Skicka en testavisering till alla registrerade telefoner. |
| `.companion off` | Stoppa servern. |

Servern binder **bara till loopback**. På samma dator är det `http://127.0.0.1:4747`; för att nå den från en telefon behöver du [Tailscale](https://tailscale.com) framför, vilket också ger dig HTTPS (iOS tillåter varken aviseringar eller installation på hemskärmen utan det). `.companion tailscale` skriver ut det enda kommando du behöver; hela genomgången – med inloggnings- och godkännandestegen som inte är självklara – står i **[Scrye-Companion-Setup.sv.md](Scrye-Companion-Setup.sv.md)**.

När Tailscale väl serverar ser telefonens adress ut som `https://desktop-xxxx.your-tailnet.ts.net/` – skanna panelens QR-kod i stället för att skriva in den. Om telefonen är inloggad på samma tailnet känner Scrye igen den på dess Tailscale-inloggning och **du skriver aldrig in någon token heller**. Token är reserven för allt utanför tailnetet, och den byts varje gång servern startar.

### Lägga den på hemskärmen

**På iPhone / iPad** gör du det här i **Safari** – Chrome på iOS kan inte installera webbappar, och aviseringar på iOS fungerar bara från en installerad app.

1. Öppna adressen `https://…ts.net/` i Safari.
2. Tryck på knappen **Dela**, rulla ner och tryck **Lägg till på hemskärmen**.
3. Starta den från ikonen på hemskärmen. Den körs i helskärm utan webbläsarens ramar.

**På Android** är installationen valfri. Chrome ger en vanlig flik allt kompanjonen behöver, aviseringar inräknade – det finns ingen motsvarighet till iOS-begränsningen. Vill du ändå ha ikonen och helskärmsfönstret öppnar du adressen i Chrome och väljer **⋮ → Lägg till på startskärmen** (eller installationsfrågan som Chrome själv visar). Firefox och Samsung Internet fungerar också.

### Använda den

Tre flikar överst:

- **Output** – spelets text, i färg, med en kommandorad, en historikknapp **↑** och en kommandoplatta under.
- **Chat** – dina fångstpaneler (Chats, och andra som plugins styr till), var och en på en egen underflik.
- **Panels** – dina HUD-paneler, ritade från samma specifikationer som datorn använder. Mätare, staplar och text uppdateras direkt; knappar, inmatningsfält och rutor i färgrutnät går alla att trycka på och anropar samma pluginfunktioner som på datorn. Klickbara länkar i en plugins text fungerar med ett tryck, så åtgärderna i en pluginrapport (skicka en handelsfärd, sikta på en stad, välja en rutt) går att använda. Två undantag som bara finns på datorn: färgrutnätens småikoner ersätts av teckenrutnätet, och sådant som visas när muspekaren hålls över något finns inte på en pekskärm.

Sidhuvudet visar anslutningspricken, karaktären och hälsovärdena. Menyn **⋯** byter värld och slår på aviseringar.

En avsiktlig begränsning: telefonen **kan inte köra skript**. Kommandon som börjar med `/` (skriptkonsolen) avvisas från en kompanjonenhet. Allt annat – kommandon, alias, sekvenser, panelknappar – fungerar som vanligt.

### Aviseringar

Tryck **⋯ → Enable notifications** på telefonen och godkänn frågan om tillstånd. Kör sedan `.companion notify test` från datorn för att se att den kommer fram. På iOS fungerar knappen först när Scrye ligger på hemskärmen; på Android fungerar den direkt.

Det som faktiskt ger en avisering:

- **Triggrar** med **Notify** ikryssat. `.companion notify` listar dem för den aktuella världen, även de som för tillfället är avstängda.
- **Plugins** som anropar `scrye.notify()`. De går inte att räkna upp (pluginkod kan göra vad som helst), så listan nämner dem men kan inte namnge dem.

På 3Scapes är pluginen **3s-chat** den vanliga källan. Den aviserar **för tells som standard** och inget annat, så det är tyst i fickan under vanligt kanalprat:

| Kommando | Vad det gör |
|---|---|
| `chat notify` | Visa vad som aviserar just nu. |
| `chat notify tells off` \| `on` | Slå av eller på aviseringar för tells. |
| `chat notify <kanal>` | Avisera också för den kanalen. |
| `chat unnotify <kanal>` | Sluta avisera för den kanalen. |
| `chat cooldown <sekunder>` | Högst en avisering per prenumererad kanal under den tiden (förval 30; 0 = varje rad). |
| `chat watch <namn>` | Avisera (och pip) när det namnet dyker upp i något chattmeddelande. |
| `chat unwatch <namn>` / `chat watched` | Ta bort ett / lista dem. |
| `chat sound off` \| `on` | Tysta bara datorns pip – telefonen surrar ändå och panelen markerar ändå. |

Allt detta sparas per karaktär. Ljudreglaget finns eftersom pipet och pushaviseringen hör till
olika stunder: vid datorn vill du kanske ha tyst, medan telefonen ändå ska surra när du går
därifrån.

**Companion-panelen är översikten.** Avsnittet NOTIFICATIONS listar triggrarna med Notify, och
avsnittet PLUGIN SOURCES under det visar vad varje plugin kan surra om på telefonen – med en
**av/på-knapp per rad** som kör pluginens eget kommando, så du växlar källor utan att komma ihåg
någon syntax. De medföljande källorna:

| Plugin | Källa | Standard | Kommando |
|---|---|---|---|
| 3s-chat | Tells / ljud / kanaler / bevakade namn | tells på | `chat notify …` (tabellen ovan) |
| 3s-raid-gmcp | Flottan återvänder; varje automatiskt utskick | av | `araid notify fleet\|send on\|off` |
| 3s-chaossea | Boten pausar: mål hittat, wimpy, slut på rum, idle guard | på | `cs notify on\|off` |
| 3s-stepper | Rutten klar / hemma igen / idle guard | på | `.set notify on\|off` |
| 3s-viking-status-gmcp | Varje vagn som autohandlaren skickar | av | `atrade notify on\|off` |
| 3s-viking-fx | En effekt som snart går ut | av | `vfx notify on\|off` |
| 3k-chaossea | Den klassiska boten pausar: mål hittat, wimpy, fast, slut på rum, idle guard | på | `csc notify on\|off` |

**3S Farmer** aviserar också – när den stannar eller parkerar, och när den hittar spelaren du bett
den leta efter – men har ingen egen av/på-knapp och därför ingen rad i avsnittet.

Botpluginerna är **på** som standard eftersom deras aviseringar kommer precis när boten har
stannat och väntar på dig; räd- och autohandelsaviseringarna är **av** som standard eftersom de
kommer under vanlig drift.

**Om inget kommer fram**, felsök i den här ordningen:

1. `.companion status` – om den säger **0 devices registered** har telefonen aldrig prenumererat.
   Reglagen i iOS-inställningarna skapar ingen prenumeration; tryck **Enable notifications**
   *inuti* den installerade kompanjonappen.
2. `.companion notify test` – utskriften är ett verkligt besked, till exempel `delivered 1, pruned
   0 expired, 0 failed`. Ett fel anger sin orsak ordagrant från pushtjänsten
   (`403 from web.push.apple.com: {"reason":"BadJwtToken"}`), så en trasig nyckel, en klocka som
   går fel eller ett för stort meddelande blir en synlig mening i stället för tystnad.
3. Om testet kommer fram men spelet aldrig aviserar – då är inget *inställt* på att avisera. Sätt
   flaggan **Notify** på en trigger eller använd chattkommandona ovan.

## Var filerna ligger

Scrye sparar sina data under din användarprofil:

| Vad | Plats |
|---|---|
| Profiler | `%APPDATA%/Scrye/profiles` |
| Pluginernas lagring (`scrye.store`) | `%APPDATA%/Scrye/plugin-data/<värld>/<plugin-id>.json` |
| Pluginernas loggar (`scrye.log`) | `%APPDATA%/Scrye/logs/plugins/<värld>/<plugin-id>.log` |
| Plugindata som delas av karaktärerna på en MUD (till exempel 3S Map) | `%APPDATA%/Scrye/plugin-shared/<host>/<plugin-id>.json` |
| Filer som plugins exporterar åt dig | `%APPDATA%/Scrye/exports` |
| Panelernas layout | `%APPDATA%/Scrye/layouts/<värld>.json` |
| Sparade kommandon och utdata | `%APPDATA%/Scrye/session-history/<host>/<karaktär>.json` |
| Krasch- och sessionsloggar | `%APPDATA%/Scrye/logs` |
| Egna plugins | `%APPDATA%/Scrye/plugins` (laddas också från mappen `plugins` bredvid programmet) |
| Ljud | `%APPDATA%/Scrye/sounds` |
| Kompanjonens signeringsnyckel för push | `%APPDATA%/Scrye/companion-vapid.json` (skapas en gång; tar du bort den avregistreras alla telefoner) |
| Registrerade telefoner | `%APPDATA%/Scrye/companion-push.json` |

(På macOS/Linux motsvarar "%APPDATA%" plattformens mapp för programdata, `~/.config` på Linux.)

---

Fortsättningen – varje plugin i detalj, GMCP och MXP, skriptkonsolen och hur du skriver egna
plugins – finns i den engelska handboken: **[Scrye-Guide.md](Scrye-Guide.md)**.
