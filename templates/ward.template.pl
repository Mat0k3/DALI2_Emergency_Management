%% ============================================================
%% WARD - template
%% ============================================================
%% Espanso dal generatore una volta per ogni reparto in config/reparti.
%%
%% PLACEHOLDER:
%%   {{AGENT_NAME}} -> nome-agente, identita' di routing   es. ward_cardiology
%%   {{WARD}}       -> attributo semantico (log, triage)   es. cardiology
%%   {{EQUIPE}}     -> dotazione organica del reparto      es. ['Nurses'-4,'Doctors'-2,'Resuscitators'-2]
%%
%% NOTA: gli helper si definiscono come helper(Head):-Body e si invocano con
%%       helper(...), ricorsione inclusa: le clausole nude non vengono caricate.
%% ============================================================
%%===BODY===
:- agent({{AGENT_NAME}}, [cycle(1)]).

%% --- Beliefs iniettati dal generatore + costanti (uguali per tutti i ward) ---
believes(my_ward({{WARD}})).                                         % placeholder {{WARD}}
believes(my_name({{AGENT_NAME}})).                                   % placeholder {{AGENT_NAME}} (routing)
believes(ward_equipe({{EQUIPE}})).                                   % placeholder {{EQUIPE}}
believes(rrt_format(['Nurses'-2,'Doctors'-1,'Resuscitators'-1])).
believes(external_hr_request([])).
believes(lended_hr([])).

%% ---------------- EVENTI ESTERNI (E) ----------------

shutdownE :>
    log("Shutting down agent...", []),
    believes(my_ward(Name)),
    send(logger, inform(log_event(shutdown, Name, []))),
    halt.

alarmE(TP, WR, PT) :>
    \+ believes(urgency(_,_,PT)),
    log("====== New urgency from: ~w by patient: ~w ======", [WR, PT]),
    do(def_urgency(TP, WR, PT)),
    believes(my_ward(W)),
    send(logger, inform(log_event(def_urgency, W, [TP, WR, PT]))).

%% --- Contract Net: valuta il call for proposals e offre o rifiuta ---
%% NON scala il personale qui: solo all'aggiudicazione (altrimenti piu' offerenti
%% si impegnerebbero contemporaneamente sulle stesse risorse).
on_proposal(lend(Patient, Rec_Ward, N, D, R)) :-
    believes(my_name(Me)),
    Rec_Ward \== Me,
    helper(select_needy(['Nurses'-N, 'Doctors'-D, 'Resuscitators'-R], Requested)),
    believes(ward_equipe(Equipe)),
    helper(checkRRT(Requested, Equipe, Needy)),
    (   Needy == []
    ->  helper(residual_capacity(Requested, Equipe, Cost)),
        log("[BID] offro per il paziente ~w: capacita' residua ~w", [Patient, Cost]),
        send(hr_coordinator, propose(bid(Patient, Me, Cost)))
    ;   log("[REFUSE] non posso prestare per il paziente ~w", [Patient]),
        send(hr_coordinator, refuse(lend(Patient, Me)))
    ).

%% Gara vinta: ORA scala il personale e conferma al broker
accept_proposalE(lend(Patient, Rec_Ward, N, D, R)) :>
    believes(my_name(Me)),
    helper(select_needy(['Nurses'-N, 'Doctors'-D, 'Resuscitators'-R], Requested)),
    believes(ward_equipe(Equipe)),
    helper(checkRRT(Requested, Equipe, Needy)),
    (   Needy == []
    ->  helper(load_rrt(Requested, Equipe, NewEquipe)),
        retract_belief(ward_equipe(Equipe)),
        assert_belief(ward_equipe(NewEquipe)),
        believes(lended_hr(Old)),
        (   \+ member(Rec_Ward, Old)
        ->  append(Old, [Rec_Ward], New),
            retract_belief(lended_hr(Old)),
            assert_belief(lended_hr(New))
        ;   true
        ),
        log("[AWARD] gara vinta: presto per il paziente ~w a ~w", [Patient, Rec_Ward]),
        send(hr_coordinator, human_resource_lending(Patient, Rec_Ward, Me))
    ;   log("[AWARD] risorse non piu' disponibili per il paziente ~w", [Patient]),
        send(hr_coordinator, refuse(lend(Patient, Me)))
    ).

