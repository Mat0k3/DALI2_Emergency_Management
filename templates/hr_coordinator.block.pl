%% ============================================================
%% HR_COORDINATOR - blocco singleton
%% ============================================================
%% Broker delle risorse umane. Media ogni prestito di personale fra reparti
%% tramite il Contract Net Protocol (FIPA):
%%
%%   1. broadcast(propose(lend(...)))       call for proposals a tutti i reparti
%%   2. propose(bid(Paziente,Ward,Costo))   offerta di un reparto disponibile
%%      refuse(lend(Paziente,Ward))         rifiuto di un reparto non disponibile
%%   3. accept_proposal(vincitore, ...)     aggiudicazione all'offerta migliore
%%      reject_proposal(perdenti, ...)      scarto delle altre offerte
%%
%% I reparti non comunicano mai direttamente fra loro.
%%
%% PLACEHOLDER:
%%   {{WARDS}} -> lista dei nomi-agente dei reparti, es. [ward_cardiology, ward_surgery]
%%
%% hr_requests/1 e' una struttura singola mutabile: ogni assert_belief va
%% preceduto dal retract_belief corrispondente.
%% ============================================================
%%===BODY===
:- agent(hr_coordinator, [cycle(1)]).

%% --- configurazione iniettata + stato iniziale ---
believes(known_wards({{WARDS}})).
believes(hr_requests([])).

