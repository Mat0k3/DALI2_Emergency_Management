# Multi-Agent System for Emergency Handling and Human-Resource Dispatching in a Smart Hospital

A multi-agent system built on **[DALI2](DALI2_FRAMEWORK.md)** (SWI-Prolog + Redis) that simulates
emergency dispatching in a hospital. Bedside sensors detect out-of-range vital signs; each ward builds a **Rapid Rescue
Team (RRT)** from its own staff, and when the internal staff is not enough a hospital-wide
coordinator brokers the **loan of personnel between wards**, to be returned once the emergency is
over.

> **System goal (GAIA):** minimize the latency between the onset of an emergency and its being
> taken in charge, without ever leaving a ward below its minimum operational staff.

The whole multi-agent system is **generated** from two configuration files and five templates:
adding a ward or a patient is one line plus one command.

---

## Documentation map

| Document | Content |
|---|---|
| **`README.md`** (this file) | Project overview, GAIA design (Roles, Event/Action tables, Acquaintance model), diagrams, configuration, design notes |
| **`docs/GAIA.md`** | Full GAIA v2 analysis: Environmental model, **Organizational Rules**, **Interactions model** (protocol definitions), Agent model, Services model, model→code traceability |
| **`docs/ANATOMIA.md`** | What the code does, step by step — file by file, agent by agent |
| **`docs/USO.md`** | Generate / start / stop / monitor / troubleshoot |
| **`DALI2_FRAMEWORK.md`** | The **DALI2 framework** this project runs on (not part of this project) |
| **`RULES.md`** | DALI2 language reference (framework documentation) |

---

## 1. What the system does

Five agent **types** cooperate; the running system is generated from the configuration:

| Agent type | Role(s) played | Cardinality | Generated instances (default config) |
|---|---|---|---|
| `values_simulator` | VitalSignGenerator | 1 | `values_simulator` |
| `health_sensor` | HealthMonitor | 1 per patient | `health_sensor_surgery_p5`, `health_sensor_surgery_p2`, `health_sensor_cardiology_p1` |
| `ward` | **RRTManager + HRLender** | 1 per ward | `ward_cardiology`, `ward_surgery` |
| `hr_coordinator` | HRBroker | 1 (singleton) | `hr_coordinator` |
| `logger` | EventRecorder | 1 (singleton) | `logger` |

The `ward` agent deliberately plays **two roles in tension**: as **RRTManager** it wants resources
for its own patients, as **HRLender** it protects those same resources when asked to lend them.
Documented in `docs/GAIA.md §3`.

### Emergency detection

The `values_simulator` streams random vital signs; each `health_sensor` compares them against two
thresholds and raises one of **two** emergency types:

| Vital sign | Generated range | Threshold in code | Emergency type |
|---|---|---|---|
| Heart rate | 60 – 200 | `HR ≥ 180` | `high_hr` |
| O₂ saturation | 84 – 93 | `SpO₂ < 89` | `low_o2` |

> A sensor keeps re-alarming (at-least-once) until the ward answers with
> `taking_charge_emergency`, and resumes monitoring only after `emergency_handled`. This
> de-duplication is the ward's responsibility (`\+ believes(urgency(_,_,P))`).

### End-to-end life cycle of an emergency

```mermaid
flowchart TD
    SIM[values_simulator] -->|new_hr / new_oo| SEN[health_sensor]
    SEN -->|"value beyond threshold<br/>alarm(Type, Ward, Patient)"| W[ward]
    W --> URG["def_urgency<br/>emergency registered"]
    URG --> CHK{"assign_rrt<br/>enough internal staff?"}
    CHK -->|yes| LOAD["load_rrt<br/>RRT deducted from the equipe"]
    CHK -->|no| WAIT["waiting_hr<br/>human_resource_request"]
    WAIT --> CO[hr_coordinator]
    CO --> ASK{"asks the other wards,<br/>one at a time"}
    ASK -->|"a ward cannot"| REF["human_resource_refuse<br/>coordinator advances immediately"]
    REF --> ASK
    ASK -->|"a ward can lend"| LEND["human_resource_lending<br/>human_resource_reply"]
    LEND --> LOAD
    LOAD --> TAKE["taking_charge_emergency<br/>the sensor stops alarming"]
    TAKE --> TIM[timer]
    TIM --> END[end_emergency]
    END --> BOR{"borrowed staff<br/>was used?"}
    BOR -->|yes| RES["human_resource_restitution<br/>human_resource_restore_ward"]
    BOR -->|no| FIN["equipe restored<br/>invariant OR-S1"]
    RES --> FIN
```