%% Gara persa: nessuna risorsa era stata impegnata, non serve fare nulla
reject_proposalE(lend(Patient, _Rec_Ward, _N, _D, _R)) :>
    log("[REJECTED] offerta non selezionata per il paziente ~w", [Patient]).

human_resource_replyE(N,D,R,Receiver_Ward,Sender_Ward,Patient) :>
    log("====== External HR received from ward: ~w ======", [Sender_Ward]),
    believes(waiting_hr(Patient)),
    assert_belief(hr_req_received(Patient)),
    retract_belief(waiting_hr(Patient)),
    believes(external_hr_request(Help_req_list)),
    NeedyMap = ['Nurses'-N,'Doctors'-D,'Resuscitators'-R],
    log("HR received: ~w", [NeedyMap]),
    member(Patient-List, Help_req_list),
    believes(ward_equipe(Equipe)),
    log("before: ~w", [Equipe]),
    helper(add_external_equipe(List)),
    believes(ward_equipe(EquipeNew)),
    log("after: ~w", [EquipeNew]),
    believes(rrt_format(Requested)),
    assert_belief(to_restore(N,D,R,Patient,Receiver_Ward,Sender_Ward)),
    helper(map_diff(EquipeNew, Requested, Temp)),
    retract_belief(ward_equipe(EquipeNew)),
    assert_belief(ward_equipe(Temp)),
    assert_belief(rrt_assigned(Patient)),
    %% conferma la ricezione: senza ack il broker rinvia (primitiva FIPA agree)
    send(hr_coordinator, agree(hr_received(Patient))).

human_resource_restore_wardE(N,D,R) :>
    log("====== Restoring ======", []),
    To_restore = ['Nurses'-N,'Doctors'-D,'Resuscitators'-R],
    believes(ward_equipe(Old_equipe)),
    log("before restore ~w", [Old_equipe]),
    helper(map_sum(To_restore, Old_equipe, Equipe)),
    log("after restore ~w", [Equipe]),
    retract_belief(ward_equipe(Old_equipe)),
    assert_belief(ward_equipe(Equipe)),
    member('Nurses'-Old_N, Old_equipe),
    member('Doctors'-Old_D, Old_equipe),
    member('Resuscitators'-Old_R, Old_equipe),
    member('Nurses'-New_N, Equipe),
    member('Doctors'-New_D, Equipe),
    member('Resuscitators'-New_R, Equipe),
    believes(my_ward(Ward_instance)),
    send(logger, inform(log_event(human_resource_restore_ward, Ward_instance,
                           [Old_N,Old_D,Old_R,New_N,New_D,New_R]))).

%% ---------------- EVENTI INTERNI (I) ----------------
%% Testa senza argomenti. Guardia in testa al corpo.

assign_rrtI :>
    believes(urgency(Type, Ward, Patient)),
    \+ believes(rrt_assigned(Patient)),
    \+ believes(waiting_hr(Patient)),
    log("===== Setting rapid rescue team for patient: ~w =====", [Patient]),
    believes(rrt_format(RRT)),
    believes(ward_equipe(Equipe)),
    believes(my_name(Me)),
    believes(external_hr_request(Help_req_list)),
    helper(checkRRT(RRT, Equipe, NeedyMap)),
    \+ member(Patient-NeedyMap, Help_req_list),
    (   NeedyMap == []
    ->  helper(load_rrt(RRT, Equipe, NewEquipe)),
        retract_belief(ward_equipe(Equipe)),
        assert_belief(ward_equipe(NewEquipe)),
        assert_belief(rrt_assigned(Patient)),
        log("[OK] RRT regularly assigned to patient: ~w", [Patient]),
        log("Available staff after RRT assignment: ~w", [NewEquipe]),
        Result = 1
    ;   Result = 0,
        assert_belief(waiting_hr(Patient)),
        helper(kv_to_need(NeedyMap, NeedList)),
        log("[WARN] Insufficient HR: ~w", [NeedList]),
        append(Help_req_list, [Patient-NeedyMap], New_help_req_list),
        retract_belief(external_hr_request(Help_req_list)),
        assert_belief(external_hr_request(New_help_req_list)),
        helper(get_value('Nurses', NeedyMap, 0, N)),
        helper(get_value('Doctors', NeedyMap, 0, D)),
        helper(get_value('Resuscitators', NeedyMap, 0, R)),
        send(hr_coordinator,
             human_resource_request('Nurses',N,'Doctors',D,'Resuscitators',R, Me, Patient))
    ),
    believes(my_ward(Wlog)),                                   % log source = my_ward
    send(logger, inform(log_event(assign_rrt, Wlog, [Result, Patient]))).
