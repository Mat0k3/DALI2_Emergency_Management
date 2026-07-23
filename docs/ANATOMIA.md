# Anatomia del progetto — cosa fa il codice, passo passo

Spiegazione di **ogni file e di ogni pezzo di logica**: cosa fa, perché è scritto così, e come si
incastra con il resto.

> Documento gemello di `docs/GAIA.md` (che spiega il **perché** in termini di analisi e design)
> e di `docs/USO.md` (che spiega **come si esegue**).

---

## 0. Prima di tutto: come funziona DALI2

Senza questo, il codice degli agenti è illeggibile.

DALI2 è un framework multi-agente su **SWI-Prolog**: gli agenti sono processi separati che
comunicano via Redis, e il linguaggio riconosce **suffissi convenzionali** sui nomi dei predicati.

| Suffisso | Nome | Significato |
|---|---|---|
| `eventoE(Args) :> Corpo.` | **External Event** | reagisce a un messaggio ricevuto. `alarmE(T,W,P)` scatta all'arrivo di `alarm(T,W,P)`: la `E` si stacca nel match. |
| `eventoI :> Corpo.` + `internal_event/5` | **Internal Event** | il meccanismo **proattivo**: il motore esegue il corpo a ogni ciclo (o ogni N secondi). |
| `azioneA(Args) :- Corpo.` | **Action** | azione dell'agente, invocata con `do(azione(Args))`; registrata nella memoria passata come `did(...)`. |
| `helper(Head) :- Corpo.` | **Helper** | predicato di utilità, invocato con `helper(...)`. |

**Invio di un messaggio:** `send(Destinatario, Contenuto)` → nel ricevente scatta `ContenutoE`.
**Log:** `log("formato ~w", [Args])`.

### Tre cose da sapere prima di scrivere un agente

**1. La guardia di un evento interno sta in testa al corpo.**
L'handler è **senza argomenti**; le variabili si legano nella prima parte del corpo, che funge da
guardia: se fallisce, la reazione non scatta. La configurazione temporale sta in `internal_event/5`.

```prolog
assign_rrtI :>
    believes(urgency(Type, Ward, Patient)),      % <- guardia: se fallisce, non scatta
    \+ believes(rrt_assigned(Patient)),
    \+ believes(waiting_hr(Patient)),
    ...corpo...
internal_event(assign_rrt, 0, forever, true, forever).
```

`internal_event(Evento, Periodo, Ripetizione, CondIniziale, CondArresto)` — `Periodo` 0 = ogni
ciclo, `N` = ogni N secondi.

**2. Lo stato sono *belief*, e c'è una regola vincolante sulla scrittura.**

```prolog
assert_belief(ward_equipe(E))     % aggiunge
retract_belief(ward_equipe(_))    % rimuove
believes(ward_equipe(E))          % interroga
```

> ⚠️ `assert_belief` **accoda e non deduplica**; `retract_belief` si comporta come `retractall`.
> Per ogni belief che rappresenta **una singola struttura mutabile** (`ward_equipe/1`,
> `external_hr_request/1`, `lended_hr/1`, `hr_requests/1`), ogni `assert_belief` **deve** essere
> preceduto dal `retract_belief` corrispondente. Saltarlo lascia due belief: `believes/1`
> restituisce il **primo (stale)** → corruzione silenziosa. Non vale per i belief-*insieme*
> (`urgency/3`, `emergency_timer/2`, `to_send/3`), dove più istanze sono volute.

**3. Gli helper vanno avvolti in `helper(...)`.**
Una clausola Prolog nuda (`checkRRT(...) :- ...`) **non viene caricata** dal loader: finisce in un
catch-all che la ignora (`ignoring unrecognized term`), e i fatti-caso-base vengono mal-registrati
come belief. La forma corretta è:

```prolog
helper(checkRRT(RRT, Equipe, Needy)) :- helper(checkRRT(RRT, Equipe, [], Needy)).
helper(checkRRT([], _, Acc, Acc)) :- !.
helper(checkRRT([K-F | T], Equipe, Acc, Needy)) :- ... , helper(checkRRT(T, Equipe, NewAcc, Needy)).
```

