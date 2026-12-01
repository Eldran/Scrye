[English](Scrye-Companion-Setup.md) · [Svenska](Scrye-Companion-Setup.sv.md) · **Italiano**

# Raggiungere Scrye dal telefono

**Ultimo aggiornamento:** 2026-08-02 (tradotto dalla versione inglese il 2026-12-01)

Il server del companion si lega a `127.0.0.1` e a nient'altro. È voluto: è un socket che può
inviare comandi dentro una sessione MUD in corso e leggere i tell privati, quindi non deve
comparire sul Wi-Fi di un bar solo perché un'impostazione predefinita era troppo permissiva.

Per usarlo da un telefono, metti **Tailscale** tra i due dispositivi. Tailscale dà al tuo PC un
indirizzo privato raggiungibile solo dai tuoi dispositivi, più un vero certificato Let's Encrypt
su un nome come `desktop-abc.tail1234.ts.net`, e **rinnova quel certificato da solo**.

Quest'ultimo punto è il motivo per cui questa strada è consigliata rispetto a `tailscale cert`,
che ti consegna file di certificato da installare a mano. I certificati Let's Encrypt scadono dopo
90 giorni, e uno installato a mano farebbe smettere di funzionare il telefono in un giorno in cui
te ne eri completamente dimenticato.

> Scrye è in inglese, quindi i comandi e ciò che appare sullo schermo sono riportati qui in inglese.

---

## Che cosa ottieni alla fine

```
telefono ──HTTPS/WSS──▶  desktop-abc.tail1234.ts.net:443   (il proxy di Tailscale, ha il certificato TLS)
                                    │
                                    ▼  HTTP semplice, non esce mai dal computer
                          127.0.0.1:4747                   (il server companion di Scrye)
```

Scrye resta legato al loopback e non deve sapere nulla di certificati.

---

## 1. Installa Tailscale sul PC

Scaricalo da <https://tailscale.com/download> e installalo. Accedi con l'account che preferisci:
Google, Microsoft, GitHub. Il piano gratuito basta ampiamente per l'uso personale.

Verifica che sia attivo:

```powershell
& "C:\Program Files\Tailscale\tailscale.exe" status
```

Il programma di installazione per Windows non aggiunge `tailscale` al `PATH`, quindi usa il
percorso completo (o aggiungilo tu). La prima riga dell'output è questo computer.

## 2. Installa Tailscale sul telefono

App Store o Play Store, poi **accedi con lo stesso account**. Stesso account significa stessa
tailnet, e quindi i due dispositivi si vedono.

Poi **attivalo.** Su iOS Tailscale è un profilo VPN, e installarlo e accedere non lo collega: lo
fa l'interruttore nell'app. Un telefono che ha effettuato l'accesso ma ha l'interruttore spento
risulta `offline` in `tailscale status` sul PC, e l'indirizzo `.ts.net` semplicemente non viene
risolto, cosa che sembra in tutto e per tutto un server guasto.

Prima di proseguire, controlla che il PC compaia nell'elenco dei dispositivi del telefono e che
`tailscale status` sul PC *non* dica che il telefono è offline.

## 3. Avvia il server companion di Scrye

In Scrye, in un qualsiasi mondo collegato:

```
.companion
```

Stampa l'indirizzo di loopback, il token e il `sessionId` di questo mondo. Poi:

```
.companion tailscale
```

Stampa il nome del tuo computer nella tailnet, l'indirizzo che userà il telefono e il comando
esatto del proxy per il passo 4. Se dice che Tailscale non è installato o non è in esecuzione,
sistema prima quello: Scrye legge lo stato reale, non tira a indovinare.

## 4. Metti davanti il proxy TLS di Tailscale

In un terminale sul PC:

```powershell
& "C:\Program Files\Tailscale\tailscale.exe" serve --bg --https=443 http://127.0.0.1:4747
```

**La prima esecuzione non riesce.** Serve va abilitato una volta sulla tailnet, quindi il comando
stampa un indirizzo e si ferma:

```
Serve is not enabled on your tailnet.
To enable, visit:
        https://login.tailscale.com/f/serve?node=...
```

Apri quell'indirizzo, approva, poi **esegui di nuovo lo stesso comando**: la seconda volta termina
senza dire nulla. L'approvazione abilita anche i certificati HTTPS, il che pubblica i nomi dei
tuoi computer in un registro pubblico di trasparenza dei certificati; è una caratteristica di
Let's Encrypt, non qualcosa che Tailscale aggiunge.

Verifica che abbia funzionato:

```powershell
& "C:\Program Files\Tailscale\tailscale.exe" serve status
```

`--bg` lo tiene in esecuzione in background; sopravvive ai riavvii. Per smettere di fare da proxy:

```powershell
& "C:\Program Files\Tailscale\tailscale.exe" serve --https=443 http://127.0.0.1:4747 off
```

## 5. Aprilo sul telefono