---

## 2. GAIA design

### 2.1 Roles

| Role | Main responsibility |
|---|---|
| **HealthMonitor** (`health_sensor`) | Detect out-of-range vital signs and alarm the ward; suppress duplicate alarms while taken in charge. |
| **RRTManager** (`ward`) | Build the Rapid Rescue Team for the ward's own patients; obtain external staff via the broker when the internal staff is insufficient. |
| **HRLender** (`ward`) | Evaluate loan requests from other wards and, when compatible with its own operations, lend staff and get it back at closure. |
| **HRBroker** (`hr_coordinator`) | Mediate every inter-ward loan; wards never talk to each other directly. |
| **EventRecorder** (`logger`) | Record every relevant event. |

Full role schemas (permissions, liveness, safety responsibilities) in `docs/GAIA.md §6`.

### 2.2 Event Table

#### health_sensor
| Event | Type | Source |
|---|---|---|
| `new_hr(Patient, Value)` / `new_oo(Patient, Value)` | external | values_simulator |
| `taking_charge_emergency` | external | ward |
| `emergency_handled` | external | ward |

> Ward, patient and thresholds are injected as beliefs by the generator: the sensor has no
> configuration phase of its own.

#### ward
| Event | Type | Source |
|---|---|---|
| `alarm(Type, Ward, Patient)` | external | health_sensor |
| `human_resource_request(Nurses,N,Doctors,D,Resuscitators,R,Rec_Ward,Patient)` | external | hr_coordinator |
| `human_resource_reply(N,D,R,Receiver_Ward,Sender_Ward,Patient)` | external | hr_coordinator |
| `human_resource_restore_ward(N,D,R)` | external | hr_coordinator |
| `shutdown` | external | — |
| `assign_rrt`, `taking_charge_emergency`, `tick` | internal | ward |

#### hr_coordinator
| Event | Type | Source |
|---|---|---|
| `human_resource_request(Nurses,N,Doctors,D,Resuscitators,R,From,Patient)` | external | ward |
| `human_resource_lending(Patient,Receiver_Ward,Sender_Ward)` | external | ward |
| `human_resource_refuse(Rec_Ward,Patient,Send_Ward)` | external | ward |
| `human_resource_restitution(N,D,R,Patient,Receiver_Ward,Sender_Ward)` | external | ward |
| `stop_send_req(Ward,Patient)` | external | ward |
| `send_req_to_wards`, `sending_tick`, `timeout_tick` | internal | hr_coordinator |

#### values_simulator
| Event | Type | Source |
|---|---|---|
| `send_random_hr`, `send_random_oo` | internal | values_simulator |

#### logger
| Event | Type | Source |
|---|---|---|
| `log_event(Type, Source, Data)` | external | ward, hr_coordinator |

### 2.3 Action Table

#### ward
| Action / Rule | Description |
|---|---|
| `def_urgencyA(TP,WR,PT)` | Register a new open emergency (`urgency/3`) |
| `assign_rrtI` | Build the RRT; if internal staff is insufficient, request external HR |
| `helper(checkRRT(RRT,Equipe,Needy))` | Compute the staff deficit for the RRT |
| `helper(load_rrt(...))` | Subtract the RRT from the available équipe |
| `helper(add_external_equipe(List))` | Add borrowed staff to the équipe |
| `taking_charge_emergencyI` | Notify the sensor and start the emergency timer |
| `tickI` | Decrement the emergency timer; trigger closure at zero |
| `end_emergencyA(Patient)` | Release the RRT, notify sensor/logger, restitute borrowed staff if any |
| `human_resource_requestE` | As lender: lend if possible, **otherwise reply with an explicit refuse** |

#### hr_coordinator
| Action / Rule | Description |
|---|---|
| `helper(send_req(Requests,From,Patient))` | Start forwarding a request to the wards |
| `send_req_to_wardsI` | Forward the request to one ward at a time |
| `human_resource_refuseE` | On refuse: cancel that ward's pending timer and advance immediately (no timeout wait) |
| `human_resource_lendingE` | On lending: **remove the served entry** from `hr_requests` and forward the reply |
| `human_resource_restitutionE` | Forward the restitution to the lender, cleaning only that `(ward,patient)` entry |
| `stop_send_reqE(Ward,Patient)` | Cancel the pending request for that specific `(ward,patient)` |