**Anche la ricorsione va avvolta.** L'invocazione dai corpi è `helper(checkRRT(...))`.

---

## 1. Mappa del repository

```
.
│
├── FRAMEWORK DALI2 (dipendenza — non si modifica)
│   ├── src/                     motore: loader.pl, engine.pl, agent_process.pl,
│   │                            redis_comm.pl, communication.pl, blackboard.pl, ai_oracle.pl
│   ├── web/                     interfaccia web (dashboard, log viewer, inspector)
│   ├── RULES.md                 riferimento sintattico completo di DALI2
│   ├── DALI2_FRAMEWORK.md, EXAMPLES.md   documentazione del framework
│   ├── Dockerfile, docker-compose.yml
│   └── examples/agriculture.pl, emergency.pl, showcase.pl, ...   esempi del framework
│
├── QUESTO PROGETTO
│   ├── templates/               ← IL CODICE DEGLI AGENTI (l'unica cosa che si scrive)
│   │   ├── ward.template.pl
│   │   ├── health_sensor.template.pl
│   │   ├── hr_coordinator.block.pl
│   │   ├── values_simulator.template.pl
│   │   └── logger.block.pl
│   ├── config/reparti           ← reparti e dotazione organica
│   ├── config/pazienti          ← pazienti e reparto di degenza
│   ├── generate.py              ← espande i template nel file finale
│   ├── examples/emergency_hospital.pl   ← GENERATO (non modificare a mano)
│   ├── scripts/compare_metrics.py       ← metriche osservative sui log
│   ├── baseline_dali2.log       ← run di riferimento
│   ├── README.md                ← copertina (design GAIA, configurazione, metriche)
│   ├── docs/GAIA.md             ← analisi e design GAIA
│   ├── docs/ANATOMIA.md         ← questo file
│   └── docs/USO.md              ← guida operativa
```

---

## 2. L'architettura: generatore + template

In DALI2 ogni agente è dichiarato singolarmente con `:- agent(nome, [cycle(1)]).`: non esiste il
concetto di "due istanze dello stesso tipo". Senza accorgimenti, la logica di un reparto andrebbe
duplicata a mano per ogni reparto, e quella di un sensore per ogni paziente.

Il generatore risolve il problema: **la logica è scritta una volta sola nel template**, e cambiano
solo le righe `believes(...)` iniettate.

```
config/reparti  ─┐
config/pazienti ─┼─►  generate.py  ──►  examples/emergency_hospital.pl
templates/*.pl  ─┘                       (tutti gli agenti, un solo file)
```

Conseguenza pratica: **aggiungere un reparto = una riga in `config/reparti` + rilancio del
generatore**. Nessun file di istanza da creare, nessuno schema di naming da rispettare a mano.

### Il marcatore `%%===BODY===`

Ogni template ha una testata di documentazione seguita dalla riga `%%===BODY===`. Il generatore
emette **solo ciò che sta sotto**. Il marcatore è riconosciuto come **riga intera** (match esatto)
e deve comparire **esattamente una volta**: così un `%%===BODY===` dentro una stringa o un
commento non può mai essere scambiato per delimitatore, e un template malformato fallisce con un
errore esplicito invece di produrre output tagliato male.

### I placeholder

| Template | Placeholder | Espansi in |
|---|---|---|
| `ward.template.pl` | `{{AGENT_NAME}}`, `{{WARD}}`, `{{EQUIPE}}` | `ward_cardiology`, `cardiology`, `['Nurses'-4,'Doctors'-2,'Resuscitators'-2]` |
| `health_sensor.template.pl` | `{{AGENT_NAME}}`, `{{WARD}}`, `{{PATIENT}}` | `health_sensor_cardiology_p1`, `cardiology`, `p1` |
| `hr_coordinator.block.pl` | `{{WARDS}}` | `[ward_cardiology, ward_surgery]` |
| `values_simulator.template.pl` | `{{TARGETS}}` | i `believes(sim_hr_target(...))` / `sim_oo_target(...)` per ogni paziente |
| `logger.block.pl` | — | blocco fisso |

