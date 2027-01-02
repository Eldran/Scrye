[English](README.md) · **Svenska** · [Italiano](README.it.md)

# Scrye

En modern MUD-klient i MUSHclients anda, byggd i C# / .NET med ett gränssnitt i [Avalonia](https://avaloniaui.net/).

Scrye är *inspirerad av* MUSHclient men siktar **inte** på binär kompatibilitet eller plugin-kompatibilitet med den. Klienten är omtänkt för i dag: Unicode från grunden, GMCP i första hand, asynkron och testbar, med en ny modell för skript och plugins.

> Själva programmet är på engelska, precis som spelet. Därför står knappar, menyer och kommandon på engelska även i den här texten, så att de stämmer med det du ser på skärmen.

## Skärmbilder

![Scrye på Windows: MUD-utdata till vänster, pluginernas HUD-paneler till höger och en chattpanel längst ner](docs/images/desktop-main-window.png)

En livesession på 3Scapes. Utdata till vänster; till höger HUD-paneler som ritas av plugins:
Viking Status med sin flikrad, en styrpanel för automatiska räder, en karta över kaoshavet, en
områdesstegare och mätare för hälsa och kraft. Längst ner en **capture pane** (fångstpanel) som
samlar alla chattkanaler så att de inte rullar förbi, och knappraden för tidsstämplar, TTS,
idle guard och resten.

### På telefonen

**Mobilkompanjonen** visar samma livesession i en webbläsare på telefonen. Datorn behåller
anslutningen, kör triggrarna och driver pluginerna; telefonen är en annan vy av samma session,
så du kan stänga den och fortsätta en timme senare där du slutade.

| Utdata | Chatt | HUD-paneler |
|:--:|:--:|:--:|
| ![Kompanjonens utdataflik med färgad stridstext och en prompt med hälsovärden](docs/images/companion-output.png) | ![Kompanjonens chattflik med fångstpanelen Chats och kanalmeddelanden](docs/images/companion-chat.png) | ![Kompanjonens panelflik som visar kaoshavskartans pluginpanel](docs/images/companion-panels.png) |
| Full färg, och prompten som MUD:en skickar den | Dina fångstpaneler, skilda från huvudflödet | Samma pluginpaneler, ritade för telefonen |

## Ladda ner

**[Senaste versionen](../../releases/latest)** – fristående byggen för Windows, Linux och macOS. Inget att installera: ingen .NET, ingen runtime.

| Plattform | Fil | Sedan |
|---|---|---|
| Windows 10/11 (x64) | `Scrye-<version>-win-x64.zip` | Packa upp, kör `Scrye.App.exe` |
| Linux (x64) | `Scrye-<version>-linux-x64.tar.gz` | Packa upp med `tar -xzf`, kör `./Scrye.App` |
| macOS 14 eller nyare (Apple silicon och Intel) | `Scrye-<version>-macos.dmg` | Öppna den, dra Scrye till Program (*Applications*) |

Windows-bygget är inte signerat, så första starten visar SmartScreens "Windows skyddade datorn" – välj **Mer information → Kör ändå** (*More info → Run anyway*). `SHA256SUMS.txt` följer med varje version om du hellre kontrollerar än litar på filen. Mac-appen är inte registrerad hos Apple, så macOS stoppar den första gången: klicka på **Klar** (*Done*) och tillåt den sedan under **Systeminställningar → Integritet och säkerhet → Öppna ändå** (*System Settings → Privacy & Security → Open Anyway*). Det gör du en gång per version.

I övrigt behöver du bara bygga från källkoden om du vill ändra något – se **Bygga och köra**.

## Dokumentation

- **[docs/Scrye-Guide.sv.md](docs/Scrye-Guide.sv.md)** – kom igång, på svenska: ansluta,
  huvudfönstret, kommandon, profiler, automatisering, plugins och mobilkompanjonen.
- **[docs/Scrye-Guide.md](docs/Scrye-Guide.md)** – hela handboken (på engelska). Dessutom varje
  medföljande plugin i detalj, GMCP och MXP, skriptkonsolen och en komplett referens för den som
  skriver plugins.
- **[docs/Scrye-Companion-Setup.sv.md](docs/Scrye-Companion-Setup.sv.md)** – nå Scrye från telefonen.
- **[docs/Scrye-Companion-Design.md](docs/Scrye-Companion-Design.md)** – hur mobilkompanjonen fungerar, och varför (på engelska).

Läser du bara en, läs kom igång-guiden – den förutsätter inga förkunskaper om MUSHclient.

