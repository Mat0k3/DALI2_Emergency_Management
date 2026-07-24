# Screenshots

Immagini usate nel `README.md` di progetto. Salvale qui **con questi nomi esatti**, così i link
funzionano.

| File | Cosa mostra |
|---|---|
| `01-dashboard.png` | Web UI: dashboard con i **14 agenti attivi**, log unificato in tempo reale, pannelli laterali. |
| `02-send-event.png` | Web UI: pannello **Send Event** con l'iniezione manuale `new_oo(p1,80)` verso `health_sensor_cardiology_p1`. |
| `03-emergency-cycle.png` | Log: il **ciclo completo** innescato dall'evento iniettato — sensore sotto soglia → `alarm` → `def_urgency` → RRT assegnato → `taking_charge_emergency` (ed eventualmente `END EMERGENCY`). |
| `04-contract-net-cfp.png` | Log: personale interno insufficiente → `human_resource_request` → il broker apre la gara con `broadcast(propose(lend(...)))` a **tutti** i reparti. |
| `05-contract-net-award.png` | Log: le **offerte** dei reparti (`[BID]` con capacità residua), l'**aggiudicazione** `[AWARD]` al migliore, e i `reject_proposal` agli altri. |
| `06-metrics.png` | Terminale: output di `python scripts/compare_metrics.py baseline_dali2.log`. |

## Note

- `03` e `05` sono le due immagini più informative: la prima mostra il ciclo di un'emergenza
  end-to-end, la seconda la **competizione reale** fra offerenti (è ciò che distingue il Contract
  Net da un semplice inoltro).
- Per catturare `04`/`05` serve che un reparto 2/1/1 abbia **due emergenze insieme**. Se non
  succede spontaneamente, forza il prestito abbassando l'équipe in `config/reparti`
  (vedi `docs/USO.md §8`) e rigenera.
- Opzionali, se vuoi arricchire: la chiusura del prestito (`human_resource_lending` →
  `human_resource_reply` → `agree`), l'elenco degli agenti nel filtro del log, o l'agent inspector
  con i belief di un ward.