### 2.4 Acquaintance Model

```
values_simulator --> health_sensor <--> ward --> hr_coordinator --> ward
                                         |             |             |
                                         +-------------+-------------+--> logger
```

There is **no `ward → ward` edge**: all inter-ward communication is mediated by the broker
(decoupling, at the cost of latency). Details in `docs/GAIA.md §7.3`.

### 2.5 Organizational Rules (summary)

Full table with status in `docs/GAIA.md §4`.

| ID | Rule | Status |
|---|---|---|
| **OR-S1** | Staff conservation: every ward returns to its full équipe after each restitution | ✅ verified on the log |
| **OR-S2** | Guaranteed restitution of borrowed staff by emergency closure | ✅ |
| **OR-S3** | At most one RRT per patient | ✅ |
| **OR-S4** | Lender keeps a minimum safety reserve | ❌ not implemented (extension E3) |
| **OR-S5** | Non-starvation: a waiting patient is not overtaken | ❌ open (extension E1) |
| **OR-L1** | Coverage: every emergency is eventually taken in charge | ⚠️ probabilistic |
| **OR-L2** | Every loan request ends in a loan **or an explicit refuse** | ✅ verified at runtime |
| **OR-L3** | Observability: every relevant transition is logged | ✅ |
| **OR-L4** | Latency minimization | ⚠️ measured externally (`scripts/compare_metrics.py`) |

### 2.6 Interaction protocols

`MonitorVitals`, `EmergencyAlarm`, `TakeInCharge`, `EmergencyClosure`, `HRRequest`, `HRProposal`,
`HRLending`, **`HRRefuse`**, `HRRestitution`, `CancelRequest`, `LogEvent`. Each is fully specified
(purpose / initiator / responder / inputs / outputs / processing) in `docs/GAIA.md §5`.

> **`HRProposal` is sequential**: the broker asks the wards one at a time (3-tick window each).
> On a refuse it advances immediately instead of waiting for the timeout. This is the main latency
> source and the target of the proposed **Contract Net** extension (E2).

---

## 3. Diagrams

```mermaid
classDiagram
    class health_sensor {
        +believes my_ward
        +believes my_patient
        +believes alarm_to
        +believes trashold_hr = 180
        +believes trashold_o = 89
        +believes patient_taken_in_charge
        +new_hrE(Patient, HR)
        +new_ooE(Patient, OO)
        +taking_charge_emergencyE()
        +emergency_handledE()
    }

    class ward {
        +believes my_ward
        +believes my_name
        +believes ward_equipe
        +believes rrt_format
        +believes urgency
        +believes rrt_assigned
        +believes waiting_hr
        +believes external_hr_request
        +believes emergency_timer
        +believes to_restore
        +believes lended_hr
        +alarmE(TP, WR, PT)
        +def_urgencyA(TP, WR, PT)
        +assign_rrtI()
        +taking_charge_emergencyI()
        +tickI()
        +end_emergencyA(Patient)
        +human_resource_requestE(...)
        +human_resource_replyE(...)
        +human_resource_restore_wardE(N, D, R)
        +helper checkRRT() load_rrt() map_diff() map_sum()
    }

    class hr_coordinator {
        +believes known_wards
        +believes hr_requests
        +believes to_send
        +believes pending_req_timer
        +believes emergency_timer
        +believes sended_req
        +human_resource_requestE(...)
        +send_req_to_wardsI()
        +sending_tickI()
        +timeout_tickI()
        +human_resource_lendingE(Patient, Receiver, Sender)
        +human_resource_refuseE(Rec_Ward, Patient, Send_Ward)
        +human_resource_restitutionE(...)
        +stop_send_reqE(Receiver_Ward, Patient)
        +helper send_req() select_needy() get_value()
    }

    class values_simulator {
        +believes sim_hr_target
        +believes sim_oo_target
        +send_random_hrI()
        +send_random_ooI()
        +helper random_hr(HR)
        +helper random_oo(OO)
    }

    class logger {
        +log_eventE(Type, Source, Data)
    }

    class Message {
        <<enumeration>>
        alarm(Type, Ward, Patient)
        new_hr(Patient, HR)
        new_oo(Patient, OO)
        human_resource_request(Role1, N, Role2, D, Role3, R, From, Patient)
        human_resource_reply(N, D, R, Receiver, Sender, Patient)
        human_resource_lending(Patient, Receiver, Sender)
        human_resource_refuse(Rec_Ward, Patient, Send_Ward)
        human_resource_restitution(N, D, R, Patient, Receiver, Sender)
        human_resource_restore_ward(N, D, R)
        stop_send_req(Ward, Patient)
        taking_charge_emergency
        emergency_handled
        log_event(Type, Source, Data)
    }

    class DataRecord {
        <<record>>
        reparto(Name, StaffList)
        patient(Name, Ward)
    }

    class generate_py {
        <<generator>>
        +parse_config()
        +expand(template, placeholders)
        +emergency_hospital.pl
    }

    health_sensor --> Message : sends/receives
    hr_coordinator --> Message : sends/receives
    logger --> Message : receives
    values_simulator --> Message : sends
    ward --> Message : sends/receives

    generate_py --> DataRecord : reads reparti + pazienti
    generate_py --> ward : generates 1 per ward
    generate_py --> health_sensor : generates 1 per patient
    generate_py --> hr_coordinator : injects known_wards
    generate_py --> values_simulator : injects targets
```

