# Contribuire a USB Port Mapper

Per segnalare un problema indica versione di macOS, versione di OpenCore, modello del controller USB, passi per riprodurlo, risultato atteso e risultato osservato.

Evita di allegare EFI, config.plist, sessioni o dump completi di IORegistry. Oscura seriali, UUID e nomi dei dispositivi nelle schermate.

Per proporre modifiche apri una pull request con una descrizione e i risultati di `swift test` su macOS. Aggiungi un test di regressione per i bug riproducibili. Distingui le verifiche in demo da quelle su hardware reale.