Vai all'indirizzo del passo 3, `https://desktop-abc.tail1234.ts.net/`, poi collegati, scegli la
tua sessione e iscriviti. Passando dal proxy di Tailscale vieni autenticato dall'identità della
tailnet, quindi non c'è nulla da digitare: la schermata del token compare solo quando il server
dice che un token serve (loopback puro, o niente Tailscale).

Con più di un mondo aperto sul PC, accanto al nome del personaggio nella barra superiore compare
una piccola freccia: toccala per passare a un altro personaggio. Il telefono mostra un mondo alla
volta e ricorda l'ultimo che hai scelto.

Un vero certificato significa **nessun avviso del browser** e, cosa più importante, un autentico
*contesto sicuro*, che è ciò di cui ha bisogno un service worker. È l'intera ragione per cui
questo passo viene prima della PWA installabile (documento di progetto §7.1, §8.1).

---

## Risoluzione dei problemi

**La riga di comando dice "Logged out" anche se un browser ha detto che l'accesso è riuscito.** Un
comando che si limita ad *avviare* un accesso (come `serve`) stampa un indirizzo ed esce subito,
quindi nulla resta in attesa di raccoglierne il risultato. Usa invece `tailscale up`, che resta in
attesa finché l'accesso non è davvero completato, e lascia che termini da solo invece di chiudere
la finestra. Se continua a non funzionare, controlla che l'icona di Tailscale nell'area di
notifica sia in esecuzione (su Windows l'interfaccia e il servizio in background sono separati) e
prova con una PowerShell avviata come amministratore.

**Accesso effettuato, ma la console di amministrazione mostra il dispositivo in grigio.** Su
Windows *accesso effettuato* e *connesso* sono stati diversi, e in più il pallino della console è
in ritardo. Fa fede `tailscale status` sul computer: se riporta il nodo con un indirizzo
`100.x.x.x`, è tutto a posto. Se dice che Tailscale è fermo, collegati dall'icona nell'area di
notifica o esegui `tailscale up`.

**`tailscale` non viene riconosciuto.** Il programma di installazione per Windows salta il `PATH`.
Usa il percorso completo `C:\Program Files\Tailscale\tailscale.exe`, oppure aggiungi tu la
cartella al `PATH`.

**Il telefono raggiunge l'indirizzo ma vede un errore di Kestrel, o niente.** Il server companion
non è in esecuzione. Esegui `.companion status` in Scrye: il proxy inoltra volentieri anche verso
una porta dietro cui non c'è nulla.

**L'handshake fallisce con "connection failed".** Token sbagliato. Ogni avvio con `.companion` ne
genera uno nuovo, quindi il token di un'esecuzione precedente non funziona: il server risponde 401
prima che il socket venga aggiornato, quindi non si apre affatto. Apri il pannello Companion nella
barra inferiore e copia da lì il token corrente; `.companion status` di proposito non lo stampa.

**La pagina di consenso per il certificato non compare mai.** Alcune tailnet hanno già HTTPS
abilitato, e in quel caso non c'è nulla a cui acconsentire. Verifica con `tailscale serve status`.

**Niente risolve il nome `.ts.net`.** MagicDNS è disattivato. Attivalo nella console di
amministrazione, alla voce DNS; `.companion tailscale` segnala esplicitamente questo caso.

---

## Che cosa ti dà e che cosa non ti dà

**Ti dà:** accesso da qualunque posto in cui il telefono abbia rete, un vero certificato con
rinnovo automatico, nessun inoltro di porte, nessuna esposizione pubblica del computer e nessun
servizio che qualcuno debba gestire.

**Non ti dà:** notifiche mentre la pagina di Scrye è chiusa. Una VPN tiene vivo il *socket*, ma il
sistema operativo del telefono sospende comunque l'*app*. Per quello serve Web Push, che il
documento di progetto tratta al §7.2; e, cosa notevole, anche quello non richiede alcun componente
ospitato altrove, perché Scrye stesso può fare da server push.

## Una nota su ciò che verrà

L'identità della tailnet è già la credenziale, non un lavoro futuro. `tailscale serve` rimuove
qualsiasi intestazione di identità fornita dal client e imposta la propria, e Scrye legge il
proprio accesso da `tailscale status` all'avvio e si fida esattamente di quello: così un telefono
nella tua tailnet non digita nulla. Il token condiviso resta come ripiego per le prove su loopback
e per le configurazioni senza Tailscale. L'abbinamento per dispositivo (documento di progetto §10,
passo 4) deve ancora arrivare, ed è la risposta per i dispositivi che *non* sono nella tailnet,
non il meccanismo principale.

---

Fonti (in inglese): [Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve) ·
[riferimento del comando serve](https://tailscale.com/docs/reference/tailscale-cli/serve) ·
[Abilitare HTTPS](https://tailscale.com/docs/how-to/set-up-https-certificates)