internal_event(assign_rrt, 0, forever, true, forever).
taking_charge_emergencyI :>
    believes(rrt_assigned(Patient)),
    \+ believes(waiting_hr(Patient)),
    \+ believes(emergency_timer(Patient, _)),
    helper(make_healthsensor_name(Patient, Sensor)),
    believes(my_ward(Instance)),
    log("=== taking_charge_emergency START === patient: ~w", [Patient]),
    send(Sensor, taking_charge_emergency),
    helper(random_time(T)),
    assert_belief(emergency_timer(Patient, T)),
    log("[TIMER STARTED] ~w ticks for patient: ~w", [T, Patient]),
    send(logger, inform(log_event(taking_charge_emergency, Instance, [Patient]))).
internal_event(taking_charge_emergency, 0, forever, true, forever).
tickI :>
    believes(emergency_timer(Patient, T)),
    ground(Patient), ground(T),
    log("[TICK] Patient ~w remaining: ~w", [Patient, T]),
    (   T > 1
    ->  T1 is T - 1,
        retract_belief(emergency_timer(Patient, T)),
        assert_belief(emergency_timer(Patient, T1))
    ;   retract_belief(emergency_timer(Patient, T)),
        log("[END EMERGENCY TRIGGER] Patient ~w", [Patient]),
        believes(rrt_assigned(Patient)),
        do(end_emergency(Patient))
    ).
internal_event(tick, 0, forever, true, forever).
%% ---------------- AZIONI (A) ---------------- (chiamate con do/1)

def_urgencyA(TP, WR, PT) :-
    ( retract_belief(urgency(TP,WR,PT)) -> true ; true ),
    assert_belief(urgency(TP,WR,PT)).

end_emergencyA(Patient) :-
    log("[END EMERGENCY] Releasing RRT for patient ~w", [Patient]),
    believes(my_name(My_name)),
    believes(external_hr_request(Help_req_list)),
    (   ( member(Patient-List, Help_req_list), believes(hr_req_received(Patient)) )
    ->  log("[RELEASE FROM EXTERNAL HR] external equipe: ~w", [List]),
        believes(ward_equipe(Equipe)),
        believes(rrt_format(Format)),
        helper(map_diff(Format, List, Old_equipe)),
        helper(map_sum(Equipe, Old_equipe, NewEquipe)),
        retract_belief(ward_equipe(Equipe)),
        assert_belief(ward_equipe(NewEquipe)),
        log("equipe after rrt release: ~w", [NewEquipe]),
        select(Patient-List, Help_req_list, New_help_req_list),
        retract_belief(external_hr_request(Help_req_list)),
        assert_belief(external_hr_request(New_help_req_list)),
        retract_belief(hr_req_received(Patient)),
        retract_belief(waiting_hr(Patient))
    ;   log("[RELEASE INTERNAL RRT]", []),
        believes(rrt_format(Format)),
        believes(ward_equipe(Equipe)),
        helper(map_sum(Format, Equipe, Old_equipe)),
        retract_belief(ward_equipe(Equipe)),
        assert_belief(ward_equipe(Old_equipe)),
        log("equipe after rrt release: ~w", [Old_equipe])
    ),
    retract_belief(rrt_assigned(Patient)),
    helper(make_healthsensor_name(Patient, SensorName)),
    retract_belief(urgency(_,_,Patient)),
    believes(my_ward(Wlog)),                                    % log source = my_ward
    send(hr_coordinator, stop_send_req(My_name, Patient)),
    send(SensorName, emergency_handled),
    send(logger, inform(log_event(emergency_handled, Wlog, [Patient]))),
    (   believes(to_restore(N,D,R,Patient,Receiver_Ward,Sender_Ward))
    ->  retract_belief(to_restore(N,D,R,Patient,Receiver_Ward,Sender_Ward)),
        send(hr_coordinator,
             human_resource_restitution(N,D,R,Patient,Receiver_Ward,Sender_Ward))
    ;   true
    ).