```mermaid
sequenceDiagram
    autonumber
    participant health_sensor
    participant ward
    participant wardLender
    participant hr_coordinator
    participant logger

    %% Detection
    health_sensor->>ward: alarm(Type, Ward, Patient)
    ward->>logger: log_event(def_urgency, W, [...])

    %% Resource assessment
    alt insufficient internal staff
        ward->>hr_coordinator: human_resource_request(N,D,R, Me, Patient)
        hr_coordinator->>logger: log_event(human_resource_request, ...)
        loop one ward at a time
            hr_coordinator-->>wardLender: human_resource_request(N,D,R, From, Patient)
            alt lender can help
                wardLender-->>hr_coordinator: human_resource_lending(Patient, Rec_Ward, Send_Ward)
                Note right of hr_coordinator: entry removed from hr_requests AT LENDING
                hr_coordinator-->>ward: human_resource_reply(N,D,R, Receiver, Sender, Patient)
            else lender cannot help
                wardLender-->>hr_coordinator: human_resource_refuse(Rec_Ward, Patient, Send_Ward)
                Note right of hr_coordinator: cancel pending timer, advance immediately
            end
        end
    end

    %% Local response
    ward->>ward: assign_rrt / load_rrt
    ward->>health_sensor: taking_charge_emergency
    Note right of health_sensor: stops repeated alarms
    ward->>logger: log_event(taking_charge_emergency, ...)

    %% Resolution
    ward->>hr_coordinator: stop_send_req(My_name, Patient)
    ward->>health_sensor: emergency_handled
    ward->>logger: log_event(emergency_handled, ...)

    alt borrowed staff was used
        ward->>hr_coordinator: human_resource_restitution(N,D,R,Patient,Receiver,Sender)
        hr_coordinator-->>wardLender: human_resource_restore_ward(N,D,R)
        wardLender->>logger: log_event(human_resource_restore_ward, ...)
    end
```

---

## 4. Configuration and the generator

The system dimension is defined by **two files**, read by the **generator** (not by the agents):

- **`config/reparti`** — `reparto(Ward, [Nurses, Doctors, Resuscitators]).`
  ```prolog
  reparto(cardiology, [4, 2, 2]).
  reparto(surgery,    [2, 1, 1]).
  ```
- **`config/pazienti`** — `patient(Patient, Ward).`
  ```prolog
  patient(p5, surgery).
  patient(p2, surgery).
  patient(p1, cardiology).
  ```

The RRT is fixed at `['Nurses'-2, 'Doctors'-1, 'Resuscitators'-1]` for every emergency.

### Templates → generator → single file

```
config/reparti  ---+
config/pazienti ---+---> generate.py ---> examples/emergency_hospital.pl
templates/*.pl  ---+                      (all 8 agents in one file)
```

| Template | Placeholders |
|---|---|
| `templates/ward.template.pl` | `{{AGENT_NAME}}`, `{{WARD}}`, `{{EQUIPE}}` |
| `templates/health_sensor.template.pl` | `{{AGENT_NAME}}`, `{{WARD}}`, `{{PATIENT}}` |
| `templates/hr_coordinator.block.pl` | `{{WARDS}}` |
| `templates/values_simulator.template.pl` | `{{TARGETS}}` |
| `templates/logger.block.pl` | — (fixed block) |

**Adding a ward or a patient is one line plus one command** — no instance files, no runtime name
parsing. `generate.py` contains **no DALI logic**: it only parses, substitutes and concatenates, and
is deterministic (same input → byte-identical output). To change agent behaviour you edit the
**template**, never the generated file.

