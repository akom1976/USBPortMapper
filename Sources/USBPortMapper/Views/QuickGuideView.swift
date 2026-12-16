import SwiftUI
import USBMapCore

/// Guida rapida integrata: spiega il perché di ogni passaggio senza gergo inutile.
struct QuickGuideView: View {
    private struct Topic: Identifiable {
        let id = UUID()
        let title: String
        let symbol: String
        let body: String
    }

    private let topics: [Topic] = [
        .init(title: L("Perché serve una mappa USB"), symbol: "questionmark.circle",
              body: L("Da macOS 10.11 ogni controller USB può gestire al massimo 15 porte. Le schede madri spesso ne dichiarano di più (molte inesistenti). Senza una mappa alcune prese non funzionano, la velocità USB 3 manca o lo sleep si comporta male. La mappa dice a macOS quali porte esistono davvero e di che tipo sono.")),
        .init(title: L("Porte HS e SS: una presa, due porte"), symbol: "link",
              body: L("Ogni presa USB 3 è collegata a DUE porte: una HSxx (USB 2.0) e una SSxx (USB 3.x), dette companion. Una chiavetta USB 2.0 attiva la HS, una USB 3.0 la SS. Se escludi la HS, su quella presa non funzioneranno tastiere, mouse e chiavette USB 2.0. Usa “Abbina presa” per collegarle automaticamente.")),
        .init(title: L("Come testare le prese"), symbol: "checklist",
              body: L("1. Collega una chiavetta USB 2.0 in ogni presa, una alla volta, e attendi che la porta si illumini.\n2. Ripeti con una chiavetta o un disco USB 3.0.\n3. Scrivi nel campo “Presa fisica” dove si trova (es. “Posteriore, sopra la LAN”).\n4. Le porte che non si accendono mai sono quasi sempre porte fantasma: lasciale escluse.")),
        .init(title: L("Testare una USB‑C in entrambi i versi"), symbol: "arrow.triangle.2.circlepath",
              body: L("Inserisci un dispositivo USB‑C, annota la porta SS che si accende, poi giralo di 180°. Se si accende la STESSA porta la presa ha uno switch: tipo “USB‑C con switch” (Type 9). Se si accende una porta SS DIVERSA la presa è “senza switch” (Type 10): includi entrambe le porte SS.")),
        .init(title: L("Perché il Bluetooth va impostato come Interna"), symbol: "antenna.radiowaves.left.and.right",
              body: L("Schede Wi‑Fi/Bluetooth, webcam, hub RGB e lettori di impronte sono collegati internamente a una porta HS. Impostali come “Interna” (Type 255): macOS li tratta come non rimovibili, il Bluetooth non scompare e sleep/wake funzionano meglio. Le porte interne inutilizzate (es. header RGB che non usi) possono essere escluse per risparmiare posti.")),
        .init(title: L("Rientrare nel limite di 15"), symbol: "gauge.with.dots.needle.67percent",
              body: L("Escludi in quest'ordine: porte mai attivate nei test, porte SS di prese che usi solo come USB 2.0, porte interne inutilizzate, e solo per ultime le HS companion di prese USB 3 (perdendo il supporto USB 2.0 su quella presa). Ogni controller ha il suo limite: le porte di un secondo controller (es. ASMedia) non contano su XHC.")),
        .init(title: L("USBMap o UTBMap?"), symbol: "shippingbox",
              body: L("USBMap.kext usa solo componenti Apple: nessun kext aggiuntivo, ma vale solo per il modello SMBIOS scelto e solo per controller supportati nativamente.\nUTBMap.kext richiede USBToolBox.kext caricato prima: funziona con qualsiasi SMBIOS e con controller non nativi (insieme a XHCI-unsupported quando serve).")),
        .init(title: L("XHCI-unsupported e controller non riconosciuti"), symbol: "exclamationmark.triangle",
              body: L("Alcuni chipset (es. Intel serie 400/500/600 desktop, varie schede AMD/ASMedia) non vengono agganciati dal driver di macOS. Nella diagnostica compaiono come “senza driver”. Aggiungi XHCI-unsupported.kext oppure usa USBToolBox: dopo il riavvio le porte diventano visibili e mappabili.")),
        .init(title: L("Evitare boot loop e kernel panic"), symbol: "lifepreserver",
              body: L("• Tieni sempre una EFI di backup su una chiavetta.\n• Non includere più di 15 porte per controller.\n• Dopo l'installazione disattiva XhciPortLimit, USBInjectAll e vecchie mappe: mappe duplicate causano conflitti.\n• Se l'avvio si blocca, avvia dalla chiavetta di backup o disattiva il kext dal picker di OpenCore (OpenShell/ config alternativo) e correggi la mappa.\n• Se cambi SMBIOS con USBMap.kext, rigenera la mappa.")),
        .init(title: L("Salvare e riprendere il lavoro"), symbol: "square.and.arrow.down",
              body: L("Il file .usbmap contiene controller, porte, tipi, companion, note e i test già fatti. Riaprendolo, l'app lo confronta con le porte attuali senza perdere le tue scelte: utile dopo un aggiornamento del BIOS o per modificare la mappa più avanti."))
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("Guida rapida")).font(.largeTitle.bold())
                Text(L("Le basi della mappatura USB su Hackintosh, in breve.")).foregroundStyle(.secondary)
                ForEach(topics) { t in
                    Card(title: t.title, symbol: t.symbol) {
                        Text(t.body).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Card(title: L("Tipi di connettore"), symbol: "cable.connector") {
                    ForEach(ConnectorType.allCases) { t in
                        HStack(alignment: .firstTextBaseline) {
                            ConnectorBadge(type: t).frame(width: 170, alignment: .leading)
                            Text("\(t.shortCode) — \(t.help)").font(.callout)
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}
