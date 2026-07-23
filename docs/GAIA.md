# docs/GAIA.md — Analisi e Design GAIA del sistema

Documento metodologico del sistema: **Environmental Model**, **Organizational Rules**,
**Interactions Model**, **Agent Model** e **Services Model**. Il `README.md` riporta la sintesi
(Roles model, Event/Action table, Acquaintance model); qui c'è l'analisi completa.

Riferimento: M. Wooldridge, N. R. Jennings, D. Kinny, *The Gaia Methodology for Agent-Oriented
Analysis and Design*, Autonomous Agents and Multi-Agent Systems 3(3), 2000; e l'estensione
F. Zambonelli, N. R. Jennings, M. Wooldridge, *Developing Multiagent Systems: The Gaia
Methodology*, TOSEM 12(3), 2003 (da cui provengono *Environmental Model* e *Organizational Rules*).

---

## 0. Nota metodologica preliminare

Le **Organizational Rules** sono un costrutto di **GAIA v2** (Zambonelli et al., 2003), assente
nella GAIA del 2000. Questo documento adotta quindi GAIA v2, la versione oggi standard, che
aggiunge:

| | GAIA 2000 | GAIA v2 (2003) |
|---|---|---|
| **Analisi** | Roles model, Interactions model | + Environmental model, + Organizational rules, + modelli *preliminari* |
| **Design** | Agent model, Services model, Acquaintance model | + Organizational structure |

### Convenzioni notazionali

- **Protocolli**: `NomeProtocollo` (monospace) — interazioni fra ruoli diversi
- *Attività*: *NomeAttività* (corsivo) — computazioni interne al ruolo, senza interazione
- Operatori delle espressioni di **liveness**:
  `x.y` sequenza · `x|y` alternativa · `x*` zero o più · `x+` una o più ·
  `xω` infinite volte · `[x]` opzionale · `x||y` parallelo

---

## 1. Requirements statement

> In un ospedale, i parametri vitali dei pazienti ricoverati sono monitorati in continuo.
> Al superamento di una soglia critica deve essere costituito e inviato al letto del paziente
> un **Rapid Rescue Team (RRT)** composto da personale sanitario del reparto.
> Se il reparto non dispone di personale sufficiente, deve poterlo ottenere **in prestito** da
> un altro reparto, tramite un coordinatore ospedaliero, e restituirlo a emergenza conclusa.
> **Obiettivo di sistema: minimizzare la latenza fra l'insorgere dell'emergenza e la sua presa
> in carico**, senza mai lasciare un reparto privo delle risorse minime.

---

## 2. Environmental Model

GAIA v2 richiede di modellare l'ambiente come un insieme di **risorse astratte**, con i diritti
di accesso concessi ai ruoli (`reads` / `changes`).

| Risorsa | Tipo | Descrizione | Corrispettivo nel sistema |
|---|---|---|---|
| `vital_signs(Patient, Type, Value)` | percezione | flusso continuo di parametri vitali | messaggi `new_hr/2`, `new_oo/2` |
| `ward_registry(Ward, Staff)` | lettura | anagrafica reparti e dotazione organica | `config/reparti` (iniettato come belief) |
| `patient_registry(Patient, Ward)` | lettura | anagrafica pazienti e reparto di degenza | `config/pazienti` (iniettato come belief) |
| `staff_pool(Ward)` | lettura/scrittura | personale **attualmente disponibile** in un reparto | belief `ward_equipe/1` |
| `event_log` | scrittura | registro cronologico degli eventi di sistema | agente `logger` (`log_event/3`) |

**Nota critica.** `staff_pool` è una risorsa **condivisa e consumabile**: è l'unica fonte di
conflitto del sistema. Il prestito fra reparti è, in termini GAIA, una **negoziazione
sull'accesso a una risorsa scarsa**. È da questa osservazione che discendono le organizational
rules della sezione 4.

---

## 3. Preliminary Roles Model — e il raffinamento del ruolo `Ward`

Una corrispondenza uno-a-uno fra ruoli e tipi di agente sarebbe una debolezza metodologica:
**confonderebbe il ruolo con l'agente**.

In GAIA i ruoli si identificano dalle **responsabilità**, non dalle entità software. Applicando
il criterio, l'agente `ward` risulta giocare **due ruoli distinti e in potenziale conflitto**:

| Ruolo | Responsabilità | Prospettiva |
|---|---|---|
| **RRTManager** | garantire che ogni emergenza del *proprio* reparto riceva un RRT nel minor tempo possibile | **richiedente**: vuole risorse |
| **HRLender** | cedere personale ad altri reparti *senza compromettere la propria sicurezza operativa* | **prestatore**: protegge le risorse |

I due ruoli hanno **obiettivi opposti** e competono sulla stessa risorsa (`staff_pool`). Il fatto
che siano incarnati dallo stesso agente è una scelta di *design* (Agent Model), non di *analisi*.
Tenerli separati rende esplicito il trade-off e prepara il terreno a politiche di prestito
sofisticate (costo, utilità, reputazione).

