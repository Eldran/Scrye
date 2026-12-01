[English](Scrye-Companion-Setup.md) · **Svenska** · [Italiano](Scrye-Companion-Setup.it.md)

# Nå Scrye från telefonen

**Senast uppdaterad:** 2026-08-02 (översatt från den engelska versionen 2026-12-01)

Kompanjonservern binder till `127.0.0.1` och inget annat. Det är avsiktligt: det är en socket som
kan skicka kommandon in i en pågående MUD-session och läsa privata tells, så den ska inte dyka
upp på ett kafé-wifi bara för att en standardinställning var för generös.

För att använda den från en telefon lägger du **Tailscale** mellan de två enheterna. Tailscale
ger din dator en privat adress som bara dina egna enheter når, plus ett riktigt certifikat från
Let's Encrypt på ett namn i stil med `desktop-abc.tail1234.ts.net` – och det **förnyar
certifikatet självt**.

Det sista är skälet till att den här vägen rekommenderas framför `tailscale cert`, som ger dig
certifikatfiler att installera för hand. Certifikat från Let's Encrypt går ut efter 90 dagar, och
ett som installerats för hand skulle få telefonen att sluta fungera en dag när du glömt bort
alltihop.

> Scrye är på engelska, så kommandon och det som står på skärmen återges på engelska här.

---

## Vad du får i slutänden

```
telefon ──HTTPS/WSS──▶  desktop-abc.tail1234.ts.net:443   (Tailscales proxy, har TLS-certifikatet)
                                    │
                                    ▼  vanlig HTTP, lämnar aldrig datorn
                          127.0.0.1:4747                  (Scryes kompanjonserver)
```

Scrye självt förblir bundet till loopback och behöver inte veta något om certifikat.

---

## 1. Installera Tailscale på datorn

Ladda ner från <https://tailscale.com/download> och installera. Logga in med det konto du
föredrar – Google, Microsoft, GitHub. Gratisplanen räcker gott för privat bruk.

Kontrollera att det är igång:

```powershell
& "C:\Program Files\Tailscale\tailscale.exe" status
```

Windows-installationen lägger inte till `tailscale` i `PATH`, så använd hela sökvägen (eller lägg
till den själv). Första raden i utskriften är den här datorn.

## 2. Installera Tailscale på telefonen

App Store eller Play Store, och **logga sedan in med samma konto**. Samma konto betyder samma
tailnet, vilket betyder att de två enheterna ser varandra.

**Slå sedan på det.** På iOS är Tailscale en VPN-profil, och att installera och logga in ansluter
den inte – det gör reglaget i appen. En telefon som är inloggad men avslagen visas som `offline` i
`tailscale status` på datorn, och `.ts.net`-adressen går helt enkelt inte att slå upp, vilket ser
ut precis som en trasig server.

Kontrollera att datorn syns i telefonens enhetslista, och att `tailscale status` på datorn *inte*
säger att telefonen är offline, innan du går vidare.

## 3. Starta Scryes kompanjonserver

I Scrye, i vilken ansluten värld som helst:

```
.companion
```

Det skriver ut loopback-adressen, token och den här världens `sessionId`. Sedan:

```
.companion tailscale
```

Det skriver ut din dators tailnet-namn, adressen telefonen ska använda och det exakta
proxykommandot för steg 4. Om det säger att Tailscale inte är installerat eller inte körs, åtgärda
det först – Scrye läser det verkliga läget och gissar inte.

## 4. Sätt Tailscales TLS-proxy framför

I en terminal på datorn:

```powershell
& "C:\Program Files\Tailscale\tailscale.exe" serve --bg --https=443 http://127.0.0.1:4747
```

**Första körningen lyckas inte.** Serve måste aktiveras en gång för tailnetet, så kommandot
skriver ut en adress och stannar:

```
Serve is not enabled on your tailnet.
To enable, visit:
        https://login.tailscale.com/f/serve?node=...
```

Öppna adressen, godkänn, och **kör sedan samma kommando igen** – andra gången går det igenom utan
att säga något. Godkännandet aktiverar också HTTPS-certifikat, vilket publicerar dina datornamn i
en offentlig logg för certifikattransparens; det hör till Let's Encrypt och är inget Tailscale
lägger till.

Kontrollera att det tog:

```powershell
& "C:\Program Files\Tailscale\tailscale.exe" serve status
```

`--bg` låter det köra i bakgrunden; det överlever omstarter. För att sluta proxa:

```powershell
& "C:\Program Files\Tailscale\tailscale.exe" serve --https=443 http://127.0.0.1:4747 off
```

## 5. Öppna det på telefonen

