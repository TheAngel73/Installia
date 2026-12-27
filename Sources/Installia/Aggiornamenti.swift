// Aggiornamenti.swift — controlla se c'è una versione nuova dell'app su GitHub e la installa.
//
// File a sé, uguale per tutte le app della suite: non dipende da Provinia. Si configura
// dall'Info.plist (lo scrive crea_app.sh):
//   AggiornamentiRepo   repository con le release, es. «TheAngel73/Provinia» (deve essere pubblico)
//   AggiornamentiTag    inizio del nome delle release di questa app, es. «v» (v1.7) o «provinia-v»
//                       se più app condividono lo stesso repository
//   AggiornamentiZip    espressione regolare del nome dello zip, es. «^Provinia-.*-AppleSilicon\.zip$»
// Se manca AggiornamentiRepo il controllo è spento (i menu dicono perché).
//
// Come funziona:
//   1. all'avvio (al massimo una volta al giorno, si può spegnere) o dal menu chiede a GitHub
//      l'elenco delle release e prende la versione più alta che ha lo zip allegato;
//   2. se è più nuova di quella in uso chiede se aggiornare, mostrando le novità;
//   3. scarica lo zip accanto all'app (stesso disco), lo estrae con ditto e controlla che
//      sia la stessa app (identificativo), che il numero sia quello atteso e che la firma valga;
//   4. l'app si chiude normalmente (con tutte le sue domande e i salvataggi); solo quando sta
//      davvero uscendo parte un piccolo script che aspetta la fine dei processi, mette la
//      nuova app al posto della vecchia (la vecchia resta da parte finché lo scambio non riesce)
//      e la riapre.
// Uso nell'AppDelegate:
//   let aggiornatore = Aggiornatore(nomeApp: "Provinia")
//   aggiornatore.processiDaAspettare = { [server.pid] }     // facoltativo
//   aggiornatore.aggiungiVoci(a: menuApp, posizione: indice)
//   aggiornatore.controllaAllAvvio()

import Cocoa

final class Aggiornatore: NSObject, URLSessionDownloadDelegate {
    let nomeApp: String
    let repo: String
    let prefissoTag: String
    let modelloZip: NSRegularExpression?
    /// Processi da lasciar finire prima di sostituire l'app (es. il motore Python).
    var processiDaAspettare: () -> [Int32] = { [] }
    /// Registro dell'app (facoltativo): qui finiscono anche i messaggi dello script.
    var registro: String?

    private let chiaveAuto = "AggiornamentiAutomatici"
    private let chiaveUltimo = "AggiornamentiUltimoControllo"
    private let chiaveSalta = "AggiornamentiSaltaVersione"
    private var occupato = false
    private var vocemenuAuto: NSMenuItem?

    // download in corso
    private var sessione: URLSession?
    private var pannello: NSPanel?
    private var barra: NSProgressIndicator?
    private var scritta: NSTextField?
    private var inArrivo: Release?

    // installazione pronta, da fare all'uscita
    private var pronta: (nuova: URL, cartella: URL, richiestaAlle: Date)?

    struct Release {
        let versione: String
        let titolo: String
        let note: String
        let pagina: URL?
        let zip: URL
        let dimensione: Int
    }