### Elenco dei ruoli

| Ruolo | Agente che lo gioca | Cardinalità |
|---|---|---|
| **VitalSignGenerator** | `values_simulator` | 1 |
| **HealthMonitor** | `health_sensor` | 1 per paziente (*n*) |
| **RRTManager** | `ward` | 1 per reparto (*m*) |
| **HRLender** | `ward` | 1 per reparto (*m*) |
| **HRBroker** | `hr_coordinator` | 1 |
| **EventRecorder** | `logger` | 1 |

---

## 4. Organizational Rules

Le organizational rules sono vincoli **globali**, che nessun singolo ruolo può garantire da solo
e che l'organizzazione nel suo complesso deve rispettare. Si dividono in **safety** (invarianti,
"non deve mai accadere che…") e **liveness** (progresso, "prima o poi deve accadere che…").

### Safety rules

| ID | Regola | Stato attuale |
|---|---|---|
| **OR-S1** | **Conservazione del personale.** La somma del personale su tutti i reparti, incluso quello in prestito e quello impegnato in un RRT, è costante nel tempo. Nessuna risorsa può essere creata o distrutta. | ✅ verificata sul log (l'équipe torna sempre a 4/2/2) — resta **fragile**: un fallimento a metà di `end_emergencyA` la violerebbe in silenzio |
| **OR-S2** | **Restituzione garantita.** Il personale ottenuto in prestito deve essere restituito al reparto prestatore entro la chiusura dell'emergenza per cui era stato richiesto. | ✅ implementata (`to_restore/6` → `human_resource_restitution`) |
| **OR-S3** | **Unicità del RRT.** Un paziente non può avere più di un RRT assegnato contemporaneamente. | ✅ garantita dal blocco `patient_taken_in_charge(1)` nel `HealthMonitor` |
| **OR-S4** | **Autonomia minima del prestatore.** Un reparto non può prestare personale se ciò lo lascerebbe incapace di coprire almeno un RRT per i propri pazienti. | ⚠️ **parziale**. La funzione di costo del Contract Net premia il reparto meno impattato, quindi a parità di offerte vince chi resta più capiente; manca però una **soglia minima** che vieti del tutto il prestito sotto la riserva. Completamento in E3. |
| **OR-S5** | **Non-starvation.** Un paziente in attesa non può essere scavalcato da un paziente arrivato dopo. | ❌ **VIOLATA**. Difetto strutturale, vedi §8. |

### Liveness rules

| ID | Regola | Stato attuale |
|---|---|---|
| **OR-L1** | **Copertura.** Ogni emergenza rilevata viene prima o poi presa in carico. | ⚠️ garantita solo *probabilisticamente*: se nessun reparto ha risorse, `HRBroker` ricomincia il giro all'infinito, senza escalation né fallimento dichiarato |
| **OR-L2** | **Terminazione del prestito.** Ogni richiesta di prestito termina in un prestito o in un rifiuto esplicito. | ✅ **implementata**: nel Contract Net ogni reparto risponde obbligatoriamente al `cfp` con `propose(bid(...))` o `refuse(...)`. Se nessuno offre, il broker arma un backoff e riapre la gara; se il vincitore non conferma, `awaiting_lending` la riapre |
| **OR-L3** | **Osservabilità.** Ogni transizione di stato rilevante è registrata nell'`event_log`. | ✅ implementata |
| **OR-L4** | **Minimizzazione della latenza.** Il tempo fra rilevazione e presa in carico deve tendere al minimo compatibile con le risorse. | ✅ **migliorata**: il Contract Net interpella tutti i reparti in **un solo round** invece che in sequenza, quindi la latenza non cresce col numero di reparti. Misurata esternamente con `scripts/compare_metrics.py` |

> Le regole **OR-S4, OR-S5, OR-L1, OR-L2** sono la giustificazione formale delle estensioni
> proposte in §9: non sono "miglioramenti" opinabili, sono **violazioni documentate di vincoli
> organizzativi** che l'analisi GAIA rende espliciti.

---

## 5. Interactions Model

*(il modello mancante principale)*

Ogni protocollo è descritto con la *protocol definition* GAIA:
**purpose · initiator · responder · inputs · outputs · processing**.

---

### `MonitorVitals`

| | |
|---|---|
| **Purpose** | Trasmettere al monitor del paziente una nuova rilevazione dei parametri vitali |
| **Initiator** | VitalSignGenerator |
| **Responder** | HealthMonitor |
| **Inputs** | `Patient`, `Type ∈ {hr, spo2}`, `Value` |
| **Outputs** | — |
| **Processing** | Il generatore seleziona un paziente dall'anagrafica, produce un valore, e lo instrada al monitor competente ricavandone il nome dalla coppia (reparto, paziente). Nessuna risposta attesa. |

*Implementazione*: `messageA(HealthSensor_W_P, send_message(new_hr(P,HR), Me))` → `new_hrE/2`

---

### `EmergencyAlarm`

| | |
|---|---|
| **Purpose** | Segnalare al reparto che un paziente ha superato una soglia critica e richiede un RRT |
| **Initiator** | HealthMonitor |
| **Responder** | RRTManager |
| **Inputs** | `EmergencyType ∈ {high_hr, low_o2}`, `Ward`, `Patient` |
| **Outputs** | — (l'esito è comunicato con `TakeInCharge`) |
| **Processing** | Il monitor confronta il valore con la soglia (`hr ≥ 180`, `spo2 < 89`). Emette l'allarme **solo se** il paziente non è già preso in carico. Il reparto registra l'urgenza e la notifica all'EventRecorder. L'allarme è **ripetuto** finché non arriva `TakeInCharge`: è quindi *at-least-once*, e la de-duplicazione è responsabilità del reparto. |

*Implementazione*: `critical_hr_out/2` → `alarmE(TP,WR,PT)` → `def_urgencyA`

---

### `TakeInCharge`

| | |
|---|---|
| **Purpose** | Notificare al monitor che l'emergenza è stata presa in carico, sospendendo gli allarmi |
| **Initiator** | RRTManager |
| **Responder** | HealthMonitor |
| **Inputs** | `Patient`, `Ward` |
| **Outputs** | `patient_taken_in_charge = 1` presso il monitor |
| **Processing** | Inviato **dopo** che il RRT è stato effettivamente assegnato. Il monitor smette di allarmare per quel paziente. È il meccanismo che impedisce la valanga di allarmi duplicati. |

---

### `EmergencyClosure`

| | |
|---|---|
| **Purpose** | Dichiarare conclusa l'emergenza, liberare il RRT e riabilitare il monitoraggio |
| **Initiator** | RRTManager |
| **Responder** | HealthMonitor (+ EventRecorder) |
| **Inputs** | `Patient` |
| **Outputs** | `staff_pool` incrementato del RRT; `patient_taken_in_charge = 0` |
| **Processing** | Allo scadere del timer dell'emergenza il reparto rilascia il RRT nell'équipe, notifica il monitor e, **se il RRT includeva personale esterno**, avvia `HRRestitution`. |

---

### `HRRequest`

| | |
|---|---|
| **Purpose** | Richiedere al coordinatore ospedaliero il personale mancante per costituire un RRT |
| **Initiator** | RRTManager |
| **Responder** | HRBroker |
| **Inputs** | `Nurses`, `Doctors`, `Resuscitators` (il **deficit**, non il RRT intero), `RequestingWard`, `Patient` |
| **Outputs** | Richiesta registrata presso il broker |
| **Processing** | Il reparto calcola il deficit (`checkRRT`), pone il paziente in `waiting_hr` e delega. **Il richiedente non conosce gli altri reparti**: la mediazione è totale. |

---

### `CallForProposals` *(Contract Net Protocol, FIPA)*

| | |
|---|---|
| **Purpose** | Individuare, **fra tutti i reparti simultaneamente**, quello che può cedere il personale richiesto con il minor impatto sulla propria operatività |
| **Initiator** | HRBroker |
| **Responder** | HRLender (*broadcast*, tutti i reparti) |
| **Inputs** | `Patient`, `RequestingWard`, `Nurses`, `Doctors`, `Resuscitators` |
| **Outputs** | insieme di offerte (`propose(bid(...))`) e rifiuti (`refuse(...)`); aggiudicazione al migliore |
| **Processing** | Il broker emette `broadcast(propose(lend(Patient, ReqWard, N, D, R)))`: la primitiva FIPA `propose` fa scattare l'handler `on_proposal` in **ogni** reparto. Ciascun reparto valuta con `checkRRT` e risponde **obbligatoriamente**: `propose(bid(Patient, Me, Costo))` se può cedere, `refuse(lend(Patient, Me))` altrimenti. **Nessuna risorsa viene impegnata in fase di offerta.** Alla scadenza (`cfp_open`, 3 tick) il broker ordina le offerte e invia `accept_proposal` al vincitore e `reject_proposal` a tutti gli altri. Solo il vincitore, ricevuto l'`accept_proposal`, ri-verifica la disponibilità e **scala** il personale. |
| **Funzione di costo** | L'offerta è la **capacità residua** del reparto dopo l'ipotetico prestito (somma del personale che gli resterebbe). Vince l'offerta più alta: il reparto meno impattato. È una realizzazione parziale di **OR-S4** (il prestatore che si svuoterebbe di più perde la gara). |
| **Garanzie** | **OR-L2**: ogni reparto risponde sempre, con un'offerta o con un rifiuto esplicito. Se nessuno offre, il broker arma un backoff e riapre la gara. Se il vincitore non conferma entro `awaiting_lending` (5 tick), la gara viene riaperta. |

*Implementazione*: `open_cfpA` → `broadcast(propose(lend(...)))` → `on_proposal(lend(...))` nei ward → `on_proposal(bid(...))` / `refuseE` nel broker → `cfp_deadlineI` → `accept_proposal` / `reject_proposal` → `accept_proposalE` nel vincitore

---

### `HRRefuse`

| | |
|---|---|
| **Purpose** | Comunicare esplicitamente al broker che il reparto **non può** cedere il personale richiesto |
| **Initiator** | HRLender |
| **Responder** | HRBroker |
| **Inputs** | `Patient`, `LendingWard` |
| **Outputs** | il reparto è escluso dalla gara in corso; se nessuno offre, il broker passa al backoff |
| **Processing** | Emesso con la primitiva FIPA `refuse(lend(Patient, Me))` dal ramo `else` della valutazione in `on_proposal`, e anche dal vincitore che, all'`accept_proposal`, non abbia più le risorse (stato cambiato nel frattempo). Realizza **OR-L2**. |

*Implementazione*: `on_proposal(lend(...))` (ramo else) → `refuseE` nel broker → `LogEvent`

---

### `HRLending`

| | |
|---|---|
| **Purpose** | Comunicare la cessione del personale |
| **Initiator** | HRLender |
| **Responder** | HRBroker → (inoltro) → RRTManager |
| **Inputs** | `Nurses`, `Doctors`, `Resuscitators`, `RequestingWard`, `LendingWard`, `Patient` |
| **Outputs** | `staff_pool(LendingWard)` decrementato; `staff_pool(RequestingWard)` incrementato |
| **Processing** | Il prestatore verifica la disponibilità (`checkRRT`), **scala immediatamente** il personale dalla propria équipe e risponde. Il broker cancella i timer pendenti e inoltra `human_resource_reply` al richiedente, che esce da `waiting_hr` e assegna il RRT. Il trasferimento è **a due salti**, sempre mediato. |

---

### `HRRestitution`

| | |
|---|---|
| **Purpose** | Restituire il personale preso in prestito, a emergenza conclusa |
| **Initiator** | RRTManager (ex-richiedente) |
| **Responder** | HRBroker → (inoltro) → HRLender |
| **Inputs** | `Nurses`, `Doctors`, `Resuscitators`, `Patient`, `RequestingWard`, `LendingWard` |
| **Outputs** | `staff_pool(LendingWard)` ripristinato |
| **Processing** | Attivato da `EmergencyClosure` quando esiste un `to_restore/6` per il paziente. Il prestatore reintegra il personale (`map_sum`). Garantisce **OR-S2** e, con essa, **OR-S1**. |

---

### `CancelRequest`

| | |
|---|---|
| **Purpose** | Annullare le richieste pendenti quando il reparto non ha più bisogno di aiuto |
| **Initiator** | RRTManager |
| **Responder** | HRBroker |
| **Inputs** | `Ward`, `Patient` |
| **Outputs** | La richiesta pendente di quel `(Ward, Patient)` rimossa |
| **Processing** | Necessario perché il reparto può risolvere l'emergenza autonomamente (es. si liberano risorse interne) mentre il broker sta ancora cercando un prestatore. `sended_req/2` è indicizzato per `(Ward, Patient)`, e `stop_send_reqE(Ward, Patient)` rimuove **solo** l'entry di quel paziente — nessun rischio di scavalcare una richiesta concorrente dello stesso reparto. |

---

### `LogEvent`

| | |
|---|---|
| **Purpose** | Registrare una transizione di stato rilevante nel registro di sistema |
| **Initiator** | RRTManager, HRLender, HRBroker |
| **Responder** | EventRecorder |
| **Inputs** | tipo di evento + parametri |
| **Outputs** | riga in `event_log` con timestamp |
| **Processing** | Protocollo *fire-and-forget*, nessuna risposta. Realizza **OR-L3**. |

---

## 6. Roles Model (schemi completi dei ruoli raffinati)

Si riportano gli schemi dei due ruoli esito del raffinamento di §3; la sintesi degli altri è nel
`README.md`.

### Role Schema: **RRTManager**

| | |
|---|---|
| **Description** | Gestisce le emergenze dei pazienti del proprio reparto: costituisce il RRT attingendo al personale disponibile e, quando questo non basta, ottiene personale esterno tramite il broker. |
| **Protocols and Activities** | *ReadWardConfig*, *ComputeDeficit*, *AllocateRRT*, *ReleaseRRT*, *StartTimer*, `EmergencyAlarm`, `TakeInCharge`, `EmergencyClosure`, `HRRequest`, `HRRestitution`, `CancelRequest`, `LogEvent` |
| **Permissions** | reads `ward_registry`, `vital_signs` (via alarm) · **changes** `staff_pool(self)` · reads/changes `urgency`, `rrt_assigned`, `waiting_hr`, `emergency_timer`, `to_restore` |
| **Responsibilities — Liveness** | **RRTManager** = *ReadWardConfig* . (**HandleEmergency**)ω<br>**HandleEmergency** = `EmergencyAlarm` . *ComputeDeficit* . (**LocalAlloc** \| **RemoteAlloc**) . `TakeInCharge` . *StartTimer* . `EmergencyClosure` . [`HRRestitution`]<br>**LocalAlloc** = *AllocateRRT*<br>**RemoteAlloc** = `HRRequest` . (`HRRequest`)* . *AllocateRRT* |
| **Responsibilities — Safety** | • `staff_pool(self) ≥ 0` (nessuna allocazione in negativo)<br>• `rrt_assigned(P)` ⟹ ¬`waiting_hr(P)` (mutua esclusione degli stati)<br>• `to_restore(P,…)` ⟹ prima o poi `HRRestitution(P)` **[OR-S2]**<br>• ⚠️ **richiesto, non implementato**: se ∃ `waiting_hr(P)` e si liberano risorse ⟹ servire `P` prima di ogni nuova emergenza **[OR-S5]** |

### Role Schema: **HRLender**

| | |
|---|---|
| **Description** | Valuta le richieste di personale provenienti da altri reparti e, se compatibili con la propria sicurezza operativa, cede il personale richiesto, per riaverlo a emergenza conclusa. |
| **Protocols and Activities** | *EvaluateBid*, *DeductStaff*, *RestoreStaff*, `CallForProposals`, `HRLending`, `HRRefuse`, `HRRestitution`, `LogEvent` |
| **Permissions** | **changes** `staff_pool(self)` · reads `ward_registry` · reads/changes `lended_hr` |
| **Responsibilities — Liveness** | **HRLender** = (`CallForProposals` . *EvaluateBid* . (*Bid* . [`HRLending` . *DeductStaff* . `HRRestitution` . *RestoreStaff*] \| `HRRefuse`))ω |
| **Responsibilities — Safety** | • ⚠️ **richiesto, non implementato**: prestare ⟹ `staff_pool(self)` resta ≥ RRT minimo di riserva **[OR-S4]**<br>• ✅ *EvaluateRequest* produce **sempre** una risposta, accettazione (`HRLending`) o rifiuto esplicito (`HRRefuse`) **[OR-L2]**<br>• il personale ceduto è registrato in `lended_hr` ✅ |

> Le voci "richiesto, non implementato" **non sono opinioni**: sono le safety responsibility che
> discendono dalle organizational rules. Il codice attuale **viola i propri stessi vincoli
> organizzativi**, e l'analisi GAIA lo dimostra formalmente.

---

## 7. Design Models

### 7.1 Agent Model

| Agent Type | Ruoli giocati | Cardinalità | Note |
|---|---|---|---|
| `ValuesSimulator` | VitalSignGenerator | **1** | proxy dell'ambiente, non un agente del dominio |
| `HealthSensor` | HealthMonitor | **n** (1 per paziente) | istanza `HealthSensor_<ward>_<patient>` |
| `Ward` | **RRTManager + HRLender** | **m** (1 per reparto) | ⚠️ **due ruoli in un solo agente**: la scelta è efficiente (stato dell'équipe condiviso, nessuna sincronizzazione) ma **incorpora un conflitto di interessi** che il codice non arbitra mai |
| `HRCoordinator` | HRBroker | **1** | singleton, **single point of failure** |
| `Logger` | EventRecorder | **1** | singleton passivo |

**Organizational structure**: **gerarchia mediata**. Tutte le interazioni inter-reparto passano
dal broker; i reparti **non si conoscono fra loro**. Vantaggio: disaccoppiamento (aggiungere un
reparto non richiede modifiche agli altri). Svantaggio: il broker è un collo di bottiglia e un
punto singolo di guasto, e la mediazione **raddoppia i salti** di ogni messaggio.

### 7.2 Services Model

| Servizio | Ruolo | Inputs | Outputs | Pre-condizione | Post-condizione |
|---|---|---|---|---|---|
| **GenerateVitalSign** | VitalSignGenerator | `patient_registry` | `vital_signs(P,T,V)` | anagrafica pazienti caricata | il monitor di `P` ha ricevuto il valore |
| **DetectCriticalValue** | HealthMonitor | `vital_signs(P,T,V)`, soglie | `alarm(Type,W,P)` | `¬taken_in_charge(P)` ∧ valore oltre soglia | il reparto `W` conosce l'emergenza di `P` |
| **SuspendMonitoring** | HealthMonitor | `TakeInCharge(P)` | — | emergenza di `P` aperta | `taken_in_charge(P) = 1`; nessun ulteriore allarme per `P` |
| **RegisterEmergency** | RRTManager | `alarm(Type,W,P)` | `urgency(Type,W,P)` | `P` è paziente di `W` | l'urgenza è nota e loggata |
| **ComputeDeficit** | RRTManager | `staff_pool(self)`, `rrt_format` | `Deficit` (mappa) | urgenza aperta | `Deficit = ∅` ⟺ le risorse interne bastano |
| **AllocateRRT** | RRTManager | `Deficit = ∅`, `staff_pool` | `rrt_assigned(P)` | `staff_pool ≥ rrt_format` | `staff_pool' = staff_pool − rrt_format`; `rrt_assigned(P)` |
| **RequestExternalStaff** | RRTManager | `Deficit ≠ ∅` | `HRRequest` al broker | urgenza aperta, RRT non assegnabile | `waiting_hr(P)`; il broker ha la richiesta |
| **ReleaseRRT** | RRTManager | `rrt_assigned(P)`, timer scaduto | `staff_pool` incrementato | emergenza conclusa | `staff_pool' = staff_pool + rrt_format`; `¬rrt_assigned(P)` |
| **BrokerRequest** | HRBroker | `HRRequest`, `known_wards` | `CallForProposals` in broadcast | richiesta registrata | **tutti** i reparti sono stati interpellati; gara aperta con deadline |
| **EvaluateBid** | HRLender | `CallForProposals`, `staff_pool(self)` | `propose(bid(Costo))` **oppure** `refuse` | — | ✅ risposta emessa in ogni caso; **nessuna risorsa impegnata** in fase di offerta |
| **AwardContract** | HRBroker | offerte raccolte alla deadline | `accept_proposal` al migliore, `reject_proposal` agli altri | almeno un'offerta | il vincitore è l'unico autorizzato a scalare il personale |
| **DeductStaff** | HRLender | `HRLending` accettato | `staff_pool` decrementato | `staff_pool ≥ richiesta` | `staff_pool' = staff_pool − richiesta`; `lended_hr` aggiornato |
| **RestoreStaff** | HRLender | `HRRestitution` | `staff_pool` ripristinato | esiste un prestito verso quel reparto | `staff_pool' = staff_pool + prestito` **[OR-S1]** |
| **RecordEvent** | EventRecorder | evento + parametri | riga in `event_log` | — | evento persistito con timestamp **[OR-L3]** |

### 7.3 Acquaintance Model

```
ValuesSimulator ──► HealthSensor ◄──► Ward ──► HRCoordinator ──► Ward
                                       │             │             │
                                       └─────────────┴─────────────┴──► Logger
```

Osservazione: **non esiste alcun arco `Ward ──► Ward`**. Tutta la comunicazione inter-reparto è
mediata dal broker. È una scelta consapevole (disaccoppiamento) di cui va però contabilizzato il
costo in latenza.

---

## 8. Evidenza empirica: dove il sistema viola i propri modelli

**Violazione di OR-S5 (non-starvation).** Il servizio `AllocateRRT` è attivato da un evento
interno la cui guardia cerca *una qualsiasi* urgenza senza RRT e senza attesa:

```prolog
assign_rrtI :>
    believes(urgency(Type, Ward, Patient)),
    \+ believes(rrt_assigned(Patient)),
    \+ believes(waiting_hr(Patient)),
    ...
```

La guardia **esclude** i pazienti già in `waiting_hr` invece di **dar loro precedenza**: quando si
liberano risorse (per la chiusura di un'altra emergenza), il paziente servito è quello la cui
urgenza compare per prima fra i belief, non quello che attende da più tempo. Conseguenze:

- un paziente in attesa può essere scavalcato da un'emergenza arrivata dopo (equità);
- si scomoda un altro reparto mentre le risorse si erano appena liberate in casa (efficienza);
- la latenza del paziente scavalcato cresce (**OR-L4**).

Il difetto è **strutturale** e verificabile leggendo la guardia: non esiste alcuna coda dei
pazienti in attesa. È l'oggetto dell'estensione **E1** (§9).

**Latenze misurate** su `baseline_dali2.log` (14.5 min, 4 reparti, 7 pazienti, 132 emergenze):

| Caso | Latenza |
|---|---|
| Risorse interne sufficienti | **~0 s** (al pavimento della risoluzione: timestamp a 1 s) |
| Necessario prestito esterno | **~4 s** (n=12) |

> Con quattro reparti ogni gara raccoglie offerte da **tutti** i potenziali prestatori in un solo
> round (34 offerte su 12 gare) e aggiudica al meno impattato. Il numero di round non cresce col
> numero di reparti: è il vantaggio strutturale del Contract Net sull'inoltro sequenziale.

---

## 9. Estensioni proposte, e il loro fondamento metodologico

Ogni estensione è la **rimozione di una violazione documentata**, non un'aggiunta arbitraria.

### E1 — Coda dei pazienti in attesa con priorità *(risolve OR-S5, migliora OR-L4)*

**Modifica ai modelli:**
- *Roles model*: `RRTManager` acquisisce la safety responsibility «∃`waiting_hr(P)` ∧ risorse
  liberate ⟹ servire `P` prima di ogni nuova urgenza»
- *Services model*: nuovo servizio **SelectNextPatient** (input: `waiting_queue`, `urgency`;
  output: paziente da servire; pre: risorse sufficienti; post: il paziente **con priorità
  massima fra quelli in attesa** riceve il RRT)
- *Environmental model*: nuova risorsa `waiting_queue(Ward)`

**Metrica**: scomparsa dei casi di scavalcamento; riduzione delle `HRRequest` inutili (una
richiesta esterna in meno per ogni caso oggi mal gestito).

### E2 — Contract Net Protocol ✅ *implementata (risolve OR-L2, migliora OR-L4)*

Ha sostituito l'inoltro sequenziale con il protocollo FIPA standard. Vedi `CallForProposals` in §5.

**Nuovo Interactions Model:**

| | `CallForProposals` |
|---|---|
| **Purpose** | Sollecitare **simultaneamente** tutti i reparti a formulare un'offerta di prestito |
| **Initiator** | HRBroker |
| **Responder** | HRLender (*broadcast*, tutti) |
| **Inputs** | deficit, reparto richiedente, paziente, *deadline* |
| **Outputs** | insieme di `Propose(Costo)` e `Refuse` |
| **Processing** | Il broker invia un `cfp` in broadcast. Ogni prestatore valuta e risponde **obbligatoriamente**: `propose(Costo)` se può cedere senza violare OR-S4, altrimenti `refuse`. Alla deadline il broker seleziona l'offerta **a costo minimo** e invia `accept-proposal` al vincitore e `reject-proposal` agli altri. |

**Funzione di costo del prestatore** (aggancio al pacco 13, *self-interested decision making*):
`Costo = f(personale residuo dopo il prestito, numero di pazienti a rischio, prestiti già in corso)`

**Effetti attesi:** (a) latenza → un solo round invece di *k* timeout sequenziali; (b) OR-L2
soddisfatta (risposta sempre emessa); (c) **selezione del prestatore migliore**, non del primo
interpellato.

**Esito misurato**: con **due** reparti la latenza dei casi con prestito non migliora in modo
significativo (era già ~3 s: un solo reparto interpellabile, quindi un solo round anche prima). Il
guadagno strutturale è sul **numero di reparti**: l'inoltro sequenziale cresce linearmente con *m*,
il broadcast no. Verificato a 3 reparti: la gara raccoglie offerte da entrambi i potenziali
prestatori nello stesso round e aggiudica al meno impattato.

### E3 — Riserva di sicurezza *(risolve OR-S4)* — opzionale, costo minimo

`EvaluateLendingRequest` cede solo se `staff_pool − richiesta ≥ rrt_format`, cioè se il reparto
resta in grado di coprire almeno una propria emergenza. Poche righe, ma chiude una safety rule.

---

## 10. Tracciabilità: modelli GAIA → codice

> Questa è l'unica sezione dipendente dal framework: i modelli GAIA (ruoli, protocolli,
> organizational rules) sono indipendenti dall'implementazione; qui si mostra come si realizzano
> nel codice (DALI2 su SWI-Prolog + Redis, **file `.pl` unico generato**).

| Elemento GAIA | Realizzazione DALI2 |
|---|---|
| Ruolo | insieme di clausole sotto una direttiva `:- agent(Nome, [cycle(1)]).`, fino alla successiva `:- agent(...)`, nel file `.pl` unico generato |
| Agente | dichiarazione `:- agent(<nome>, ...)` nel file unico; naming uniforme minuscolo (`ward_<reparto>`, `health_sensor_<reparto>_<paziente>`, `hr_coordinator`, `logger`) |
| Identità di routing | belief `my_name(<nome_agente>)` (es. `ward_cardiology`), usato come identità nei messaggi verso altri agenti — **distinto** dal belief semantico `my_ward(<reparto>)` (es. `cardiology`), riservato a log e futura logica di triage |
| Protocollo | `send(Dest, contenuto)` → `contenutoE(...)` nel destinatario (il suffisso `E` si stacca nel match) |
| Protocollo FIPA | primitive del framework invece di messaggi generici: `propose(A)` (fa scattare `on_proposal(A)` nel ricevente), `refuse(C)`, `accept_proposal(To,A)`, `reject_proposal(To,A)`, `inform(C)`; `broadcast(C)` per la solicitation a tutti |
| Filtro di comunicazione | `told(_, Pattern, Priorita')` — ammette solo i messaggi previsti e li **ordina per priorità** in ingresso (le richieste di soccorso prima delle offerte, le offerte prima delle restituzioni) |
| Attività (interna) | evento interno `eventoI :> Corpo.` con la **guardia in testa al corpo** (via `believes/1`) + configurazione `internal_event(Ev, Period, Repetition, StartCond, StopCond)` |
| Permission (*changes*) | `assert_belief(Fact)` / `retract_belief(Fact)`; query di stato via `believes/1` (ontology-aware) |
| Helper (attività pura) | `helper(Head) :- Body.`, invocato come `helper(...)` nei corpi, con la ricorsione anch'essa avvolta. ⚠️ Le clausole Prolog nude (`foo(...) :- Body.`) **non vengono caricate** dal loader (finiscono nel catch-all *"ignoring unrecognized term"*; i fatti-caso-base sono mal-registrati come belief). La forma `helper/1` è obbligatoria. |
| Risorsa d'ambiente | config iniettata come **belief** dal generatore (`ward_equipe/1`, soglie, `my_ward`, `my_name`) invece che letta da file; `event_log` realizzato dall'agente `logger` via protocollo `log_event/3` (niente più scrittura diretta su `log.txt`) |
| Safety responsibility | Il costrutto `:~ Cond.` (constraint, valutato ogni ciclo) **logga un warning** quando `Cond` è falsa. Le safety rule diventano quindi *osservabili*; ma un warning **non è prevenzione**: il vincolo resta non *imposto*. |

> **Osservazione conclusiva.** Il costrutto `:~ Cond.` rende una safety rule *eseguibile come
> rilevatore di violazioni* (warning a ogni ciclo in cui la condizione è falsa) — p.es. OR-S1
> (conservazione del personale) o l'invariante `staff_pool(self) ≥ 0` diventano constraint
> monitorabili. Resta però la distinzione fra **osservare** e **impedire** una violazione: il
> motore segnala, non blocca. Chiudere davvero il gap richiede logica esplicita (le estensioni di
> §9). È il punto metodologicamente più interessante: GAIA esprime vincoli che il framework fa
> rispettare solo in parte, e la distanza fra modello e implementazione è esattamente dove vivono
> i difetti.


### Tracciabilità del ruolo HRBroker (`hr_coordinator`)

| Elemento | Realizzazione DALI2 |
|---|---|
| Eventi esterni (E) | `human_resource_requestE/8`, `refuseE/1` (FIPA), `human_resource_lendingE/3`, `human_resource_restitutionE/6`, `stop_send_reqE/2`, `shutdownE` |
| Eventi interni (I) | `cfp_deadlineI` (scadenza della gara e aggiudicazione), `award_timeoutI` (il vincitore non conferma), `timeout_tickI` (backoff e riapertura) — tutti con **guardia in testa al corpo** + `internal_event/5` |
| Handler di proposta | `on_proposal(bid(Patient, Ward, Costo))` — raccoglie le offerte della gara |
| Azioni (A) | `open_cfpA/5` — azzera lo stato della gara precedente e lancia il `broadcast(propose(lend(...)))` |
| Helper | `helper(select_needy/2)`, `helper(get_value/4)`, `helper(reject_losers/3)` |
| **`hr_requests/1`** — struttura dati centrale | **Belief a struttura-singola-mutabile**: lista `[Ward-[Paziente-Deficit, ...], ...]`, con `Ward` = **nome-agente**. Letta da tutti gli eventi; **4 soli siti di scrittura**: `requestE`, `lendingE`, `restitutionE`, `stop_send_reqE`. |
| ⚠️ Vincolo retract-prima-di-assert | Su **tutti e 4** i siti: `retract_belief(hr_requests(...))` immediatamente seguito da `assert_belief(hr_requests(...))`. Poiché `assert_belief` è `assertz` (accoda, non deduplica), saltare un retract lascerebbe due belief e `believes/1` restituirebbe lo **stale** → corruzione silenziosa della struttura dati. |
| Anagrafica reparti | `believes(known_wards([ward_<nome>, ...]))` **iniettato dal generatore** (era `wards/1` letto dal file `reparti`). Contiene **nomi-agente** (identità di routing), non nomi-reparto: coerente con `my_name` dei ward, ed evita di dover costruire i destinatari con manipolazione di stringhe. |
| Stato della gara | `cfp_open(Patient, ReqWard, Deadline)`, `bid(Patient, Ward, Costo)`, `awaiting_lending(Patient, ReqWard, Deadline)` — belief-insieme, azzerati all'apertura di ogni nuova gara |
| **OR-L2** (risposta garantita) | **Verificata a runtime**: ogni reparto risponde al `cfp` con `propose(bid(...))` o `refuse(...)`; se nessuno offre il broker passa al backoff, se il vincitore non conferma interviene `award_timeoutI`. Nessuna attesa muta. |

### Limite noto — eventi interni 1/ciclo (serialità sotto carico concorrente)

Il motore esegue il corpo di **ogni evento interno una sola volta per ciclo**, fermandosi alla
prima soluzione della guardia (`agent_process.pl`, `process_single_internal_local/5`). Conseguenze
quando **N emergenze sono concorrenti nello stesso reparto**:

- `assign_rrtI` assegna **un RRT per ciclo** → i pazienti servibili internamente vengono presi a
  rotazione su cicli successivi (il ward è **seriale**, non parallelo, nell'allocazione);
- `tickI` decrementa **un timer per ciclo**; poiché `retract_belief`+`assert_belief` riaccoda il
  fatto, i timer avanzano **round-robin** (ogni paziente ~1 tick ogni N cicli) → durata-emergenza
  dilatata ~N× a parità di emergenze attive.

Nessun leak, freeze o starvation: lo stato è per-paziente corretto e ogni timer arriva comunque a
zero; è un limite di **throughput/latenza**, non di correttezza. Documentato come **limite noto**,
candidato a revisione in una fase successiva (dove il triage rilavora comunque durata e priorità
delle emergenze).
