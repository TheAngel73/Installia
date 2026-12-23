# Installia

Piccola app per installare e aggiornare sul Mac le app della mia suite personale, prendendole dai miei repository su GitHub.
Richiede macOS 13 o successivo, Apple Silicon o Intel.

## Installarla su un Mac

Nel Terminale:

```bash
curl -fsSL https://github.com/TheAngel73/Installia/releases/latest/download/installa.sh | bash
```

Lo stesso comando la aggiorna. Scaricandola invece dal browser, macOS la blocca perché non è autenticata da Apple.

La prima volta chiede una chiave di GitHub in sola lettura (la pagina per crearla si apre già compilata), che resta nel Portachiavi del Mac.

## Come funziona

Installia guarda tutti i repository dell'utente e mostra quelli che contengono un'app per Mac: le app nuove compaiono da sole.

- Se il repository ha una **release** con un file `.zip`, scarica quello.
- Altrimenti scarica il **codice** del ramo principale e lo compila con lo script del progetto. Servono i Command Line Tools di Apple: se mancano, Installia ne apre l'installazione. Se lo script avvisa che manca un componente, con una riga come `(manca LAME: …)`, Installia si ferma e chiede prima di installare.

Poi chiude l'app se è aperta, la sostituisce in Applicazioni e la riapre. Documenti e impostazioni non vengono toccati.

I droplet (per ora Convertia) si cercano anche sulla Scrivania e, se sono lì, si aggiornano lì.

### Perché un'app venga riconosciuta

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

Pubblicando una release su GitHub, l'app viene costruita e allegata da sola.

## Struttura

- `Sources/InstalliaCore`: GitHub, costruzione e installazione, senza interfaccia
- `Sources/Installia`: interfaccia
- `Tests`: test (`swift test`, serve Xcode)
- `Resources`: icona e carattere Inter (licenza SIL OFL, inclusa)