Gå till adressen från steg 3 – `https://desktop-abc.tail1234.ts.net/` – och anslut sedan, välj din
session och prenumerera. När du kommer in genom Tailscales proxy identifieras du av din
tailnet-identitet, så det finns inget att skriva in: token-skärmen visas bara när servern säger
att en token behövs (ren loopback, eller ingen Tailscale).

Med mer än en värld öppen på datorn får karaktärsnamnet i den övre raden en liten pil: tryck på
den för att byta till en annan karaktär. Telefonen visar en värld i taget och kommer ihåg den du
valde senast.

Ett riktigt certifikat betyder **ingen varning i webbläsaren**, och viktigare: en äkta *säker
kontext*, vilket är vad en service worker kräver. Det är hela skälet till att det här steget
kommer före den installerbara PWA:n (designdokumentet §7.1, §8.1).

---

## Felsökning

**Kommandoraden säger "Logged out" fast en webbläsare sa att inloggningen lyckades.** Ett kommando
som bara *utlöser* en inloggning (som `serve`) skriver ut en adress och avslutas direkt, så inget
väntar på att ta emot resultatet. Använd `tailscale up` i stället – det väntar tills inloggningen
faktiskt är klar – och låt det avslutas av sig självt i stället för att stänga fönstret. Om det
ändå inte fungerar, kontrollera att Tailscales ikon i aktivitetsfältet över huvud taget körs (på
Windows är gränssnittet och bakgrundstjänsten skilda saker), och pröva en PowerShell som
administratör.

**Inloggad, men administrationssidan visar enheten grå.** På Windows är *inloggad* och *ansluten*
olika tillstånd, och sidans prick släpar dessutom efter. `tailscale status` på datorn är det som
gäller; om den visar noden med en `100.x.x.x`-adress är allt i ordning. Om den säger att Tailscale
är stoppat, anslut från ikonen i aktivitetsfältet eller kör `tailscale up`.

**`tailscale` känns inte igen.** Windows-installationen hoppar över `PATH`. Använd hela sökvägen
`C:\Program Files\Tailscale\tailscale.exe`, eller lägg själv till mappen i `PATH`.

**Telefonen når adressen men ser ett Kestrel-fel, eller ingenting.** Kompanjonservern körs inte.
Kör `.companion status` i Scrye – proxyn skickar gärna vidare till en port där inget lyssnar.

**Handskakningen misslyckas med "connection failed".** Fel token. Varje start med `.companion`
skapar en ny, så en token från en tidigare körning fungerar inte – servern svarar 401 innan
socketen uppgraderas, så den öppnas aldrig. Öppna Companion-panelen i den nedre raden och kopiera
den aktuella token därifrån; `.companion status` skriver avsiktligt inte ut den.

**Sidan för att godkänna certifikat visas aldrig.** Vissa tailnet har redan HTTPS aktiverat, och
då finns inget att godkänna. Kontrollera med `tailscale serve status`.

**Inget kan slå upp `.ts.net`-namnet.** MagicDNS är avstängt. Slå på det på administrationssidan
under DNS; `.companion tailscale` rapporterar just det här fallet.

---

## Vad det här ger dig, och inte ger dig

**Ger:** åtkomst var som helst där telefonen har nät, ett riktigt certifikat med automatisk
förnyelse, ingen portvidarebefordran, ingen offentlig exponering av datorn och ingen tjänst som
någon måste driva.

**Ger inte:** aviseringar när Scrye-sidan är stängd. En VPN håller *socketen* vid liv, men
mobilens operativsystem pausar ändå *appen*. Det kräver Web Push, som designdokumentet tar upp i
§7.2 – och värt att notera är att det inte heller kräver någon tjänst på nätet, eftersom Scrye
självt kan vara push-servern.

## Om vad som kommer härnäst

Tailnet-identiteten är redan inloggningsuppgiften här, inte framtida arbete. `tailscale serve`
tar bort alla identitetshuvuden som klienten skickar och sätter sitt eget, och Scrye läser sin
egen inloggning från `tailscale status` vid start och litar på exakt den – så en telefon på ditt
tailnet skriver inte in något. Den delade token finns kvar som reserv för tester över loopback och
för uppsättningar utan Tailscale. Parkoppling per enhet (designdokumentet §10 steg 4) återstår, och
är svaret för enheter som *inte* är på tailnetet snarare än den huvudsakliga mekanismen.

---

Källor (på engelska): [Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve) ·
[referens för serve-kommandot](https://tailscale.com/docs/reference/tailscale-cli/serve) ·
[Aktivera HTTPS](https://tailscale.com/docs/how-to/set-up-https-certificates)
