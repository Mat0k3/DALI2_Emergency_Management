# Guida all'uso — avvio, arresto, monitoraggio, debug

Guida operativa quotidiana del sistema.

> Per capire **cosa fa** il codice: `docs/ANATOMIA.md`.
> Per il **perché** del design: `docs/GAIA.md`.

---

## 1. Il modello mentale

Ci sono **due mondi** che condividono gli stessi file:

```
HOST (Windows/macOS/Linux)              CONTAINER (Docker)
DALI2\                       <──────>   /dali2/
  templates\ward.template.pl              (non montata: si rigenera)
  examples\emergency_hospital.pl          /dali2/examples/emergency_hospital.pl
  src\                                    /dali2/src/
```

- **Si edita sull'host** (i template, non il file generato)
- **Si esegue nel container** (SWI-Prolog + Redis, via Docker Compose)
- `examples/`, `src/` e `web/` sono **montati come volume**: per cambiare il file degli agenti
  **non serve rifare il build**, basta riavviare.

E soprattutto, il ciclo fondamentale:

```
templates/*.pl  ──[ python generate.py ]──►  examples/emergency_hospital.pl  ──►  docker compose up
```

> ⚠️ **Non si modifica mai `examples/emergency_hospital.pl` a mano**: è generato, e la prossima
> rigenerazione sovrascrive tutto. Si modificano i **template**.

---

## 2. Prerequisiti

- **Docker Desktop** in esecuzione — <https://www.docker.com/products/docker-desktop>
  (Docker Compose avvia Redis automaticamente: nessuna installazione separata)
- **Python 3.8+** sull'host, per il generatore e lo script delle metriche

Nessuna installazione di SWI-Prolog o Redis è necessaria se si usa Docker.

---

## 3. Generare il sistema

```sh
python generate.py
```

Output atteso:

```
[generate.py] scritto examples\emergency_hospital.pl: 2 ward, 3 health_sensor, +values_simulator +logger
```

Il generatore legge `config/reparti` e `config/pazienti` ed espande i template. È
**deterministico**: stesso input → stesso output byte-identico.

---

## 4. Avviare il sistema

```powershell
# PowerShell (Windows)
$env:AGENT_FILE="examples/emergency_hospital.pl"; docker compose up --build
```

```sh
# bash (Linux/macOS/Git Bash)
AGENT_FILE=examples/emergency_hospital.pl docker compose up --build
```

Il `--build` serve solo la **prima volta** (o dopo modifiche al `Dockerfile`). Poi basta
`docker compose up`.

**Web UI:** <http://localhost:8080> — dashboard, log viewer, message sender, agent inspector.

Con la configurazione di default partono **14 agenti**:

```
ward_cardiology · ward_surgery · ward_icu · ward_pediatrics
health_sensor_<reparto>_<paziente>   (7 istanze)
hr_coordinator · values_simulator · logger
```

> ⚠️ **Se vedi `soil_sensor`, `crop_advisor`, `farmer_agent`… hai avviato l'esempio sbagliato.**
> Sono gli agenti di `examples/agriculture.pl`, il **default** del `docker-compose.yml`. Significa
> che `AGENT_FILE` non è stato letto. Vedi §9 Troubleshooting.

---

## 5. Fermare il sistema

```sh
docker compose down
```

Questo ferma **e rimuove** i container (DALI2 + Redis) e la rete.

> ⚠️ `Ctrl-C` sulla console interrompe l'attach, ma il `docker-compose.yml` ha
> `restart: unless-stopped`: i container **possono ripartire da soli**. Per fermare davvero usa
> sempre `docker compose down`.

Verifica:

```sh
docker ps        # non deve restare nulla di dali2-*
```

---

## 6. Il ciclo di lavoro tipico

```
1. Modifichi templates/<agente>.pl            (l'unica cosa che si scrive)
2. python generate.py                          (rigenera il file degli agenti)
3. docker compose down                         (ferma la run precedente)
4. AGENT_FILE=... docker compose up            (riparte con le modifiche)
5. Osservi la dashboard :8080 o i log
6. python scripts/compare_metrics.py <log>     (misuri)
```

