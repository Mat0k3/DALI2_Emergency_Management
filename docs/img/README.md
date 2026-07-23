# Screenshots

Immagini richieste per la consegna d'esame. Catturale da un run dal vivo
(`docker compose up`, poi <http://localhost:8080>) e salvale qui **con questi nomi esatti**,
così i link nel README di progetto funzionano.

| File | Cosa catturare |
|---|---|
| `01-dashboard.png` | La **dashboard** con tutti i **14 agenti** elencati e attivi (pallino verde). Pagina intera. |
| `02-contract-net-log.png` | Il **log viewer** filtrato su `hr_coordinator`, con **una gara Contract Net completa**: la riga `[CFP]`, più righe `[BID]` da reparti diversi, la riga `[AWARD]`, poi `HR lended`. |
| `03-agent-inspector-ward.png` | L'**agent inspector** su un ward (es. `ward_surgery`), che mostra i suoi belief — `ward_equipe`, `urgency`, `rrt_assigned` — mentre un'emergenza è in corso. |
| `04-metrics.png` | Il **terminale** con l'output di `python scripts/compare_metrics.py baseline_dali2.log` (132/132 emergenze, conservazione OK, contract net 12/34/12, 0 appesi). |

Suggerimento: lascia girare il sistema qualche minuto prima di catturare `02`, così sei sicuro
che una gara con **più offerenti** sia già avvenuta (serve un reparto 2/1/1 con due emergenze
insieme). Se non compare, forza il prestito abbassando l'équipe di `surgery` in `config/reparti`
(vedi `docs/USO.md §8`) e rigenera.