### Le due identità di un ward

Il sistema distingue esplicitamente due cose che è facile confondere:

```prolog
believes(my_ward(cardiology)).          % attributo SEMANTICO — log, futura logica di triage
believes(my_name(ward_cardiology)).     % identità di ROUTING — mittente/destinatario nei messaggi
```

`known_wards` del coordinatore contiene **nomi-agente** (`[ward_cardiology, ward_surgery]`), non
nomi-reparto: è una lista di destinatari. Questo evita di dover costruire nomi con manipolazione
di stringhe per passare dall'attributo semantico al destinatario.

---

## 3. Gli agenti, uno per uno

Con la configurazione di default il sistema ha **14 agenti**: 4 ward, 7 sensori, il coordinatore,
il simulatore, il logger.

### 3.1 `ward.template.pl` — il reparto, il cuore del sistema

L'agente più complesso. Gioca **due ruoli in tensione**: chi **chiede** aiuto (RRTManager) e chi
lo **presta** (HRLender).

**Stato (belief):**

| Belief | Contenuto | Tipo |
|---|---|---|
| `ward_equipe/1` | personale disponibile: `['Nurses'-4,'Doctors'-2,'Resuscitators'-2]` | struttura singola mutabile |
| `rrt_format/1` | costante: `['Nurses'-2,'Doctors'-1,'Resuscitators'-1]` | costante |
| `urgency/3` | emergenze aperte: `urgency(Tipo, Reparto, Paziente)` | insieme |
| `rrt_assigned/1` | pazienti con team assegnato | insieme |
| `waiting_hr/1` | pazienti **in attesa** di personale esterno | insieme |
| `external_hr_request/1` | lista delle richieste esterne in corso | struttura singola mutabile |
| `emergency_timer/2` | countdown della durata dell'emergenza | insieme (per paziente) |
| `to_restore/6` | personale esterno da restituire | insieme |
| `lended_hr/1` | reparti a cui si è prestato personale | struttura singola mutabile |

**Flusso principale:**

```
alarmE(Tipo, Reparto, Paziente)              ← dal health_sensor
  └─ \+ believes(urgency(_,_,P))             dedup: una sola urgenza per paziente
     do(def_urgency(...))                    registra l'urgenza
     send(logger, log_event(def_urgency,...))

assign_rrtI                                  ← INTERNO (guardia: urgenza senza RRT né attesa)
  ├─ helper(checkRRT(...))                   il personale basta?
  ├─ SÌ  → helper(load_rrt(...))             scala il personale
  │        assert_belief(rrt_assigned(P))    Result = 1
  └─ NO  → assert_belief(waiting_hr(P))      Result = 0
           send(hr_coordinator, human_resource_request(...))

taking_charge_emergencyI                     ← INTERNO (guardia: RRT assegnato, nessun timer)
  ├─ helper(make_healthsensor_name(P, S))    ricava health_sensor_<ward>_<paziente>
  ├─ send(S, taking_charge_emergency)        il sensore smette di allarmare
  └─ helper(random_time(T))                  timer casuale 0..9 tick

tickI                                        ← INTERNO: decrementa il timer
  └─ a 0 → do(end_emergency(P))

end_emergencyA(Paziente)                     ← AZIONE
  ├─ rilascio RRT: ramo ESTERNO (c'era personale in prestito) o INTERNO
  │     helper(map_diff/map_sum)             aritmetica su mappe chiave-valore
  ├─ retract_belief(urgency(_,_,P))          retract totale (non fallisce mai)
  ├─ send(hr_coordinator, stop_send_req(...))
  ├─ send(Sensore, emergency_handled)        il sensore riprende a monitorare
  └─ se to_restore(...) → send(hr_coordinator, human_resource_restitution(...))
```

**Il lato "prestatore"** (stesso agente, ruolo diverso):

