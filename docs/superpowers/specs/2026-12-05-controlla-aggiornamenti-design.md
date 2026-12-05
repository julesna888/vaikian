# Pulsante "Controlla aggiornamenti"

**Perché:** oggi l'app non dice se esiste una versione nuova.

**Approcci**
1. Controlla e apri il download: semplice, nessuna chiave. **Scelto.**
2. Aggiornamento automatico: più comodo, ma richiede firma e `latest.json`; Mac a parte.

**Disegno (versione desktop, Windows e Linux)**
- Nelle Impostazioni: pulsante "Controlla aggiornamenti", con la versione attuale.
- Solo al clic l'app legge l'elenco delle release da GitHub. Nessun controllo automatico.
- Contano i tag `desktop-vX.Y.Z[-preview]`; si confronta X.Y.Z con la versione dell'app.
- Esiti: "Sei aggiornato", "Nuova versione X: Scarica" (apre la pagina della release), "Controllo non riuscito".
- README: precisare che questo controllo va in rete, solo su clic.

**Fuori:** installazione automatica, notifiche, versione Mac (Swift).

**Prova:** un test sul confronto delle versioni.

**Al costruttore:** scelta del modo di fare la richiesta HTTPS, con la dipendenza più leggera.