%% ---------------- FILTRO DI COMUNICAZIONE (coda a priorita') ----------------
%% Le richieste di soccorso hanno precedenza sulle offerte, che a loro volta
%% precedono restituzioni e amministrazione.
told(_, human_resource_request(_,_,_,_,_,_,_,_), 100).
told(_, human_resource_lending(_,_,_), 90).
told(_, propose(_), 80).
told(_, agree(_), 85).
told(_, refuse(_), 80).
told(_, human_resource_restitution(_,_,_,_,_,_), 70).
told(_, stop_send_req(_,_), 60).
told(_, shutdown, 10).

%% ---------------- EVENTI ESTERNI (E) ----------------

shutdownE :>
    log("Shutting down agent...", []),
    halt.

%% Un reparto chiede aiuto -> registra e apre la gara (Contract Net, fase 1)
human_resource_requestE(Nurses,N,Doctors,D,Resuscitators,R, From, Patient) :>
    log("====== Request for HR for patient: ~w from ward: ~w ======", [Patient, From]),
    List = ['Nurses'-N,'Doctors'-D,'Resuscitators'-R],
    believes(hr_requests(Old)),
    \+ member(From-[Patient-_Vals], Old),
    helper(select_needy(List, Result)),
    append(Old, [From-[Patient-Result]], Requests),
    retract_belief(hr_requests(_)),
    assert_belief(hr_requests(Requests)),
    do(open_cfp(Patient, From, N, D, R)),
    send(logger, inform(log_event(human_resource_request, hr_coordinator, [N,D,R,From,Patient]))).

%% Offerta di un reparto disponibile (primitiva FIPA propose -> on_proposal)
on_proposal(bid(Patient, Ward, Cost)) :-
    believes(cfp_open(Patient, _, _)),
    retract_belief(bid(Patient, Ward, _)),
    assert_belief(bid(Patient, Ward, Cost)),
    log("[BID] ~w offre capacita' residua ~w per paziente ~w", [Ward, Cost, Patient]).

%% Rifiuto esplicito di un reparto (primitiva FIPA refuse)
refuseE(lend(Patient, Ward)) :>
    log("[REFUSE] ~w non puo' prestare per il paziente ~w", [Ward, Patient]),
    send(logger, inform(log_event(human_resource_refuse, hr_coordinator, [Ward, Patient]))).

%% Il vincitore conferma di aver scalato il personale -> inoltra al richiedente
human_resource_lendingE(Patient, Receiver_Ward, Sender_Ward) :>
    retract_belief(awaiting_lending(Patient, _, _)),
    retract_belief(emergency_timer(Receiver_Ward,Patient,_)),
    believes(hr_requests(Requests)),
    member(Receiver_Ward-Value, Requests),
    member(Patient-Requested_equipe, Value),
    %% --- rimuove l'entry servita AL PRESTITO ---
    select(Patient-Requested_equipe, Value, Inner_remainder),
    (   Inner_remainder == []
    ->  select(Receiver_Ward-Value, Requests, New_global)
    ;   select(Receiver_Ward-Value, Requests, Temp_global),
        append(Temp_global, [Receiver_Ward-Inner_remainder], New_global)
    ),
    retract_belief(hr_requests(Requests)),
    assert_belief(hr_requests(New_global)),
    log("===== HR lended by Ward: ~w to ~w =====", [Sender_Ward, Receiver_Ward]),
    helper(get_value('Nurses',Requested_equipe,0,N)),
    helper(get_value('Doctors',Requested_equipe,0,D)),
    helper(get_value('Resuscitators',Requested_equipe,0,R)),
    send(Receiver_Ward, human_resource_reply(N,D,R,Receiver_Ward,Sender_Ward,Patient)),
    %% il reply puo' andare perso: si attende un ack, altrimenti si rinvia
    retract_belief(awaiting_reply(Patient,_,_,_,_,_,_,_)),
    assert_belief(awaiting_reply(Patient,Receiver_Ward,Sender_Ward,N,D,R,5,3)),
    send(logger, inform(log_event(human_resource_lending, hr_coordinator, [N,D,R,Receiver_Ward,Sender_Ward,Patient]))).

%% Ack del richiedente: il personale e' arrivato (primitiva FIPA agree)
agreeE(hr_received(Patient)) :>
    retract_belief(awaiting_reply(Patient,_,_,_,_,_,_,_)),
    log("[ACK] il personale per il paziente ~w e' stato ricevuto", [Patient]).

human_resource_restitutionE(N,D,R,Patient,Receiver_Ward,Sender_Ward) :>
    log("===== HR restitution to Ward ~w from ~w =====", [Sender_Ward, Receiver_Ward]),
    believes(hr_requests(Req)),
    %% --- rimuove l'entry a livello GLOBALE, non l'InnerMap ---
    (   ( member(Receiver_Ward-Ward_receiver_map, Req),
          select(Patient-_List, Ward_receiver_map, Inner_remainder) )
    ->  (   Inner_remainder == []
        ->  select(Receiver_Ward-Ward_receiver_map, Req, New_global)
        ;   select(Receiver_Ward-Ward_receiver_map, Req, Temp_global),
            append(Temp_global, [Receiver_Ward-Inner_remainder], New_global)
        ),
        retract_belief(hr_requests(Req)),
        assert_belief(hr_requests(New_global)),
        log("====== NEW HR REQUESTS: ~w ======", [New_global])
    ;   log("[restitution] no pending entry for ~w patient ~w", [Receiver_Ward, Patient])
    ),
    log("====== RELEASED: N ~w D ~w R ~w", [N,D,R]),
    retract_belief(sended_req(Receiver_Ward,Patient)),
    send(Sender_Ward, human_resource_restore_ward(N,D,R)),
    send(logger, inform(log_event(human_resource_restitution, hr_coordinator, [N,D,R,Patient,Receiver_Ward,Sender_Ward]))).

stop_send_reqE(Receiver_Ward, Patient) :>
    believes(hr_requests(Req)),
    (   believes(sended_req(Receiver_Ward, Patient))
    ->  log("HR request for ~w patient ~w still in flight - not releasing", [Receiver_Ward, Patient])
    ;   (   ( member(Receiver_Ward-Ward_receiver_map, Req),
              select(Patient-_List, Ward_receiver_map, Inner_remainder) )
        ->  (   Inner_remainder == []
            ->  select(Receiver_Ward-Ward_receiver_map, Req, New_global)
            ;   select(Receiver_Ward-Ward_receiver_map, Req, Temp_global),
                append(Temp_global, [Receiver_Ward-Inner_remainder], New_global)
            ),
            retract_belief(hr_requests(Req)),
            assert_belief(hr_requests(New_global)),
            retract_belief(cfp_open(Patient,_,_)),
            retract_belief(bid(Patient,_,_)),
            retract_belief(awaiting_lending(Patient,_,_)),
            retract_belief(awaiting_reply(Patient,_,_,_,_,_,_,_)),
            retract_belief(emergency_timer(Receiver_Ward,Patient,_)),
            log("HR request for ~w patient ~w released", [Receiver_Ward, Patient])
        ;   log("No pending HR request for ~w patient ~w to release", [Receiver_Ward, Patient])
        )
    ).

%% ---------------- AZIONI (A) ----------------

%% Apre la gara: azzera lo stato precedente e lancia il call for proposals
open_cfpA(Patient, ReqWard, N, D, R) :-
    retract_belief(cfp_open(Patient, _, _)),
    retract_belief(bid(Patient, _, _)),
    assert_belief(cfp_open(Patient, ReqWard, 3)),
    broadcast(propose(lend(Patient, ReqWard, N, D, R))),
    log("[CFP] call for proposals per il paziente ~w (richiesto da ~w): ~w/~w/~w",
        [Patient, ReqWard, N, D, R]).

%% ---------------- EVENTI INTERNI (I) ----------------
%% Testa senza argomenti; guardia in testa al corpo.

%% Scadenza della gara: valuta le offerte e aggiudica (Contract Net, fase 3)
cfp_deadlineI :>
    believes(cfp_open(Patient, ReqWard, T)),
    ground(Patient), ground(T),
    (   T > 1
    ->  T1 is T - 1,
        retract_belief(cfp_open(Patient, ReqWard, T)),
        assert_belief(cfp_open(Patient, ReqWard, T1))
    ;   retract_belief(cfp_open(Patient, ReqWard, T)),
        believes(hr_requests(Requests)),
        member(ReqWard-Values, Requests),
        member(Patient-Req, Values),
        helper(get_value('Nurses',Req,0,N)),
        helper(get_value('Doctors',Req,0,D)),
        helper(get_value('Resuscitators',Req,0,R)),
        findall(C-W, believes(bid(Patient, W, C)), Bids),
        (   Bids == []
        ->  log("[CFP CLOSED] nessuna offerta per il paziente ~w -> backoff", [Patient]),
            retract_belief(emergency_timer(ReqWard,Patient,_)),
            assert_belief(emergency_timer(ReqWard,Patient,10))
        ;   sort(0, @>=, Bids, [BestCost-Winner | _]),
            log("[AWARD] ~w vince la gara per il paziente ~w (capacita' residua ~w)",
                [Winner, Patient, BestCost]),
            accept_proposal(Winner, lend(Patient, ReqWard, N, D, R)),
            findall(W2, believes(bid(Patient, W2, _)), Bidders),
            helper(reject_losers(Bidders, Winner, lend(Patient, ReqWard, N, D, R))),
            retract_belief(bid(Patient, _, _)),
            retract_belief(awaiting_lending(Patient, _, _)),
            assert_belief(awaiting_lending(Patient, ReqWard, 5)),
            send(logger, inform(log_event(award, hr_coordinator, [Winner, Patient, BestCost])))
        )
    ).
internal_event(cfp_deadline, 0, forever, true, forever).

%% Sicurezza: se il vincitore non conferma il prestito, si ritenta
award_timeoutI :>
    believes(awaiting_lending(Patient, ReqWard, T)),
    ground(Patient), ground(T),
    (   T > 1
    ->  T1 is T - 1,
        retract_belief(awaiting_lending(Patient, ReqWard, T)),
        assert_belief(awaiting_lending(Patient, ReqWard, T1))
    ;   retract_belief(awaiting_lending(Patient, ReqWard, T)),
        log("[AWARD TIMEOUT] il vincitore non ha confermato per ~w -> backoff", [Patient]),
        retract_belief(emergency_timer(ReqWard,Patient,_)),
        assert_belief(emergency_timer(ReqWard,Patient,5))
    ).
internal_event(award_timeout, 0, forever, true, forever).

%% Consegna del reply: se il richiedente non conferma, si rinvia; esaurito il
%% budget di tentativi si restituisce il personale al prestatore (niente risorse perse)
reply_timeoutI :>
    believes(awaiting_reply(Patient,ReqWard,Sender,N,D,R,T,Retries)),
    ground(Patient), ground(T),
    (   T > 1
    ->  T1 is T - 1,
        retract_belief(awaiting_reply(Patient,ReqWard,Sender,N,D,R,T,Retries)),
        assert_belief(awaiting_reply(Patient,ReqWard,Sender,N,D,R,T1,Retries))
    ;   retract_belief(awaiting_reply(Patient,ReqWard,Sender,N,D,R,T,Retries)),
        (   Retries > 0
        ->  R1 is Retries - 1,
            log("[REPLY TIMEOUT] ~w non ha confermato per ~w: rinvio (tentativi ~w)",
                [ReqWard, Patient, R1]),
            send(ReqWard, human_resource_reply(N,D,R,ReqWard,Sender,Patient)),
            assert_belief(awaiting_reply(Patient,ReqWard,Sender,N,D,R,5,R1))
        ;   log("[REPLY GIVE UP] ~w non risponde per ~w: restituisco il personale a ~w",
                [ReqWard, Patient, Sender]),
            send(Sender, human_resource_restore_ward(N,D,R)),
            send(logger, inform(log_event(reply_giveup, hr_coordinator, [ReqWard,Patient,Sender])))
        )
    ).
internal_event(reply_timeout, 0, forever, true, forever).

%% Backoff: allo scadere, riapre la gara per la richiesta ancora pendente
timeout_tickI :>
    believes(emergency_timer(From,Patient,T)),
    believes(hr_requests(Requests)),
    member(From-Value, Requests),
    member(Patient-Req, Value),
    (   T > 1
    ->  T1 is T - 1,
        retract_belief(emergency_timer(From,Patient,_)),
        assert_belief(emergency_timer(From,Patient,T1))
    ;   retract_belief(emergency_timer(From,Patient,_)),
        log("[RETRY] riapertura della gara per il paziente ~w", [Patient]),
        helper(get_value('Nurses',Req,0,N)),
        helper(get_value('Doctors',Req,0,D)),
        helper(get_value('Resuscitators',Req,0,R)),
        do(open_cfp(Patient, From, N, D, R))
    ).
internal_event(timeout_tick, 0, forever, true, forever).

%% ---------------- HELPER ----------------

helper(select_needy(List, Result)) :-
    findall(Key-Value, (member(Key-Value, List), Value > 0), Result).

helper(get_value(Chiave, ListaCoppie, Default, Valore)) :-
    ( member(Chiave-Valore, ListaCoppie) -> true ; Valore = Default ).

%% Invia reject_proposal a tutti gli offerenti tranne il vincitore
helper(reject_losers([], _, _)).
helper(reject_losers([W | Ws], Winner, Action)) :-
    ( W == Winner -> true ; reject_proposal(W, Action) ),
    helper(reject_losers(Ws, Winner, Action)).