    init(nomeApp: String) {
        self.nomeApp = nomeApp
        let info = Bundle.main.infoDictionary ?? [:]
        repo = (info["AggiornamentiRepo"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        prefissoTag = info["AggiornamentiTag"] as? String ?? "v"
        let modello = info["AggiornamentiZip"] as? String ?? "\\.zip$"
        modelloZip = try? NSRegularExpression(pattern: modello, options: [.caseInsensitive])
        super.init()
        UserDefaults.standard.register(defaults: [chiaveAuto: true])
        NotificationCenter.default.addObserver(self, selector: #selector(appEsce(_:)),
                                               name: NSApplication.willTerminateNotification, object: nil)
    }

    var versioneAttuale: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    // MARK: menu

    /// Aggiunge «Controlla aggiornamenti…» e «Controlla all'avvio» al menu, dalla posizione indicata.
    func aggiungiVoci(a menu: NSMenu, posizione: Int) {
        let ora = NSMenuItem(title: "Controlla aggiornamenti…", action: #selector(controllaOra(_:)), keyEquivalent: "")
        ora.target = self
        let auto = NSMenuItem(title: "Controlla aggiornamenti all'avvio", action: #selector(cambiaAuto(_:)), keyEquivalent: "")
        auto.target = self
        auto.state = UserDefaults.standard.bool(forKey: chiaveAuto) ? .on : .off
        vocemenuAuto = auto
        menu.insertItem(ora, at: posizione)
        menu.insertItem(auto, at: posizione + 1)
    }

    @objc func cambiaAuto(_ sender: NSMenuItem) {
        let attivo = !UserDefaults.standard.bool(forKey: chiaveAuto)
        UserDefaults.standard.set(attivo, forKey: chiaveAuto)
        sender.state = attivo ? .on : .off
    }

    @objc func controllaOra(_ sender: Any?) {
        controlla(silenzioso: false)
    }

    /// Da chiamare a fine avvio: controlla dopo qualche secondo, se è passato almeno un giorno.
    func controllaAllAvvio(ritardo: TimeInterval = 20) {
        guard UserDefaults.standard.bool(forKey: chiaveAuto), !repo.isEmpty else { return }
        let ultimo = UserDefaults.standard.double(forKey: chiaveUltimo)
        guard Date().timeIntervalSince1970 - ultimo > 20 * 3600 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + ritardo) { [weak self] in
            self?.controlla(silenzioso: true)
        }
    }

    // MARK: controllo

    func controlla(silenzioso: Bool) {
        guard !occupato, pronta == nil else {
            if !silenzioso { avviso("Aggiornamento già in corso", "Aspetta che finisca il download o l'installazione.") }
            return
        }
        guard !repo.isEmpty, let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=100") else {
            if !silenzioso { avviso("Controllo non disponibile", "Questa copia di \(nomeApp) non sa dove cercare gli aggiornamenti.") }
            return
        }
        occupato = true
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("\(nomeApp)-aggiornamenti", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.occupato = false
                let codice = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard err == nil, codice == 200, let data = data,
                      let lista = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                    self.scriviRegistro("controllo aggiornamenti non riuscito: \(err?.localizedDescription ?? "risposta \(codice)")")
                    if !silenzioso {
                        let motivo = codice == 404 ? "Le release non si trovano (il repository è privato o non esiste)."
                            : codice == 403 ? "GitHub ha rifiutato la richiesta: troppi controlli in poco tempo, riprova fra un'ora."
                            : "Controlla la connessione a internet e riprova."
                        self.avviso("Non riesco a controllare gli aggiornamenti", motivo)
                    }
                    return
                }
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: self.chiaveUltimo)
                self.esamina(lista, silenzioso: silenzioso)
            }
        }.resume()
    }

    private func esamina(_ lista: [[String: Any]], silenzioso: Bool) {
        var migliore: Release?
        for r in lista {
            if r["draft"] as? Bool == true || r["prerelease"] as? Bool == true { continue }
            guard let tag = r["tag_name"] as? String, tag.hasPrefix(prefissoTag) else { continue }
            let versione = String(tag.dropFirst(prefissoTag.count))
            guard Aggiornatore.confronta(versione, "0") > 0 else { continue }
            // lo zip arriva qualche minuto dopo la pubblicazione: senza, la release non conta ancora
            let allegati = r["assets"] as? [[String: Any]] ?? []
            guard let zip = allegati.first(where: { a in
                guard let nome = a["name"] as? String, let re = modelloZip else { return false }
                return re.firstMatch(in: nome, range: NSRange(nome.startIndex..., in: nome)) != nil
            }), let indirizzo = (zip["browser_download_url"] as? String).flatMap(URL.init(string:)) else { continue }
            if let m = migliore, Aggiornatore.confronta(versione, m.versione) <= 0 { continue }
            migliore = Release(versione: versione,
                               titolo: r["name"] as? String ?? "",
                               note: r["body"] as? String ?? "",
                               pagina: (r["html_url"] as? String).flatMap(URL.init(string:)),
                               zip: indirizzo,
                               dimensione: zip["size"] as? Int ?? 0)
        }
        guard let nuova = migliore, Aggiornatore.confronta(nuova.versione, versioneAttuale) > 0 else {
            if !silenzioso {
                avviso("Hai già l'ultima versione", "\(nomeApp) \(versioneAttuale) è la versione più recente.")
            }
            return
        }
        if silenzioso && UserDefaults.standard.string(forKey: chiaveSalta) == nuova.versione { return }
        proponi(nuova, silenzioso: silenzioso)
    }

    private func proponi(_ r: Release, silenzioso: Bool) {
        let alert = NSAlert()
        alert.messageText = "È disponibile \(nomeApp) \(r.versione)"
        var testo = "Ora hai la versione \(versioneAttuale)."
        let note = Aggiornatore.testoSemplice(r.note)
        if !note.isEmpty {
            testo += "\n\nNovità:\n" + (note.count > 900 ? String(note.prefix(900)) + "…" : note)
        }
        if r.dimensione > 0 {
            testo += "\n\nDownload: \(ByteCountFormatter.string(fromByteCount: Int64(r.dimensione), countStyle: .file))."
        }
        testo += " \(nomeApp) si chiude e si riapre da sola."
        alert.informativeText = testo
        alert.addButton(withTitle: "Aggiorna e riavvia")
        alert.addButton(withTitle: "Più tardi")
        alert.addButton(withTitle: "Salta questa versione")
        if silenzioso {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Non controllare più all'avvio"
        }
        NSApp.activate(ignoringOtherApps: true)
        let scelta = alert.runModal()
        if alert.suppressionButton?.state == .on {
            UserDefaults.standard.set(false, forKey: chiaveAuto)
            vocemenuAuto?.state = .off
        }
        switch scelta {
        case .alertFirstButtonReturn: scarica(r)
        case .alertThirdButtonReturn: UserDefaults.standard.set(r.versione, forKey: chiaveSalta)
        default: break
        }
    }

    // MARK: download

    private func scarica(_ r: Release) {
        let app = Bundle.main.bundleURL
        let cartellaApp = app.deletingLastPathComponent()
        // aperta direttamente dallo zip o da «Download» senza spostarla: macOS la esegue da una
        // copia temporanea in sola lettura e non si può sostituire
        if app.path.contains("/AppTranslocation/") {
            avviso("Sposta prima \(nomeApp) in Applicazioni",
                   "Questa copia è aperta da una posizione che macOS tiene in sola lettura. Trascina \(nomeApp) nella cartella Applicazioni, riaprila e riprova.")
            return
        }
        guard FileManager.default.isWritableFile(atPath: cartellaApp.path),
              FileManager.default.isWritableFile(atPath: app.path) else {
            let alert = NSAlert()
            alert.messageText = "Non posso sostituire \(nomeApp)"
            alert.informativeText = "La cartella «\(cartellaApp.path)» non è modificabile con il tuo utente. Puoi scaricare la versione \(r.versione) dalla pagina della release e installarla a mano."
            alert.addButton(withTitle: "Apri la pagina")
            alert.addButton(withTitle: "Annulla")
            if alert.runModal() == .alertFirstButtonReturn, let p = r.pagina { NSWorkspace.shared.open(p) }
            return
        }
        occupato = true
        inArrivo = r
        mostraPannello("Scarico \(nomeApp) \(r.versione)…")
        let s = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: .main)
        sessione = s
        var req = URLRequest(url: r.zip)
        req.setValue("\(nomeApp)-aggiornamenti", forHTTPHeaderField: "User-Agent")
        req.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        s.downloadTask(with: req).resume()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let totale = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : Int64(inArrivo?.dimensione ?? 0)
        guard totale > 0 else { return }
        barra?.isIndeterminate = false
        barra?.doubleValue = Double(totalBytesWritten) / Double(totale) * 100
        scritta?.stringValue = "Scarico \(nomeApp) \(inArrivo?.versione ?? "")… "
            + ByteCountFormatter.string(fromByteCount: totalBytesWritten, countStyle: .file) + " di "
            + ByteCountFormatter.string(fromByteCount: totale, countStyle: .file)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // il file temporaneo sparisce appena si esce da qui: si sposta subito accanto all'app
        guard let r = inArrivo else { return }
        let codice = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard codice == 200 else { fallito("Il download non è riuscito (risposta \(codice))."); return }
        do {
            // cartella temporanea sullo stesso disco dell'app: lo scambio finale è un semplice spostamento
            let cartella = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                       appropriateFor: Bundle.main.bundleURL, create: true)
            let zip = cartella.appendingPathComponent("aggiornamento.zip")
            try FileManager.default.moveItem(at: location, to: zip)
            scritta?.stringValue = "Controllo \(nomeApp) \(r.versione)…"
            barra?.isIndeterminate = true
            barra?.startAnimation(nil)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let esito = self?.prepara(zip: zip, cartella: cartella, versione: r.versione)
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    switch esito {
                    case .some(.success(let nuova)): self.pronto(nuova: nuova, cartella: cartella)
                    case .some(.failure(let e)):
                        try? FileManager.default.removeItem(at: cartella)
                        self.fallito(e.messaggio)
                    case .none: break
                    }
                }
            }
        } catch {
            fallito("Non riesco a salvare il download: \(error.localizedDescription)")
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if sessione === session { sessione = nil }
        guard let e = error else { return }
        if (e as NSError).code == NSURLErrorCancelled { chiudiPannello(); occupato = false; return }
        fallito("Il download si è interrotto: \(e.localizedDescription)")
    }

    struct Errore: Error { let messaggio: String }

    /// Estrae lo zip e controlla che contenga davvero la nuova versione di questa app.
    private func prepara(zip: URL, cartella: URL, versione: String) -> Result<URL, Errore> {
        let estratta = cartella.appendingPathComponent("estratta")
        guard esegui("/usr/bin/ditto", ["-x", "-k", zip.path, estratta.path]) == 0 else {
            return .failure(Errore(messaggio: "Lo zip scaricato è rovinato."))
        }
        try? FileManager.default.removeItem(at: zip)
        let contenuto = (try? FileManager.default.contentsOfDirectory(at: estratta, includingPropertiesForKeys: nil)) ?? []
        guard let nuova = contenuto.first(where: { $0.pathExtension == "app" }),
              let info = NSDictionary(contentsOf: nuova.appendingPathComponent("Contents/Info.plist")) else {
            return .failure(Errore(messaggio: "Nello zip non c'è l'app."))
        }
        guard info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
            return .failure(Errore(messaggio: "Lo zip contiene un'altra app: aggiornamento annullato."))
        }
        guard info["CFBundleShortVersionString"] as? String == versione else {
            return .failure(Errore(messaggio: "Lo zip contiene la versione \(info["CFBundleShortVersionString"] as? String ?? "?") invece della \(versione)."))
        }
        guard esegui("/usr/bin/codesign", ["--verify", "--deep", "--strict", nuova.path]) == 0 else {
            return .failure(Errore(messaggio: "La firma della nuova app non è valida: aggiornamento annullato."))
        }
        _ = esegui("/usr/bin/xattr", ["-dr", "com.apple.quarantine", nuova.path])
        return .success(nuova)
    }

    private func pronto(nuova: URL, cartella: URL) {
        chiudiPannello()
        occupato = false
        pronta = (nuova, cartella, Date())
        scriviRegistro("aggiornamento pronto: \(nuova.path)")
        // uscita normale: l'AppDelegate può ancora chiedere conferma (lavori in corso) o salvare
        NSApp.terminate(nil)
    }

    private func fallito(_ messaggio: String) {
        chiudiPannello()
        occupato = false
        inArrivo = nil
        scriviRegistro("aggiornamento non riuscito: \(messaggio)")
        avviso("Aggiornamento non riuscito", messaggio + "\n\nLa versione in uso non è stata toccata.")
    }

    // MARK: sostituzione, all'uscita

    @objc private func appEsce(_ note: Notification) {
        guard let p = pronta else { return }
        pronta = nil
        // se l'utente ha annullato l'uscita e chiude molto più tardi, si installa ma non si riapre
        let riapri = Date().timeIntervalSince(p.richiestaAlle) < 120
        let script = p.cartella.appendingPathComponent("installa.sh")
        let testo = """
        #!/bin/bash
        # Scritto da \(nomeApp) per installare l'aggiornamento: aspetta che l'app sia chiusa,
        # mette la nuova al posto della vecchia e la riapre.
        VECCHIA="$1"; NUOVA="$2"; CARTELLA="$3"; RIAPRI="$4"; shift 4
        log() { echo "$(date '+%Y-%m-%d %H:%M:%S') aggiornamento: $*"; }
        for pid in "$@"; do
          for _ in $(seq 1 240); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
          if kill -0 "$pid" 2>/dev/null; then log "il processo $pid non si chiude: annullato"; exit 1; fi
        done
        sleep 1
        if ! mv "$VECCHIA" "$CARTELLA/vecchia.app"; then
          log "non riesco a spostare la versione in uso: annullato"
          [ "$RIAPRI" = 1 ] && open "$VECCHIA"
          exit 1
        fi
        if mv "$NUOVA" "$VECCHIA"; then
          log "installata in $VECCHIA"
        else
          log "non riesco a mettere al suo posto la nuova versione: rimessa quella di prima"
          mv "$CARTELLA/vecchia.app" "$VECCHIA"
        fi
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$VECCHIA" >/dev/null 2>&1
        [ "$RIAPRI" = 1 ] && open "$VECCHIA"
        rm -rf "$CARTELLA"
        """
        do {
            try testo.write(to: script, atomically: true, encoding: .utf8)
            let p2 = Process()
            p2.executableURL = URL(fileURLWithPath: "/bin/bash")
            let pids = [ProcessInfo.processInfo.processIdentifier] + processiDaAspettare()
            p2.arguments = [script.path, Bundle.main.bundleURL.path, p.nuova.path, p.cartella.path, riapri ? "1" : "0"]
                + pids.filter { $0 > 0 }.map(String.init)
            if let r = registro, let h = FileHandle(forWritingAtPath: r) {
                h.seekToEndOfFile()
                p2.standardOutput = h
                p2.standardError = h
            } else {
                p2.standardOutput = FileHandle.nullDevice
                p2.standardError = FileHandle.nullDevice
            }
            try p2.run()
        } catch {
            scriviRegistro("non riesco ad avviare l'installazione: \(error.localizedDescription)")
        }
    }

    // MARK: finestrella di avanzamento

    private func mostraPannello(_ testo: String) {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 110),
                        styleMask: [.titled], backing: .buffered, defer: false)
        p.title = "Aggiornamento di \(nomeApp)"
        p.isReleasedWhenClosed = false
        let v = NSView(frame: p.contentRect(forFrameRect: p.frame))
        let t = NSTextField(labelWithString: testo)
        t.frame = NSRect(x: 20, y: 70, width: 380, height: 20)
        let b = NSProgressIndicator(frame: NSRect(x: 20, y: 46, width: 380, height: 16))
        b.style = .bar
        b.isIndeterminate = true
        b.minValue = 0
        b.maxValue = 100
        b.startAnimation(nil)
        let annulla = NSButton(title: "Annulla", target: self, action: #selector(annullaDownload(_:)))
        annulla.frame = NSRect(x: 310, y: 8, width: 96, height: 30)
        annulla.keyEquivalent = "\u{1b}"
        v.addSubview(t); v.addSubview(b); v.addSubview(annulla)
        p.contentView = v
        p.center()
        p.makeKeyAndOrderFront(nil)
        pannello = p; barra = b; scritta = t
    }

    @objc private func annullaDownload(_ sender: Any?) {
        if let s = sessione { s.invalidateAndCancel(); sessione = nil }
        inArrivo = nil
        occupato = false
        chiudiPannello()
    }

    private func chiudiPannello() {
        pannello?.orderOut(nil)
        pannello = nil; barra = nil; scritta = nil
    }

    // MARK: utilità

    private func avviso(_ titolo: String, _ testo: String) {
        let alert = NSAlert()
        alert.messageText = titolo
        alert.informativeText = testo
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func esegui(_ comando: String, _ argomenti: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: comando)
        p.arguments = argomenti
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    private func scriviRegistro(_ riga: String) {
        guard let r = registro, let h = FileHandle(forWritingAtPath: r) else { return }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        h.seekToEndOfFile()
        h.write("\(f.string(from: Date())) \(riga)\n".data(using: .utf8)!)
        h.closeFile()
    }

    /// Confronta due numeri di versione («1.6.1», «1.10»): >0 se a è più nuova di b.
    static func confronta(_ a: String, _ b: String) -> Int {
        func parti(_ s: String) -> [Int] {
            s.split(whereSeparator: { !$0.isNumber }).map { Int($0) ?? 0 }
        }
        let x = parti(a), y = parti(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q ? 1 : -1 }
        }
        return 0
    }

    /// Le note della release sono in Markdown: per la finestra bastano le righe senza segni.
    static func testoSemplice(_ md: String) -> String {
        var righe: [String] = []
        for r in md.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n") {
            var s = r.trimmingCharacters(in: .whitespaces)
            // riga che continua la precedente (testo a capo con il rientro)
            if r.hasPrefix(" "), !s.isEmpty, !s.hasPrefix("- "), !s.hasPrefix("* "),
               let ultima = righe.last, !ultima.isEmpty {
                righe[righe.count - 1] = ultima + " " + s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
                continue
            }
            while s.hasPrefix("#") { s.removeFirst() }
            if s.hasPrefix("- ") || s.hasPrefix("* ") { s = "• " + String(s.dropFirst(2)) }
            s = s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            s = s.trimmingCharacters(in: .whitespaces)
            if s.isEmpty && (righe.last?.isEmpty ?? true) { continue }
            righe.append(s)
        }
        return righe.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