I `docs/` finns också, för den som arbetar *med* Scryes kod snarare än använder klienten (allt på
engelska): [pluginernas färgsystem](docs/Plugin-Color-System.md) (de validerade accentfärgerna och
hur de kontrollerades), [wasm-pluginernas ABI](docs/scrye-wasm-abi.md), en
[genomgång av kommandoytan](docs/Command-Surface-Audit.md), [kända luckor](docs/Backlog.md) och två
design- och planeringsdokument – [KeraLua-migreringen](docs/Plan-KeraLua-Migration.md) och
[wasm-plugins](docs/Plan-Wasm-Plugins.md). **De två sista är arbetsdokument skrivna innan arbetet
var klart**, sparade för resonemangets skull och inte som en beskrivning av koden i dag; båda har
en statusrad överst som säger vad som faktiskt levererades.

## Status

Scrye är en fungerande klient som används dagligen på [3Scapes](https://www.3scapes.org/). Anslutning, automatisering, skript, plugins, HUD-paneler och profiler är alla på plats och prövade i verkligt spel – inte en byggställning.

Det här finns i dag:

- **Anslutning** – TCP med TLS, telnet-förhandling, MCCP-komprimering, automatisk återanslutning med växande väntetid (och en Reconnect-knapp som behåller flikens historik när försöken tar slut), samt valfri automatisk inloggning där lösenordet ligger i operativsystemets lösenordsförvar.
- **Protokoll** – ANSI (16 / 256 / truecolor), MXP med klickbara kommandolänkar, GMCP, MSP-ljud och MIP – med rapporterna `.gmcp` och `.mxp` som visar vad servern faktiskt skickar.
- **Flera världar** – flera världar anslutna samtidigt som flikar, var och en med egen historik, automatisering och plugins. Ett kommando kan valfritt skickas till alla på en gång.
- **Automatisering** – triggrar (vanlig text eller regex), alias, timrar, sekvenser, markeringar och tangentbordsmakron, med en händelsefelsökare och en tillståndsinspektör för att reda ut varför en regel slog till eller inte. En trigger, ett alias, en timer, en sekvens eller ett makro kan gälla alla karaktärer, ett konto eller bara de karaktärer du namnger. Ett mönster kan innehålla en variabel (`${target} arrives.`), så att regeln följer det variabeln för tillfället innehåller.
- **Profiler** – en kaskad i fyra lager (Global → MUD → Account → Character). Enskilda värden tas från det djupaste lager som anger dem; samlingar slås ihop över lagren.
- **Skript** – en Lua-konsol (`/…` på kommandoraden) och ett `world.*`-API som körs på sessionsloopen, så att ordningen förblir förutsägbar.
- **Plugins** – plugins i Lua, JavaScript och WebAssembly med manifest, aktivering per karaktär, omladdning under körning, beständig lagring per värld och deklarativa HUD-paneler. En inbyggd **katalog** installerar och uppdaterar dem från versionen, med kontrollsummor, och Scrye säger till vid start när en plugin du använder finns i nyare version.
- **Uppdateringar** – Scrye känner till sin egen version och säger till när en nyare finns ute.
- **Kommer du från MUSHclient** – `.import` läser en världsfil eller en exporterad plugin från MUSHclient och tar med triggrar, alias, timrar, makron och variabler, och berättar vad som lämnades kvar och varför.
- **Idle guard** – ett dödmansgrepp: när ingen har suttit vid tangentbordet på ett tag stannar timrar, sekvenser och pluginbottar. Motsatsen, **anti-idle**, trycker Enter åt dig när inget har skickats till MUD:en på några minuter (avstängt som standard).
- **Utdata** – virtualiserad rendering, sökning i historiken, tabbkomplettering från ord som setts, kommandohistorik, fångstpaneler för omdirigerade rader (chatt, tells), sessionsloggning samt inspelning och uppspelning.
- **Utseende** – teman, en typsnittsväljare med enbart fastbreddstypsnitt och förhandsvisning, och valet mellan den moderna xterm-paletten och MUSHclients klassiska ANSI-palett.
- **Text till tal** för inkommande utdata (endast Windows vid körning).

## Arkitektur

En strikt uppdelning mellan motor och gränssnitt, en mottagningskedja i steg (bytes → telnet → avkodning → ANSI/MXP → formaterad rad), en entrådad sessionsloop som ger triggrar och skript en bestämd ordning, och utdata som skickas i buntar till gränssnittstråden.

| Projekt | Vad det är |
|---|---|
| `Scrye.PluginContracts` | Kontraktet mot plugins: API-ytan `IPluginHost`, deklarativa `PanelSpec`-widgetar, vokabulären av semantiska tematokens, manifestschemat och plugin-API:ets version. Ingen NuGet, ingen motor – en plugin kan referera enbart detta. |
| `Scrye.Core` | Motorn utan gränssnitt: anslutning, telnet, MCCP, ANSI/MXP-tolkning, automatisering, tillståndslager, profiler, pluginvärd, loggning, uppspelning. Beror bara på basramverket och `Scrye.PluginContracts` – **inga NuGet-referenser**. |
| `Scrye.Scripting` | Lua-värden (riktig Lua 5.4 via KeraLua), JavaScript-värden (Jint), WebAssembly-värden (Wasmtime), fasaden `world.*` och pluginhanteraren. |
| `Scrye.App` | Gränssnittet i Avalonia (MVVM): världsflikar, utdatavy, HUD-paneler, inställningar, profilträd, felsökare. |
| `Scrye.Cli` | En testbänk utan beroenden; `--selftest` kör förberedda bytes genom telnet- och ANSI-kedjan och skriver ut de tolkade raderna. |
| `Scrye.Companion.Protocol` | Mobilkompanjonens trådkontrakt: meddelande-DTO:er, buntning och JSON-konfiguration. Refererar bara `Scrye.Core` – ingen NuGet. |
| `Scrye.Companion.Server` | Kestrel- och WebSocket-värd som körs inuti `Scrye.App`, plus PWA-klienten och Web Push. Kestrel kommer från det delade ramverket – ingen NuGet. |
| `Scrye.Core.Tests` | xUnit-tester över motorn – tolk, telnet, automatisering, markeringar, profiler, tillståndslager, MIP, plugins, sekvenser, uppspelning, loggning, återanslutning – och Lua-körningen på riktig Lua. |
| `tests/plugins` | Varje medföljande plugins egen Lua-testbänk: den laddar den riktiga pluginen i en låtsasvärd. `bash tests/plugins/run.sh` kör alla. |

Att `Scrye.Core` är fri från NuGet är avsiktligt: det håller motorn flyttbar och gör det billigt att köra den någon annanstans än i skrivbordsappen.

`Scrye.PluginContracts` är utbruten av ett besläktat skäl: plugin-API:et ska gå att referera utan
att dra med sig motorn. I dag behöver inget det – skriptplugins är textfiler och refererar ingen
assembly alls – men gränsen är det som håller API:et ärligt. Om en typ inte kan bo i en assembly
som inte vet något om disk, sessioner eller Avalonia, då hör den inte till kontraktet. Namnrymden
är fortfarande `Scrye.Core.Plugins`: detta är en assemblygräns, inget namnbyte, så inget annat i
lösningen behövde ändras.

## Bygga och köra

Kräver **.NET 10 SDK**. Första bygget hämtar NuGet-paketen (Avalonia 12, KeraLua, Jint, Wasmtime, xUnit).

```
dotnet build
dotnet test                                          # motorns tester
bash tests/plugins/run.sh                            # pluginernas testbänkar (kräver lua5.4)
dotnet run --project src/Scrye.Cli -- --selftest     # demo av kedjan, utan nätverk
dotnet run --project src/Scrye.App                   # det grafiska gränssnittet
```

För att ta fram ett fristående bygge, paketerat för att dela med sig av:

```
./publish-win.ps1                    # Windows x64 (standard) -> dist/Scrye-win-x64.zip
./publish-win.ps1 -Rid linux-x64     # Linux x64              -> dist/Scrye-linux-x64.tar.gz
./publish-win.ps1 -Rid win-arm64     # valfri RID med en matchande .pubxml
```

En Mac-app måste byggas på en Mac, med .NET 10 SDK och Xcodes kommandoradsverktyg:

```
bash packaging/macos/make-app.sh     # -> dist/Scrye-v<version>-macos.dmg
```

Releaseflödet gör samma sak på GitHub.

Mottagaren behöver inget installerat. På Windows packar man upp och kör `Scrye.App.exe`; osignerade byggen ger en SmartScreen-varning vid första starten. På Linux packar man upp och kör `chmod +x Scrye.App` först – NTFS har ingen körbarhetsbit, så inget som paketerats på Windows har den med sig.

Det skriptet är till för att lämna ett bygge direkt till någon. **Versionssläppen är automatiserade**: när en `v*`-tagg pushas körs `.github/workflows/release.yml`, som publicerar varje plattform *på* den plattformen (så Linux-arkivet behåller körbarhetsbiten och behöver ingen `chmod`), bifogar arkiven och deras SHA-256-summor till ett utkast till GitHub Release och hämtar installationsanvisningarna från `.github/release-body.md`.

**Om plattformar.** Motorn och Avalonia-gränssnittet är plattformsoberoende till sin konstruktion, och alla tre skrivbordsplattformarna har byggts och körts. Ljud fungerar överallt (winmm på Windows, `afplay` på macOS, `paplay`/`aplay` på Linux), och lösenord för automatisk inloggning sparas i operativsystemets lösenordsförvar på Windows (Credential Manager) och Linux (Secret Service – GNOME Keyring eller KWallet – via `secret-tool` från `libsecret-tools`). Två luckor återstår. **Text till tal finns bara på Windows.** Och **sparade lösenord är inte implementerade på macOS**: det kräver Security.framework, eftersom kommandoradsverktyget `security` tar lösenordet i `argv`, där vilken annan process som helst kan läsa det via `ps`. Båda luckorna är skyddade, så de avböjer i stället för att krascha – att spara ett lösenord som inte kan lagras säger ifrån direkt i stället för att tyst misslyckas vid nästa inloggning.

- **Windows** är huvudplattformen: här utvecklas, byggs och spelas det dagligen.
- **Linux** fungerar. Det fristående `linux-x64`-bygget har körts på Ubuntu och ser likadant ut som på Windows, typsnitt inräknade. Det röktestas när något plattformskänsligt ändras, inte vid varje commit, så räkna det som fungerande men lätt prövat.
- **macOS** fungerar – byggt från källkoden och kört där, inga problem rapporterade. Sedan 1.22.0 finns en nedladdning, en app för både Apple silicon och Intel. Releasebygget startar den som båda och kontrollerar att fönstret öppnas, men den har inget Developer ID och är inte notariserad, så macOS frågar innan den öppnas första gången. Den används mindre än Windows och Linux, och text till tal och sparade lösenord saknas där.

CI bygger hela lösningen och kör testerna på Linux och Windows vid varje push (macOS en gång i veckan), och kör varje medföljande plugins testbänk, så ett trasigt bygge eller en plugin som gått sönder syns inom några minuter. `WinExe` i `Scrye.App.csproj` hindrar inte ett bygge utanför Windows: det anger bara Windows PE-undersystem och ignoreras för andra RID:er.

## Plugins

En plugin är en mapp med ett manifest, `plugin.json`, och ett startskript:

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

**Plugin-API:et versioneras oberoende av klienten** (just nu 1.28, och versioneras som
assemblyn `Scrye.PluginContracts`), så en plugin anger vad den behöver och ett inkompatibelt bygge
avvisar den med ett tydligt meddelande i stället för att gå sönder oförklarligt mitt i ett skript.
`permissions` är deklarationer som visas för användaren innan en plugin aktiveras – i dag
upplysande, ingen sandlåda; se handboken för vad som faktiskt är begränsat och inte.

Plugins laddas från `plugins/` bredvid programfilen och från din egen pluginmapp (`%APPDATA%/Scrye/plugins` på Windows, `~/.config/Scrye/plugins` på Linux och macOS), och aktiveras per karaktär. De som följer med Scrye är nästan alla för [3Scapes](https://www.3scapes.org/):

- **Ta sig runt** – `3s-map-gmcp`, automatkartan (rum efter det nummer servern ger dem, med automatisk utforskning, snabbgång och en 3D-vy av alla nivåer); `3s-farmer`, en bot som farmar ett område och även kan leta efter en spelare i det; `3s-stepper`, inspelade rutter; `3s-chaossea`, kaoshavsboten, där `3s-pathfinder` gör vägsökningen i Rust kompilerad till WebAssembly; `3s-warfields`, slagen bortom War Gate, som den läser av och kan gå åt dig; och `3k-chaossea`, den klassiska boten som finns kvar för 3K-3Kingdoms.
- **Gillenas HUD:ar** – vikingagillet som fyra plugins (`3s-viking-status-gmcp` för bosättningen, `3s-viking-world` för flottan, `3s-viking-kingdom` för dynastin, `3s-viking-fx` för effekttimrar) plus `3s-raid-gmcp`, den automatiska rädaren; och en var för Bladesinger, Changeling, Cyborg, Elemental, Gentech, Juggernaut, Mage, Necromancer, Priest, Shaman och Warder, samt `3s-merc` för en hyrd legosoldat.
- **Vardag** – `3s-chat`, alla kanaler och tells i en fångstpanel med namnbevakning; `3s-vitals`, kompakta mätare; `3s-craft`, en HUD för hantverkssystemet (lager, byggen, färdigheter, tokens, tokenmarknaden); `3s-compendium`, en jaktlogg som fyller i sig själv – var varje monster håller till, hur lång tid en strid mot det tar för var och en av dina karaktärer, vad ett dödat monster ger i XP och mynt, och dina egna anteckningar och taggar; `3s-corpses`, vad en Necromancer gör med ett färskt lik (kista, bevara, absorbera); `3s-loot`, vad som ska plockas upp efter ett dödat monster, med regler per område och karaktär; `3s-balatro`, ett spelbord för spelets kortspel Balatro; `3s-worldevents`, världshändelserna som 3Scapes utlyser, fångade med en avisering och sparade i en lista.

HUD-paneler är **deklarativa** – en plugin beskriver widgetar och binder dem till tillståndssökvägar, och värden ritar dem:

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

Färger anges som en `#RRGGBB`-literal eller som en **semantisk token** (`accent`, `warning`, `dim`,
`success`, …) som varje värd översätter mot sin egen palett, så en och samma specifikation följer
användarens färgschema på datorn och telefonens palett i mobilen. Widgetarna `list` och `table`
anpassar storleken efter den data de är bundna till, så en samling med varierande längd behöver
inte längre sättas ihop till ett utfyllt textblock.

Eftersom en panel är data och inte ritkod kan samma specifikation ritas av något annat än skrivbordsgränssnittet – och det är just det mobilkompanjonen nedan bygger på.

Plugins är också **mätta och begränsade**: allt en plugin gör med en utdatarad körs på
sessionsloopen, så Scrye rapporterar callbacks som tar längre än 50 ms, skriver ut en felande
plugins fel några gånger i minuten i stället för en gång per rad, och laddar ur en plugin som
misslyckas tio gånger i rad eller trettio gånger på en minut, hellre än att låta ett dåligt skript
i tysthet försämra en värld. Lua körs med en instruktionsbudget och en minnesgräns på 256 MB,
JavaScript med gränser för tid, minne och rekursion, WebAssembly med en tidsgräns och ett tak på
64 MB.

Se **[docs/Scrye-Guide.md](docs/Scrye-Guide.md)** för användarhandboken och hela plugin-API:et `scrye.*` (på engelska).

## Mobilkompanjon

Scrye går att spela från en telefon. Datorn behåller MUD-anslutningen och gör allt arbete –
telnet, triggrar, skript, tillstånd – medan telefonen fungerar som ett pekvänligt gränssnitt över
en säker WebSocket. Det är ingen skärmdelning: datorn strömmar *strukturerad data* (formaterade
utdatarader, tillståndsändringar, specifikationer för HUD-paneler) och telefonen ritar sitt eget
gränssnitt.

- **Installerbar PWA** – lägg till på hemskärmen så körs den fristående: ANSI-utdata med
  tryckbara MXP-länkar, en fastnålad prompt, kommandorad och riktningsknappar.
- **Dina HUD-paneler, ritade på telefonens villkor** – mätare, stapellistor, färgrutnät och
  fungerande knappar, från samma `PanelSpec` som datorn använder. Varje plugin får ett
  mobilgränssnitt på köpet.
- **Chattvy** – drivs av dina befintliga triggrar för fångstpaneler, med antal olästa per panel.
- **Aviseringar** – Web Push när appen är stängd, kopplat till triggrarnas befintliga
  `Notify`-flagga. Scrye är sin egen push-server; det finns ingen tjänst att driva.
- **Fortsätt, ladda inte om** – varje utdatarad har ett löpnummer, så en telefon som har sovit
  spelar upp luckan i stället för att börja om.

Två projekt, båda fria från NuGet: `Scrye.Companion.Protocol` (trådkontraktet) och
`Scrye.Companion.Server` (Kestrel + WebSocket, som körs inuti `Scrye.App`).

Starta den från panelen **📱 Companion** i en världs nedre rad (eller med `.companion`). För att nå
den utanför datorn, se **[docs/Scrye-Companion-Setup.sv.md](docs/Scrye-Companion-Setup.sv.md)** –
servern förblir bunden till loopback, och Tailscale står för certifikatet och vägen dit.

## Det som inte finns än

**[docs/Backlog.md](docs/Backlog.md)** redovisar det ärligt (på engelska). De större luckorna:
en Mac-app som Apple känner till (den är inte signerad med ett Developer ID och inte
notariserad), text till tal utanför Windows, sparade lösenord på macOS och parkoppling per enhet
för mobilkompanjonen. En egen mobilklient i Avalonia är fortfarande valfri – PWA:n har inte nått
vägs ände än; resonemanget står i
**[docs/Scrye-Companion-Design.md](docs/Scrye-Companion-Design.md)**.

## Licens

[MIT](LICENSE).