| Evento | Cosa fa |
|---|---|
| `on_proposal(lend(...))` | arriva il *call for proposals*: se `checkRRT` dice che le risorse ci sono, offre con `propose(bid(Paziente, Me, CapacitaResidua))`; altrimenti risponde con la primitiva FIPA `refuse(...)`. **Non impegna nulla in fase di offerta** |
| `accept_proposalE(lend(...))` | gara vinta: **ora** ri-verifica, scala il personale e conferma con `human_resource_lending` |
| `reject_proposalE(lend(...))` | gara persa: nessuna risorsa era impegnata, non serve fare nulla |
| `human_resource_replyE/6` | arriva il personale prestato: `add_external_equipe`, esce da `waiting_hr`, assegna il RRT, registra `to_restore` |
| `human_resource_restore_wardE/3` | il personale prestato torna a casa: `map_sum` nell'équipe |

**Helper (tutti in forma `helper/1`):** `checkRRT/3,4` (deficit), `load_rrt/3` (sottrae il RRT),
`map_diff/3`, `map_sum/3` (aritmetica su mappe), `get_value/4`, `select_needy/2`, `kv_to_need/2`,
`random_time/1`, `add_external_equipe/1`, `make_healthsensor_name/2`.

### 3.2 `health_sensor.template.pl` — il rilevatore

Un'istanza per paziente. Reparto, paziente, soglie e ward-agent destinatario arrivano come belief
iniettati: il sensore non ha una fase di configurazione propria.

| Belief / Evento | Cosa fa |
|---|---|
| `trashold_hr(180)`, `trashold_o(89)` | le due soglie |
| `alarm_to(ward_<reparto>)` | a chi mandare l'allarme (routing) |
| `patient_taken_in_charge(0/1)` | flag anti-inondazione |
| `new_hrE(P, HR)` | se `HR >= 180` **e** non preso in carico → `send(WardAgent, alarm(high_hr, W, P))` |
| `new_ooE(P, OO)` | se `SpO2 < 89` **e** non preso in carico → `send(WardAgent, alarm(low_o2, W, P))` |
| `taking_charge_emergencyE` | il ward ha preso in carico → `patient_taken_in_charge(1)` → **smette di allarmare** |
| `emergency_handledE` | emergenza chiusa → `patient_taken_in_charge(0)` → riprende il monitoraggio |

Gli allarmi sono **at-least-once**: il sensore continua ad allarmare finché non arriva
`taking_charge_emergency`. La de-duplicazione è responsabilità del ward (`\+ believes(urgency(...))`).

### 3.3 `hr_coordinator.block.pl` — il broker ospedaliero

Singleton. Non ha personale proprio: **media ogni prestito fra reparti** tramite il **Contract
Net Protocol** (FIPA). I reparti non si conoscono fra loro.

```
1. broadcast(propose(lend(...)))      call for proposals a TUTTI i reparti, un solo round
2. propose(bid(Paziente,Ward,Costo))  offerta di chi può cedere         refuse(lend(Paziente,Ward))        rifiuto di chi non può          } risposta obbligatoria
3. accept_proposal(vincitore, ...)    aggiudicazione alla migliore offerta
   reject_proposal(perdenti, ...)     scarto delle altre
```

**Il punto di correttezza**: un reparto **non scala il personale quando offre**, solo quando
riceve `accept_proposal`. Altrimenti più offerenti si impegnerebbero contemporaneamente sulle
stesse risorse. Il vincitore ri-verifica la disponibilità prima di scalare, e se nel frattempo lo
stato è cambiato risponde `refuse` invece di fallire in silenzio.

**La funzione di costo** è la **capacità residua** del reparto dopo l'ipotetico prestito (somma
del personale che gli resterebbe). Vince l'offerta più alta: il reparto meno impattato.

**Struttura dati centrale:**

```prolog
believes(hr_requests([ ward_surgery-[p2-['Nurses'-2,'Doctors'-1]], ... ])).
```

Una lista di `Ward-[Paziente-Deficit, ...]`, con `Ward` = **nome-agente**. È un **belief a
struttura singola mutabile**, con **4 soli siti di scrittura** (`requestE`, `lendingE`,
`restitutionE`, `stop_send_reqE`), tutti con `retract_belief` immediatamente prima di
`assert_belief`.