Per cambiare **dimensione del sistema** (reparti, pazienti) non si tocca il codice: si modificano
`config/reparti` / `config/pazienti` e si rigenera.

---

## 7. Monitorare cosa succede

### 7.1 La dashboard web (`:8080`)

Vista d'insieme: agenti attivi, log unificato in tempo reale con filtro per agente, invio
manuale di messaggi, ispezione dei belief di un agente.

### 7.2 I log del container

```sh
docker compose logs -f              # segue il flusso
docker compose logs > run.log       # salva su file per l'analisi
```

Le righe che segnalano gli eventi importanti:

| Riga nel log | Significato |
|---|---|
| `p2 has a high hr: 195` / `p2 has a low SpO2: 86` | il sensore ha rilevato un valore fuori soglia |
| `====== New urgency from: surgery by patient: p2 ======` | il ward ha aperto l'urgenza |
| `[OK] RRT regularly assigned to patient: p2` | personale interno sufficiente → nessun aiuto esterno |
| `[WARN] Insufficient HR: [need(Nurses,2),...]` | ⚠️ **il caso interessante**: parte la richiesta esterna |
| `====== Request for HR for patient: p2 from ward: ward_surgery ======` | il coordinatore ha ricevuto la richiesta |
| `[CFP] call for proposals per il paziente p2` | il coordinatore apre la gara (broadcast a tutti i reparti) |
| `[BID] ward_icu offre capacita' residua 4 per paziente p2` | un reparto fa un'offerta |
| `[REFUSE] ward_X non puo' prestare per il paziente p2` | un reparto **rifiuta esplicitamente** |
| `[AWARD] ward_cardiology vince la gara per il paziente p2` | aggiudicazione all'offerta migliore |
| `===== HR lended by Ward: ward_cardiology to ward_surgery =====` | il vincitore presta il personale |
| `=== taking_charge_emergency START === patient: p2` | emergenza presa in carico (il sensore smette di allarmare) |
| `[TICK] Patient p2 remaining: 5` | countdown della durata dell'emergenza |
| `[END EMERGENCY] Releasing RRT for patient p2` | emergenza chiusa, RRT rilasciato |
| `===== HR restitution to Ward ward_cardiology from ward_surgery =====` | personale prestato restituito |
| `after restore [Nurses-4,Doctors-2,Resuscitators-2]` | il prestatore ha riavuto il personale (**invariante OR-S1**) |

### 7.3 Le metriche (lo strumento di verifica principale)

```sh
python scripts/compare_metrics.py baseline_dali2.log
python scripts/compare_metrics.py baseline_dali2.log nuovo_run.log   # confronto affiancato
```

Calcola latenza (interna vs con prestito), conservazione delle risorse, cicli di prestito
completati, pazienti appesi in `waiting_hr` (deve essere **0**) e mix delle emergenze.

`baseline_dali2.log` è la run di riferimento (14.5 minuti, configurazione standard);
sta **fuori** da `examples/` proprio per non essere toccata dalle rigenerazioni.

### 7.4 Cosa deve mostrare una run sana

1. il ciclo completo: `New urgency` → `RRT regularly assigned` → `taking_charge_emergency` → `[END EMERGENCY]`
2. quando serve un prestito: `Insufficient HR` → `Request for HR` → `HR lended` → `HR restitution` → `after restore`
3. **invariante critica**: ogni reparto torna alla propria équipe di partenza dopo ogni
   restituzione (`cardiology` → 4/2/2, `surgery` → 2/1/1). Se non torna, c'è una perdita di risorse.
4. **nessun paziente** resta appeso in `waiting_hr` a fine run

---

## 8. Provocare gli scenari interessanti

Con la configurazione di default `cardiology` **non chiederà quasi mai aiuto**:

| Reparto | Équipe (N/D/R) | Pazienti | Ruolo tipico nella gara |
|---|---|---|---|
| `cardiology` | **4 / 2 / 2** | p1, p3 | offerente |
| `surgery` | **2 / 1 / 1** | p2, p5 | richiedente |
| `icu` | **4 / 2 / 2** | p4 | offerente |
| `pediatrics` | **2 / 1 / 1** | p6, p7 | richiedente |

