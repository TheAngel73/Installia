# Installia

Piccola app per installare e aggiornare sul Mac le app della mia suite personale, prendendole dai miei repository su GitHub.
Richiede macOS 13 o successivo, Apple Silicon o Intel.

## Installarla su un Mac

Nel Terminale:

```bash
curl -fsSL https://github.com/TheAngel73/Installia/releases/latest/download/installa.sh | bash
```

Scaricandola invece dal browser, macOS la blocca perché non è autenticata da Apple.

Poi si aggiorna da sola: una volta al giorno, all'avvio, controlla se c'è una versione nuova e propone di installarla. Il menu Installia ha «Controlla aggiornamenti…» e «Controlla aggiornamenti all'avvio».

## Come funziona

Installia mostra le app pubblicate nel repository pubblico [aggiornamenti](https://github.com/TheAngel73/aggiornamenti), senza bisogno di chiavi. Le release si chiamano `nome-v1.2` e lo zip `Nome-1.2.zip`: le app nuove compaiono da sole.

Collegando GitHub con una chiave in sola lettura (facoltativa, resta nel Portachiavi) si vedono anche le app che stanno solo nei repository privati. Se un'app è in tutti e due i posti vale quella pubblicata. Per le altre:

- Se il repository ha una **release** con un file `.zip`, scarica quello.
- Altrimenti scarica il **codice** del ramo principale e lo compila con lo script del progetto. Servono i Command Line Tools di Apple: se mancano, Installia ne apre l'installazione. Se lo script avvisa che manca un componente, con una riga come `(manca LAME: …)`, Installia si ferma e chiede prima di installare.

Poi chiude l'app se è aperta, la sostituisce in Applicazioni e la riapre. Documenti e impostazioni non vengono toccati.

I droplet (per ora Convertia) si cercano anche sulla Scrivania e, se sono lì, si aggiornano lì.

### Perché un'app privata venga riconosciuta

- c'è uno script `crea_app.sh`, oppure `build.sh` insieme a un `Info.plist` o a un'icona `.icns`;
- lo script crea `NomeRepository.app` nella cartella del progetto o in `~/Library/Caches`, senza fare domande (riceve l'opzione `--senza-domande`);
- la versione sta in un file `VERSIONE` o nell'`Info.plist`;
- la descrizione è la prima frase del `README.md`.

I registri delle compilazioni sono in `~/Library/Logs/Installia`.

## Compilare

Bastano i Command Line Tools di Apple.

```bash
./scripts/build.sh --run
```

Pubblicando una release su GitHub (`v1.2`, lo stesso numero dell'`Info.plist`), l'app viene costruita e allegata da sola, e le copie installate la propongono.

`Aggiornamenti.swift` è uguale in tutte le app della suite: non va modificato solo qui. Le icone e le descrizioni in `Resources/Suite` servono per le app non ancora installate.

## Struttura

- `Sources/InstalliaCore`: GitHub, costruzione e installazione, senza interfaccia
- `Sources/Installia`: interfaccia
- `Tests`: test (`swift test`, serve Xcode)
- `Resources`: icona e carattere Inter (licenza SIL OFL, inclusa)
