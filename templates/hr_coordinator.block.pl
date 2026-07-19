%% ============================================================
%% HR_COORDINATOR - blocco singleton
%% ============================================================
%% Broker delle risorse umane: media ogni prestito di personale fra reparti,
%% con inoltro sequenziale (un reparto alla volta), timer di attesa e
%% restituzione. I reparti non comunicano mai direttamente fra loro.
%%
%% PLACEHOLDER:
%%   {{WARDS}} -> lista dei nomi-agente dei reparti, es. [ward_cardiology, ward_surgery]
%%
%% hr_requests/1 e' una struttura singola mutabile: ogni assert_belief va
%% preceduto dal retract_belief corrispondente (4 siti di scrittura).
%% ============================================================
%%===BODY===
:- agent(hr_coordinator, [cycle(1)]).

%% --- configurazione iniettata + stato iniziale ---
believes(known_wards({{WARDS}})).                          % iniettato dal generatore
believes(hr_requests([])).

%% ---------------- EVENTI ESTERNI (E) ----------------

shutdownE :>
    log("Shutting down agent...", []),
    halt.

human_resource_requestE(Nurses,N,Doctors,D,Resuscitators,R, From, Patient) :>
    log("====== Request for HR for patient: ~w from ward: ~w ======", [Patient, From]),
    List = ['Nurses'-N,'Doctors'-D,'Resuscitators'-R],
    believes(hr_requests(Old)),
    \+ member(From-[Patient-_Vals], Old),
    helper(select_needy(List, Result)),
    append(Old, [From-[Patient-Result]], Requests),
    log("Current requests: ~w", [Requests]),
    retract_belief(hr_requests(_)),
    assert_belief(hr_requests(Requests)),
    helper(send_req(Requests, From, Patient)),
    send(logger, log_event(human_resource_request, hr_coordinator, [N,D,R,From,Patient])),
    log("Request timeout started for HR: ~w for patient: ~w from ward: ~w", [List, Patient, From]).

human_resource_lendingE(Patient, Receiver_Ward, Sender_Ward) :>
    retract_belief(emergency_timer(Receiver_Ward,Patient,_)),
    retract_belief(to_send(Patient,Receiver_Ward,_)),
    retract_belief(pending_req_timer(Receiver_Ward,_,Patient,_)),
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
    send(logger, log_event(human_resource_lending, hr_coordinator, [N,D,R,Receiver_Ward,Sender_Ward,Patient])).

human_resource_refuseE(Rec_Ward, Patient, Send_Ward) :>
    log("====== HR refuse from ~w for patient ~w ======", [Send_Ward, Patient]),
    retract_belief(pending_req_timer(Rec_Ward, Send_Ward, Patient, _)),
    believes(hr_requests(Requests)),
    (   ( member(Rec_Ward-Values, Requests), member(Patient-_, Values) )
    ->  (   ( believes(to_send(Patient, Rec_Ward, Rem)), Rem \= [] )
        ->  true
        ;   retract_belief(to_send(Patient,Rec_Ward,_)),
            retract_belief(emergency_timer(Rec_Ward,Patient,_)),
            assert_belief(emergency_timer(Rec_Ward,Patient,3))
        )
    ;   true
    ),
    send(logger, log_event(human_resource_refuse, hr_coordinator, [Rec_Ward,Patient,Send_Ward])).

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
    send(logger, log_event(human_resource_restitution, hr_coordinator, [N,D,R,Patient,Receiver_Ward,Sender_Ward])).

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
            retract_belief(pending_req_timer(Receiver_Ward,_,Patient,_)),
            retract_belief(emergency_timer(Receiver_Ward,Patient,_)),
            retract_belief(to_send(Patient,Receiver_Ward,_)),
            log("HR request for ~w patient ~w released", [Receiver_Ward, Patient])
        ;   log("No pending HR request for ~w patient ~w to release", [Receiver_Ward, Patient])
        )
    ).

%% ---------------- EVENTI INTERNI (I) ----------------
%% Testa senza argomenti; guardia in testa al corpo.