| Evento | Cosa fa |
|---|---|
| `human_resource_requestE/8` | registra la richiesta in `hr_requests`, poi `do(open_cfp(...))` |
| `open_cfpA/5` | **AZIONE**: azzera lo stato della gara precedente e lancia il `broadcast(propose(lend(...)))` |
| `on_proposal(bid(...))` | raccoglie l'offerta di un reparto (belief `bid/3`) |
| `refuseE/1` | rifiuto esplicito di un reparto: registrato, il reparto è fuori dalla gara |
| `cfp_deadlineI` | **INTERNO**: decrementa `cfp_open`; a scadenza ordina le offerte, `accept_proposal` al migliore e `reject_proposal` agli altri. Se non ci sono offerte → backoff |
| `award_timeoutI` | **INTERNO**: se il vincitore non conferma il prestito entro 5 tick, riapre la gara |
| `timeout_tickI` | **INTERNO**: backoff; a scadenza **riapre la gara** per la richiesta ancora pendente |
| `human_resource_lendingE/3` | il vincitore ha confermato → **rimuove l'entry da `hr_requests`**, inoltra `human_resource_reply` al richiedente e attende l'ack |
| `agreeE/1` | ack del richiedente (`agree(hr_received(P))`): il personale è arrivato, ferma il timer di rinvio |
| `reply_timeoutI` | **INTERNO**: se l'ack non arriva, rinvia il reply; esaurititi i tentativi restituisce il personale (niente perdita, niente paziente appeso) |
| `human_resource_restitutionE/6` | il richiedente restituisce → inoltra `human_resource_restore_ward` al prestatore |
| `stop_send_reqE/2` | il reparto non ha più bisogno → annulla la richiesta pendente di **quel** `(ward, paziente)` |

**Filtro di comunicazione.** Il coordinatore dichiara regole `told/3` con **priorità**: le
richieste di soccorso (100) precedono le conferme di prestito (90), poi offerte e rifiuti (80), poi
restituzioni (70) e amministrazione (60). Il motore ordina la coda in ingresso di conseguenza.

**Helper:** `select_needy/2`, `get_value/4`, `reject_losers/3` (invia `reject_proposal` a tutti
gli offerenti tranne il vincitore).

### 3.4 `values_simulator.template.pl` — il generatore di eventi

Singleton. È il "motore" che tiene vivo il sistema: **due eventi interni separati**, uno per
vitale, ciascuno con la propria rotazione e **un solo messaggio per fire**, a periodi sfalsati.

```prolog
send_random_hrI :>  ... send(S, new_hr(P, HR)) ...
internal_event(send_random_hr, 3, forever, true, forever).

send_random_ooI :>  ... send(S, new_oo(P, OO)) ...
internal_event(send_random_oo, 4, forever, true, forever).

helper(random_hr(HR)) :- random(NUM), HR is 60 + integer(NUM * 141).   % 60..200
helper(random_oo(OO)) :- random(NUM), OO is 84 + integer(NUM * 10).    % 84..93
```

**Round-robin**: il primo `sim_hr_target` viene servito e poi riaccodato (`retract_belief` +
`assert_belief`), così la rotazione copre tutti i pazienti. È l'adattamento naturale alla
semantica "un evento interno scatta una volta per ciclo" (vedi §9).

**Nota sulle probabilità** (spiega il mix di emergenze): soglia HR 180 su range 60–200 → ~15% di
valori critici; soglia SpO2 <89 su range 84–93 → ~50%. Il sistema vede quindi molte più
desaturazioni che tachicardie (misurato: 69% `low_o2` / 31% `high_hr`).

### 3.5 `logger.block.pl` — il registro

Singleton passivo, interfaccia unica:

```prolog
informE(log_event(Type, Source, Data)) :>
    log("LOG [~w] from ~w: ~w", [Type, Source, Data]).
```

Gli eventi arrivano tramite la primitiva FIPA `inform`, non come messaggi generici.

> ⚠️ È una versione **minimale**: registra gli eventi nel log unificato del framework, senza
> produrre un diario formattato leggibile. Le metriche si estraggono dai log dei *ward* (vedi
> `scripts/compare_metrics.py`).