I reparti capienti (4/2/2) sono i tipici offerenti; quelli con l'organico esatto per un solo RRT
(2/1/1) diventano richiedenti appena hanno due emergenze insieme. Con due richiedenti indipendenti
si osservano anche **gare concorrenti** su pazienti diversi.

### Forzare il prestito

```prolog
% config/reparti
reparto(surgery, [2, 1, 0]).   % zero rianimatori -> ogni emergenza richiede aiuto esterno
```

### Forzare il rifiuto e la gara deserta

Un reparto sotto il RRT non può prestare: alla gara risponde con un **rifiuto esplicito**.

```prolog
% config/reparti — porta TUTTI i potenziali prestatori sotto il RRT 2/1/1
reparto(cardiology, [1, 1, 1]).
reparto(icu,        [1, 1, 1]).
```

Nel log comparirà `[REFUSE] <reparto> non puo' prestare per il paziente pX` (**OR-L2**: la risposta
è esplicita, non un silenzio). Se **nessun** reparto offre, la gara si chiude deserta
(`[CFP CLOSED] nessuna offerta`) e parte il backoff (`timeout_tick`), che dopo qualche tick
**riapre la gara** — senza mai lasciare il paziente appeso.

### Aggiungere pazienti o reparti

Basta **una riga** nel file di configurazione, poi `python generate.py`:

```prolog
% config/reparti
reparto(icu, [3, 2, 1]).

% config/pazienti
patient(p7, icu).
```

> Il generatore si occupa di tutto: nessun file di istanza da creare, nessuno schema di naming
> da rispettare a mano. È il vantaggio principale dell'architettura a template.

**Ricorda di ripristinare la configurazione standard** dopo un test mirato, e di rigenerare.

---

## 9. Troubleshooting

| Sintomo | Causa | Soluzione |
|---|---|---|
| Partono `soil_sensor`, `crop_advisor`, `farmer_agent` | `AGENT_FILE` non letto → è partito il default `examples/agriculture.pl` | `docker compose down`, poi riavvia impostando `AGENT_FILE` **nello stesso comando**; aggiungi `--force-recreate` se un container vecchio è tornato su per la policy `restart: unless-stopped` |
| `failed to connect to the docker API ... daemon is running?` | Docker Desktop non è avviato | avvia Docker Desktop e attendi che il daemon risponda (`docker info`) |
| Un agente non compare o resta muto | errore di sintassi nel suo blocco | guarda il log viewer della dashboard: un agente con errore **non parte** |
| `ignoring unrecognized term` nel log | una clausola helper è stata scritta **nuda** invece che come `helper(...)` | avvolgi l'helper (e la sua ricorsione) in `helper(...)` — vedi `docs/ANATOMIA.md §0` |
| `Unknown helper: ...` | l'helper è invocato ma non definito per **quell'agente** | gli helper sono per-agente: definiscili nel blocco dell'agente che li usa |
| Le modifiche non hanno effetto | hai modificato `examples/emergency_hospital.pl` invece dei template | il file è **generato**: modifica `templates/` e rilancia `python generate.py` |
| `[generate.py] atteso 1 marcatore '%%===BODY===' ... trovati 0/2` | template senza marcatore o con marcatore duplicato | ogni template deve avere **esattamente una** riga `%%===BODY===` |
| `[generate.py] paziente pX: reparto 'Y' assente in reparti` | `pazienti` riferisce un reparto non dichiarato | aggiungi il reparto in `reparti` o correggi il paziente |
| Allarmi duplicati a raffica nel log | un agente pubblica due messaggi ravvicinati allo stesso destinatario | è un fenomeno del layer di trasporto; il ward fa dedup (`\+ believes(urgency(...))`) e la correttezza non è compromessa |

---

## 10. File da NON versionare

```
__pycache__/
*.pyc
```

`examples/emergency_hospital.pl` è **generato**, ma ha senso versionarlo comunque: rende il repo
immediatamente eseguibile senza dover lanciare il generatore. `baseline_dali2.log` va tenuto: è
il riferimento contro cui si misurano le fasi successive.
