# USB Port Mapper

[![MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE) ![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black) [![1.0](https://img.shields.io/badge/version-1.0-blue)](CHANGELOG.md)

> **Prima di modificare OpenCore**, prepara una EFI di soccorso avviabile. La generazione delle mappe è stata testata localmente. La verifica al boot con OpenCore richiede ancora una prova completa su hardware reale.

App macOS nativa (Swift + SwiftUI + IOKit) per **mappare le porte USB di un Hackintosh** e
**esportare un kext pronto per OpenCore** (`USBMap.kext` nativo oppure `UTBMap.kext` per USBToolBox).

L'app legge controller e porte direttamente dall'IORegistry, evidenzia in tempo reale la porta in cui
inserisci un dispositivo, controlla il limite di 15 porte per controller, aiuta ad abbinare le porte
companion HS/SS e genera l'`Info.plist` del kext.

---

## Assistente USB

La voce **Assistente USB** nella barra laterale gestisce le fasi di scoperta su controller XHCI con driver nativo, senza script esterni. La demo resta separata.

1. Prepara una EFI di soccorso. Premi **Avvia e salva la sessione**. Prova le prese attualmente visibili con dispositivi USB 2 e USB 3. Prova i due versi delle USB-C. Il sistema può mostrare una tabella porte senza identificarne l’origine. **Analizza config.plist** confronta le voci USB note abilitate nel file e segnala conflitti, ordine UTB e XhciPortLimit. Il file selezionato potrebbe essere diverso da quello usato all’avvio.
2. Il valore di port-count e l’indirizzo più alto osservato definiscono il primo intervallo. Puoi aumentarlo fino a 255. Un buco nella numerazione è un candidato, non dimostra l’esistenza di una presa. Mantieni collegati tastiera e mouse. Seleziona eventuali altre porte da proteggere. Il dummy riserva gli indirizzi occupati e seleziona fino a 15 porte per controller. Sugli altri controller nativi conserva le porte visibili.
3. Genera **USBMapDummy.kext** in una cartella di lavoro. **Prepara copia del config** scrive un nuovo file config-USBMapDummy.plist senza sovrascrivere l’originale. Disabilita le mappe standard riconosciute e XhciPortLimit e aggiunge il bundle esportato. Controlla eventuali kext rinominati, condizioni MinKernel/MaxKernel, tabelle ACPI e personalizzazioni. Il controllo non equivale a una validazione completa di OpenCore. La copia contiene i dati privati della configurazione originale.
4. Installa il bundle in EFI/OC/Kexts e la copia verificata come EFI/OC/config.plist. Riavvia e riapri l’app. Controlla gli esiti e prova tutte le prese. Le porte UK vengono riassociate alle porte note per controller e indirizzo. Concludi la fase per passare al gruppo successivo. Gli indirizzi provati e non pubblicati vengono elencati separatamente. Per ripetere una fase puoi annullarla prima di confermarla.
5. Seleziona le porte definitive, verifica gli abbinamenti HS/SS e i tipi, quindi esporta. Ripeti l’installazione con il config aggiornato e la mappa definitiva al posto del dummy. Per UTBMap serve USBToolBox già abilitato. Al successivo avvio l’app controlla il marcatore univoco dell’esportazione, il controller PCI, lo SMBIOS se richiesto, indirizzi, nomi, bus e connettori. Una proprietà non pubblicata dal driver impedisce la conferma automatica. Ripeti sempre i test fisici.

Il recupero automatico usa **~/Library/Application Support/USBPortMapper/Session.json**. Contiene il progetto, i nomi dei dispositivi, lo stato della procedura e la mappa attesa. Le modifiche vengono salvate in modo atomico mentre la sessione è attiva. **Archivia e termina sessione** interrompe la ripresa automatica. Salva anche un file .usbmap per conservare una copia portabile del progetto. La procedura non monta né cambia automaticamente la EFI e non riavvia il computer.

---

## Requisiti

| | |
|---|---|
| macOS | 13 Ventura o successivo (anche su Hackintosh) |
| Xcode | 15 o successivo (oppure solo i Command Line Tools con Swift 5.9+) |
| Permessi | nessuno: l'IORegistry è leggibile senza privilegi di amministratore |

## Compilare ed eseguire

### Con Xcode (consigliato)
1. Apri Xcode ▸ **File ▸ Open…** e seleziona il file `Package.swift` (o la cartella `USBPortMapper`).
2. In alto scegli lo schema **USBPortMapper** e come destinazione **My Mac**.
3. Premi **⌘R**. Per i test della logica: **⌘U**.

### Da Terminale
```bash
cd USBPortMapper
swift run                 # compila e avvia
swift test                # esegue i test della logica (USBMapCore)
bash Scripts/build_app.sh # crea build/USB Port Mapper.app (release, firma ad-hoc)
open "build/USB Port Mapper.app"
```

> Se macOS dice che l'app "non può essere aperta" la prima volta: clic destro sull'app ▸ **Apri**.

---

## Lingue

L'interfaccia è disponibile in **italiano, inglese, spagnolo, francese, tedesco, portoghese, russo,
cinese semplificato e giapponese**. Di default segue la lingua di macOS; si può cambiare dal globo in
fondo alla barra laterale o da **Mappatura ▸ Lingua** (la scelta viene ricordata).

Le traduzioni sono in `Sources/USBPortMapper/Resources/<lingua>.lproj/Localizable.strings`.
Le chiavi sono le frasi italiane del codice (`L("…")`), quindi una frase non tradotta appare in italiano.
Per aggiungere una lingua: crea `<codice>.lproj/Localizable.strings`, aggiungila a
`Loc.supportedLanguages` (`USBMapCore/Localization.swift`) e a `CFBundleLocalizations` in `Scripts/build_app.sh`.

---

## Icona

Rounded square scuro con il simbolo USB e un pannello I/O con tre prese colorate come nell'app:
USB 2.0 (blu), USB 3.x (teal, evidenziata in verde = porta appena rilevata) e USB‑C (viola).
Il sorgente vettoriale è `Resources/AppIcon.svg`; `build_app.sh` copia `AppIcon.icns` nel bundle.

---

## Come si usa (flusso guidato)

1. **Rilevamento** – controller trovati (`XHC`, `XHC1`, `PTXH`…), ID PCI, numero di porte HS/SS,
   stato di USBToolBox / USBInjectAll, controller senza driver (servono XHCI-unsupported o USBToolBox),
   checklist dei test USB 2.0 / 3.0.
2. **Mappatura live** – griglia delle porte. Inserisci una chiavetta USB 2.0 e poi una USB 3.0 in ogni
   presa: la porta si illumina e mostra dispositivo, velocità negoziata, `Port xx`, bus e controller.
   Le porte su cui hai visto un dispositivo vengono incluse automaticamente.
   **Abbina presa** collega automaticamente HS ↔ SS quando inserisci un 2.0 e un 3.0 nella stessa presa.
3. **Tipi e limite** – tipo di connettore per ogni porta (USB 2.0 `0`, USB 3.x `3`, USB‑C con switch `9`,
   USB‑C senza switch `10`, Interna `255`, Escludi), contatore live dei 15 endpoint per controller con
   suggerimenti (e pulsante per applicarli) su cosa escludere.
4. **Esporta kext** – scelta USBMap/UTBMap, nome, modello SMBIOS, validazione, riepilogo delle porte,
   anteprima e copia dell'`Info.plist`, copia della voce per `config.plist`, esportazione del bundle
   (puoi scegliere direttamente `EFI/OC/Kexts`) e promemoria finali.

Il progetto si salva come file **`.usbmap`** (JSON leggibile) con ⌘S e si riapre con ⌘O: le scelte
vengono fuse con le porte rilevate in quel momento.

Su una macchina senza controller XHCI (es. una VM) puoi provare l'interfaccia con **Mappatura ▸ Modalità demo**:
clic destro su una porta ▸ "Simula dispositivo".

---

## Architettura

```
USBPortMapper/
├── Package.swift
├── Sources/
│   ├── USBMapCore/                 ← logica pura (solo Foundation), testabile
│   │   ├── Models.swift            ConnectorType, PortBus, USBSpeed, USBPort, USBController,
│   │   │                           KextFlavor, MappingProject
│   │   ├── MappingEngine.swift     fusione scansione ↔ progetto, eventi di collegamento,
│   │   │                           companion HS/SS, suggerimenti per il limite di 15
│   │   ├── Localization.swift  L("…"), lingue supportate, scelta della lingua
│   │   ├── Validator.swift         controlli pre‑esportazione (errori / avvisi / info)
│   │   ├── KextGenerator.swift     Info.plist e bundle .kext (USBMap / UTBMap), snippet config.plist
│   │   └── ProjectStore.swift      salvataggio .usbmap (JSON) + dati demo
│   └── USBPortMapper/              ← app macOS
│       ├── App/
│       │   ├── USBPortMapperApp.swift   @main, menu e scorciatoie
│       │   └── AppModel.swift           stato centrale (ObservableObject, MVVM)
│       ├── Services/
│       │   ├── IORegistryScanner.swift  lettura controller/porte/dispositivi via IOKit
│       │   ├── USBHotplugMonitor.swift  notifiche IOKit di collegamento/scollegamento
│       │   └── SystemDiagnostics.swift  SMBIOS, versione macOS, kext USB caricati
│       ├── Resources/AppIcon.png        icona nel Dock quando si avvia da Xcode / swift run
│       ├── Resources/*.lproj            traduzioni (it, en, es, fr, de, pt, ru, zh-Hans, ja)
│       └── Views/                       SwiftUI: Content, Diagnostics, Mapping, Assignment,
│                                        Export, QuickGuide, Components
├── Tests/USBMapCoreTests/          test XCTest della logica e del formato del kext
├── Resources/                      AppIcon.svg (sorgente), AppIcon.icns, AppIcon-1024.png
└── Scripts/build_app.sh            crea il bundle .app (con icona)
```

### Flusso dei dati
```
IOKit (IORegistry) ──► IORegistryScanner ──► [DetectedController]
                                                   │
USBHotplugMonitor (IOServiceAddMatchingNotification)│ ogni collegamento → nuova scansione
                                                   ▼
                       MappingEngine.merge ──► MappingProject (scelte utente + test)
                                                   │            │
                                     Validator ◄───┘            └──► KextGenerator ──► USBMap.kext
                                                   │
                                              SwiftUI views (AppModel)
```

### Lettura IORegistry
```
XHC@14           <IOPCIDevice>          vendor-id, device-id, class-code (0x0C0330)
└ XHC@14000000   <AppleUSBXHCI…>        driver Apple → nome ACPI del controller ("XHC")
  ├ HS01@…       <AppleUSB20XHCIPort>   "port" (Data LE) → indirizzo, "UsbConnector"
  │ └ …          <IOUSBHostDevice>      "USB Product Name", "USBSpeed"
  └ SS01@…       <AppleUSB30XHCIPort>
```
I dispositivi PCI di classe XHCI senza un driver `AppleUSBXHCI` vengono segnalati come non supportati.

### Kext generato

`USBMap.kext/Contents/Info.plist`, personality per controller (esempio):
```xml
<key>XHC-iMac19,1</key>
<dict>
  <key>CFBundleIdentifier</key>   <string>com.apple.driver.AppleUSBHostMergeProperties</string>
  <key>IOClass</key>              <string>AppleUSBHostMergeProperties</string>
  <key>IONameMatch</key>          <string>XHC</string>
  <key>IOProviderClass</key>      <string>AppleUSBXHCISPTLP</string>
  <key>model</key>                <string>iMac19,1</string>
  <key>IOProviderMergeProperties</key>
  <dict>
    <key>port-count</key> <data>EQAAAA==</data>          <!-- 17, little-endian -->
    <key>ports</key>
    <dict>
      <key>HS01</key> <dict><key>UsbConnector</key><integer>3</integer><key>port</key><data>AQAAAA==</data></dict>
      <key>SS01</key> <dict><key>UsbConnector</key><integer>3</integer><key>port</key><data>EQAAAA==</data></dict>
    </dict>
  </dict>
</dict>
```
Con **UTBMap** la personality usa invece `IOClass = USBToolBox`, `IOProviderClass = IOPCIDevice`,
`IOPCIPrimaryMatch` (es. `0xa36d8086`) e `OSBundleLibraries` → `com.dhinakg.USBToolBox.kext`.

In `config.plist ▸ Kernel ▸ Add`: `BundlePath = USBMap.kext`, `ExecutablePath` vuoto,
`PlistPath = Contents/Info.plist` (l'app copia la voce pronta negli appunti).

---

## Note di sicurezza

* Se macOS nasconde alcune porte, usa la scoperta per gruppi nell’Assistente USB.
* Tieni sempre una EFI di backup su chiavetta.
* Dopo l'installazione del kext disattiva USBInjectAll, XhciPortLimit e le vecchie mappe.
* Se cambi SMBIOS con `USBMap.kext` (matching su `model`), rigenera la mappa o usa UTBMap.

## Licenza e contributi

USB Port Mapper è distribuito con [licenza MIT](LICENSE). Grazie a CorpNewt, USBToolBox e al team di OpenCore. Vedi [riferimenti e attribuzioni](THIRD_PARTY_NOTICES.md), [changelog](CHANGELOG.md) e [guida ai contributi](CONTRIBUTING.md).