---

## 4. File di configurazione

Sono letti dal **generatore**, non dagli agenti.

### `config/reparti`
```prolog
reparto(cardiology, [4, 2, 2]).    % nurses, doctors, resuscitators
reparto(surgery,    [2, 1, 1]).
reparto(icu,        [4, 2, 2]).
reparto(pediatrics, [2, 1, 1]).
```
Da qui il generatore ricava: un blocco ward per riga, l'`{{EQUIPE}}` di ciascuno (convertita in
`['Nurses'-4,'Doctors'-2,'Resuscitators'-2]`) e la lista `{{WARDS}}` del coordinatore.

### `config/pazienti`
```prolog
patient(p1, cardiology).   patient(p3, cardiology).
patient(p2, surgery).      patient(p5, surgery).
patient(p4, icu).
patient(p6, pediatrics).   patient(p7, pediatrics).
```
Da qui: un blocco `health_sensor` per riga e i target del `values_simulator`.

Il generatore **valida** che ogni paziente appartenga a un reparto dichiarato, e fallisce con un
errore esplicito altrimenti.

---

## 5. `generate.py` — il generatore

Non contiene **nessuna logica DALI**: fa solo parsing, sostituzione di placeholder ed
espansione/concatenazione. Se serve cambiare il comportamento di un agente si modifica il
**template**, mai il generatore.

Sequenza:

1. legge `config/reparti` e `config/pazienti` (salta righe vuote e commenti `%`, regex per riga,
   **liste ordinate** → determinismo)
2. valida che ogni paziente abbia un reparto esistente
3. emette l'header "FILE GENERATO — non modificare a mano"
4. un blocco **ward** per riga di `reparti` (ordine del file)
5. un blocco **health_sensor** per riga di `pazienti` (ordine del file)
6. il blocco **hr_coordinator** con `{{WARDS}}` espanso
7. il blocco **values_simulator** con i target di tutti i pazienti
8. il blocco **logger**
9. scrive `examples/emergency_hospital.pl`