---

## 5. Running the system

```sh
# generate the agents file
python generate.py

# PowerShell
$env:AGENT_FILE="examples/emergency_hospital.pl"; docker compose up --build
# bash
AGENT_FILE=examples/emergency_hospital.pl docker compose up --build
```

Web UI: <http://localhost:8080> — dashboard, log viewer, message sender, agent inspector.
Stop with `docker compose down`. Full details in `docs/USO.md`.

---

## 6. Design notes and known limitations

**State is held as beliefs.** Because `assert_belief` appends without deduplicating, every belief
that represents a **single mutable structure** (`ward_equipe`, `external_hr_request`, `lended_hr`,
`hr_requests`) is always written as `retract_belief` immediately followed by `assert_belief`.
Skipping the retract would leave two beliefs, and `believes/1` would return the stale one — a
silent corruption. Set-like beliefs (`urgency/3`, `emergency_timer/2`, `to_send/3`) are exempt:
multiple instances are intended there.

**Helpers must be wrapped.** Pure utility predicates are declared as `helper(Head) :- Body` and
invoked as `helper(...)`, recursion included: bare Prolog clauses are not picked up by the loader.

### Known limitations

- **Internal events fire once per cycle.** The engine resolves each internal event's guard to its
  first solution, so RRT allocation and timer decrements are **serial** under concurrent
  emergencies in the same ward (timers advance round-robin). No leak, freeze or starvation: it is
  a throughput limit, not a correctness one. Discussed in `docs/GAIA.md §10`.
- **The logger is minimal**: it records events but does not produce a formatted, human-readable
  diary file.
- **Log timestamps have 1-second granularity**, so internal latency sits at the resolution floor
  and improvements there would not be measurable with this instrument.

## 7. Verification and metrics

The system is asynchronous and non-deterministic: verification is **observational on the log**.

```sh
python scripts/compare_metrics.py baseline_dali2.log                  # one log
python scripts/compare_metrics.py baseline_dali2.log new_run.log      # side-by-side
```

Reference run — `baseline_dali2.log`, 12.4 minutes, default configuration:

```
  emergencies opened / closed  67 / 67
  (a) latency INTERNAL         0.0s mean  (n=64)     [at the 1s resolution floor]
  (a) latency with LOAN        3.0s mean  (n=3)
  (c) completed loan cycles    3  (lended=3, restit=3)
  (b) conservation OR-S1       OK
  (d) stuck in waiting_hr      0
  (e) emergency mix            high_hr=22 (31%)  low_o2=48 (69%)
```

> Loan cases complete in **~3 s**, thanks to the 1-second cycle and the explicit refuse that
> avoids timeout waits. With only two wards, sequential forwarding costs little: demonstrating the
> value of the proposed Contract Net extension requires 4+ wards, where sequential forwarding
> degrades linearly and a broadcast does not.

---

## 8. Installation

No local SWI-Prolog or Redis installation is needed — Docker Compose starts everything.

```sh
git clone <YOUR_NEW_REPO_URL>
cd <repo>

python generate.py
AGENT_FILE=examples/emergency_hospital.pl docker compose up --build
```

Requirements: **Docker Desktop** and **Python 3.8+** (for the generator and the metrics script).
See the framework's [`DALI2_FRAMEWORK.md`](DALI2_FRAMEWORK.md) for running DALI2 without Docker.

---

## 9. Credits

- **DALI2** — the multi-agent framework this project runs on (SWI-Prolog + Redis). See
  [`DALI2_FRAMEWORK.md`](DALI2_FRAMEWORK.md) and [`RULES.md`](RULES.md).
- **DALI** — the original meta-interpreter on SICStus Prolog,
  [AAAI-DISIM-UnivAQ/DALI](https://github.com/AAAI-DISIM-UnivAQ/DALI).
- The hospital emergency-dispatch scenario and the agent logic build on an existing DALI
  implementation: [MattiaLupinetti02/DALI_emergency_dispatcher](https://github.com/MattiaLupinetti02/DALI_emergency_dispatcher).
- Methodology: M. Wooldridge, N. R. Jennings, D. Kinny, *The Gaia Methodology for Agent-Oriented
  Analysis and Design* (2000); F. Zambonelli, N. R. Jennings, M. Wooldridge, *Developing Multiagent
  Systems: The Gaia Methodology* (2003).