%% ---------------- HELPER (forma helper(Head):-Body richiesta da DALI2) ----------------

helper(checkRRT(RRT, Equipe, Needy)) :-
    helper(checkRRT(RRT, Equipe, [], Needy)).
helper(checkRRT([], _, Acc, Acc)) :- !.
helper(checkRRT([Key-FVal | FT], Equipe, Acc, Needy)) :-
    ( member(Key-EVal, Equipe) -> true ; EVal = 0 ),
    ( EVal >= FVal -> NewAcc = Acc
    ; Missing is FVal - EVal, NewAcc = [Key-Missing | Acc] ),
    helper(checkRRT(FT, Equipe, NewAcc, Needy)).

helper(kv_to_need([], [])).
helper(kv_to_need([K-V | T], [need(K,V) | NT])) :-
    helper(kv_to_need(T, NT)).

helper(get_value(Chiave, ListaCoppie, Default, Valore)) :-
    ( member(Chiave-Valore, ListaCoppie) -> true ; Valore = Default ).

helper(map_diff([], _, [])).
helper(map_diff([K-V1 | T], List2, [K-D | TD])) :-
    ( member(K-V2, List2) -> true ; V2 = 0 ),
    D is V1 - V2,
    helper(map_diff(T, List2, TD)).

helper(map_sum([], _, [])).
helper(map_sum([K-V1 | T], Equipe, [K-D | TD])) :-
    ( member(K-V2, Equipe) -> true ; V2 = 0 ),
    D is V1 + V2,
    helper(map_sum(T, Equipe, TD)).

helper(load_rrt([], Equipe, Equipe)).
helper(load_rrt([Key-RRTVal | T], Equipe, FinalEquipe)) :-
    select(Key-EquipeVal, Equipe, Rest),
    NewVal is EquipeVal - RRTVal,
    helper(load_rrt(T, [Key-NewVal | Rest], FinalEquipe)).

%% capacita' residua del reparto se concedesse il prestito: e' l'offerta della gara.
%% Piu' alta = reparto meno impattato = offerta migliore.
helper(residual_capacity(Requested, Equipe, Residual)) :-
    helper(load_rrt(Requested, Equipe, After)),
    findall(V, member(_-V, After), Vs),
    sum_list(Vs, Residual).

helper(select_needy(List, Result)) :-
    findall(Key-Value, (member(Key-Value, List), Value > 0), Result).

helper(random_time(R)) :- random(NUM), R is integer(NUM * 10).

%% impuro (muta ward_equipe): assert/retract -> assert_belief/retract_belief
helper(add_external_equipe([])).
helper(add_external_equipe([Hr-Num | Tail])) :-
    believes(ward_equipe(Equipe)),
    member(Hr-Val, Equipe),
    NewVal is Val + Num,
    select(Hr-Val, Equipe, Temp),
    append(Temp, [Hr-NewVal], NewEquipe),
    retract_belief(ward_equipe(Equipe)),
    assert_belief(ward_equipe(NewEquipe)),
    helper(add_external_equipe(Tail)).

%% naming adattato: health_sensor_<ward>_<paziente>
helper(make_healthsensor_name(Patient, SensorName)) :-
    believes(my_ward(Ward)),
    atom_concat('health_sensor_', Ward, A1),
    atom_concat(A1, '_', A2),
    atom_concat(A2, Patient, SensorName).