**Deterministico**: stesso input → stesso output byte-identico (nessun dizionario influenza
l'ordine di emissione).

---

## 6. `scripts/compare_metrics.py` — le metriche

Il sistema è asincrono e non deterministico: non esistono unit test, la verifica è **osservativa
sul log**. Lo script estrae:

| Metrica | Come |
|---|---|
| (a) latenza `New urgency` → `taken in charge` | accoppia ogni urgenza con la successiva presa in carico dello stesso paziente; separa i casi **interni** da quelli **con prestito** (c'è una richiesta HR per quel paziente nella finestra?) |
| (b) conservazione OR-S1 | baseline per ward **dedotta dal log** (max componente-per-componente); violata se compaiono componenti negative **o** se un ward non torna mai alla baseline |
| (c) cicli di prestito | conta `HR lended` e `HR restitution`; segnala se sono sbilanciati |
| (d) pazienti appesi in `waiting_hr` | mantiene un insieme per ward (add/remove) e guarda cosa resta a fine run — **deve essere 0** |
| (e) mix emergenze | tipo di ogni urgenza creata (`high_hr` / `low_o2`) |

Uso:
```sh
python scripts/compare_metrics.py baseline_dali2.log                  # un solo log
python scripts/compare_metrics.py baseline_dali2.log nuovo_run.log    # confronto affiancato
```

---

## 7. Il ciclo di vita di un'emergenza (end-to-end)

```
values_simulator                      genera new_hr(p2, 195)
        │  send
        ▼
health_sensor_surgery_p2              195 >= 180 → allarme (se non già preso in carico)
        │  alarm(high_hr, surgery, p2)
        ▼
ward_surgery                          alarmE → def_urgency → logger
        │
        ├── checkRRT: équipe sufficiente?
        │
        ├── SÌ ─► load_rrt ─► taking_charge_emergency ─► timer ─► end_emergency
        │
        └── NO ─► waiting_hr(p2)
                  │  human_resource_request(2,1,1, ward_surgery, p2)
                  ▼
           hr_coordinator             broadcast(propose(lend(...))) a TUTTI i reparti (Contract Net)
                  │  propose(lend(p2, ward_surgery, 2,1,1))
                  ▼
           ogni reparto               propose(bid(p2, Me, capacita_residua))  oppure  refuse(lend(...))
                  │  (nessuno scala il personale in fase di offerta)
                  ▼
           hr_coordinator             a scadenza: accept_proposal al migliore, reject_proposal agli altri
                  │  accept_proposal(lend(p2, ward_surgery, 2,1,1))
                  ▼
           ward_cardiology (vincitore) ORA scala l'équipe → human_resource_lending(p2, ...)
                  │  human_resource_lending(p2, ward_surgery, ward_cardiology)
                  ▼
           hr_coordinator             rimuove l'entry da hr_requests (al PRESTITO)
                  │  human_resource_reply(2,1,1, ...)
                  ▼
           ward_surgery               add_external_equipe → agree(hr_received) → RRT assegnato → timer → end_emergency
                  │  human_resource_restitution(...)
                  ▼
           hr_coordinator
                  │  human_resource_restore_ward(2,1,1)
                  ▼
           ward_cardiology            équipe ripristinata a 4/2/2

           (ogni transizione è notificata al logger)
```

---

## 8. Le invarianti che il codice deve rispettare

Non sono raffinatezze: sono i punti in cui un errore produce **corruzione silenziosa**, perché
in Prolog una clausola che fallisce a metà lascia gli effetti già eseguiti e non protesta.

| Invariante | Dove vive | Cosa garantisce |
|---|---|---|
| **retract prima di assert** su belief a struttura singola | `ward_equipe`, `external_hr_request`, `lended_hr` (ward); `hr_requests` (coordinator, 4 siti) | `believes/1` non restituisce mai un valore stale |
| **risposta sempre emessa** dal prestatore | `ward` → `on_proposal(lend(...))`, ramo `else` | ogni reparto risponde al *cfp* con un'offerta o un rifiuto: il broker non attende mai un timeout inutile (**OR-L2**) |
| **nessuna risorsa impegnata in fase di offerta** | `ward` → `on_proposal` vs `accept_proposalE` | più offerenti non possono impegnare le stesse risorse; solo il vincitore scala |
| **`New_global` a livello globale** | `coordinator` → `restitutionE`, `stop_send_reqE` | una restituzione non azzera le richieste pendenti degli altri reparti |
| **entry rimossa al prestito** | `coordinator` → `lendingE` | una richiesta servita non resta fra le pendenti |
| **stato della gara azzerato all'apertura** | `coordinator` → `open_cfpA` | offerte di gare precedenti non inquinano quella nuova |
| **guardia esplicita** su `to_restore` | `ward` → `end_emergencyA` | niente fallimento a metà dopo i `retract` |
| **retract totale** su `urgency(_,_,P)` | `ward` → `end_emergencyA` | la chiusura non dipende da una query che potrebbe fallire |
| **riapertura garantita** | `coordinator` → `award_timeoutI`, `timeout_tickI` | né un'assenza di offerte né un vincitore che non conferma lasciano la richiesta appesa |

---

## 9. Limiti noti

**Eventi interni 1/ciclo → serialità sotto carico concorrente.** Il motore esegue il corpo di ogni
evento interno **una sola volta per ciclo**, fermandosi alla prima soluzione della guardia. Quindi
`assign_rrt` assegna un RRT per ciclo e `tickI` decrementa un timer per ciclo (i timer avanzano
round-robin). Nessun leak, freeze o starvation: è un limite di throughput, non di correttezza.
Discusso in `docs/GAIA.md §10`.

**Logger minimale** (vedi §3.5): gli eventi finiscono nel log unificato, senza un diario formattato.

**Latenza interna al pavimento della risoluzione**: i timestamp del log hanno granularità di 1
secondo, e urgenza → presa in carico avviene entro lo stesso secondo. Miglioramenti sulla latenza
*interna* non sarebbero misurabili con questo strumento.