%% send_req_to_wards: inoltro sequenziale. Schema A-D.
send_req_to_wardsI :>
    believes(to_send(Patient, From, Wards)),                     % [A] se assente: corpo fallisce, 0 side-effect
    (   Wards \= []
    ->  %% [B] SUCCESS path: estrai l'ultimo ward e riscrivi to_send (pop)
        last(Wards, WardAgent),
        select(WardAgent, Wards, Temp),
        retract_belief(to_send(Patient,From,Wards)),
        assert_belief(to_send(Patient,From,Temp)),
        \+ believes(pending_req_timer(From,WardAgent,Patient,_)),
        believes(hr_requests(Requests)),
        member(From-Values, Requests),
        member(Patient-Request, Values),
        %% [C] handler: salta se il destinatario e' il richiedente
        ground(Request), ground(From),
        (   WardAgent == From
        ->  true
        ;   helper(get_value('Nurses',Request,0,N)),
            helper(get_value('Doctors',Request,0,D)),
            helper(get_value('Resuscitators',Request,0,R)),
            assert_belief(pending_req_timer(From,WardAgent,Patient,3)),
            send(WardAgent,
                 human_resource_request('Nurses',N,'Doctors',D,'Resuscitators',R, From, Patient))
        )
    ;   %% [D] EMPTY path: nessun altro ward -> backoff, poi fail
        log("No other Ward to send requests", []),
        assert_belief(emergency_timer(From,Patient,10)),
        retract_belief(to_send(Patient,From,_)),
        retract_belief(pending_req_timer(From,_,Patient,_)),
        %% fail intenzionale: replica il fallimento della guardia. I side-effect di
        %% backoff (emergency_timer, clear to_send/pending) DEVONO persistere, ma l'handler NON
        %% deve scattare. NON rimuovere: senza questo fail l'evento verrebbe contato come scattato.
        fail
    ).
internal_event(send_req_to_wards, 0, forever, true, forever).

sending_tickI :>
    believes(hr_requests(Requests)),
    believes(pending_req_timer(From, Dest, Patient, T)),
    log("[sending_tick] Patient ~w remaining: ~w ~w", [Patient, T, From]),
    (   T > 1
    ->  T1 is T - 1,
        retract_belief(pending_req_timer(From,Dest,Patient,_)),
        assert_belief(pending_req_timer(From,Dest,Patient,T1))
    ;   member(From-_P_list, Requests),
        retract_belief(pending_req_timer(From,Dest,Patient,_)),
        log("[END TIMEOUT SENDING REQUEST] for patient: ~w", [Patient]),
        helper(send_req(Requests, From, Patient))
    ).
internal_event(sending_tick, 0, forever, true, forever).

timeout_tickI :>
    believes(emergency_timer(From,Patient,T)),
    believes(hr_requests(Requests)),
    member(From-Value, Requests),
    member(Patient-_Req, Value),
    log("[timeout_tick] Patient ~w remaining: ~w", [Patient, T]),
    (   T > 1
    ->  T1 is T - 1,
        retract_belief(emergency_timer(From,Patient,_)),
        assert_belief(emergency_timer(From,Patient,T1))
    ;   retract_belief(emergency_timer(From,Patient,_)),
        log("[END TIMEOUT HR REQUEST] for patient: ~w", [Patient]),
        helper(send_req(Requests, From, Patient))
    ).
internal_event(timeout_tick, 0, forever, true, forever).

%% ---------------- HELPER (forma helper(Head):-Body richiesta da DALI2) ----------------

helper(select_needy(List, Result)) :-
    findall(Key-Value, (member(Key-Value, List), Value > 0), Result).

helper(get_value(Chiave, ListaCoppie, Default, Valore)) :-
    ( member(Chiave-Valore, ListaCoppie) -> true ; Valore = Default ).

%% send_req: prepara l'inoltro. sended_req(From,Patient) con ENTRAMBI ground.
helper(send_req(Requests, From, Patient)) :-
    (   ( member(From-Value, Requests), member(Patient-_Requested_equipe, Value) )
    ->  believes(known_wards(Wards)),
        assert_belief(to_send(Patient, From, Wards)),
        assert_belief(sended_req(From, Patient))
    ;   true
    ).
