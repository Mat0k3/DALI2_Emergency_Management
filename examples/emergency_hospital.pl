%% ============================================================
%% FILE GENERATO da generate.py  —  NON MODIFICARE A MANO
%% Per cambiare la logica: modificare i template in templates/ e rigenerare:
%%     python generate.py
%% Sorgenti di configurazione: config/reparti, config/pazienti
%% ============================================================

:- agent(ward_cardiology, [cycle(1)]).

%% --- Beliefs iniettati dal generatore + costanti (uguali per tutti i ward) ---
believes(my_ward(cardiology)).                                         % placeholder cardiology
believes(my_name(ward_cardiology)).                                   % placeholder ward_cardiology (routing)
believes(ward_equipe(['Nurses'-4,'Doctors'-2,'Resuscitators'-2])).                                   % placeholder ['Nurses'-4,'Doctors'-2,'Resuscitators'-2]
believes(rrt_format(['Nurses'-2,'Doctors'-1,'Resuscitators'-1])).
believes(external_hr_request([])).
believes(lended_hr([])).

%% ---------------- EVENTI ESTERNI (E) ----------------

shutdownE :>
    log("Shutting down agent...", []),
    believes(my_ward(Name)),
    send(logger, log_event(shutdown, Name, [])),
    halt.

alarmE(TP, WR, PT) :>
    \+ believes(urgency(_,_,PT)),
    log("====== New urgency from: ~w by patient: ~w ======", [WR, PT]),
    do(def_urgency(TP, WR, PT)),
    believes(my_ward(W)),
    send(logger, log_event(def_urgency, W, [TP, WR, PT])).

human_resource_requestE(Nurses,N,Doctors,D,Resuscitators,R,Rec_Ward,Patient) :>
    log("====== new HR request ======", []),
    believes(my_name(Send_Ward)),
    believes(external_hr_request(Help_req_list)),
    \+ member(Patient-_Value, Help_req_list),
    helper(select_needy([Nurses-N, Doctors-D, Resuscitators-R], Requested)),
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
        Reply = human_resource_lending(Patient, Rec_Ward, Send_Ward)
    ;   log("[REFUSE] not enough HR for patient ~w", [Patient]),
        Reply = human_resource_refuse(Rec_Ward, Patient, Send_Ward)
    ),
    send(hr_coordinator, Reply),
    log("===== HR request handled =====", []).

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
    assert_belief(rrt_assigned(Patient)).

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
    send(logger, log_event(human_resource_restore_ward, Ward_instance,
                           [Old_N,Old_D,Old_R,New_N,New_D,New_R])).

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
    send(logger, log_event(assign_rrt, Wlog, [Result, Patient])).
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
    send(logger, log_event(taking_charge_emergency, Instance, [Patient])).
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
    send(logger, log_event(emergency_handled, Wlog, [Patient])),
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

:- agent(ward_surgery, [cycle(1)]).

%% --- Beliefs iniettati dal generatore + costanti (uguali per tutti i ward) ---
believes(my_ward(surgery)).                                         % placeholder surgery
believes(my_name(ward_surgery)).                                   % placeholder ward_surgery (routing)
believes(ward_equipe(['Nurses'-2,'Doctors'-1,'Resuscitators'-1])).                                   % placeholder ['Nurses'-2,'Doctors'-1,'Resuscitators'-1]
believes(rrt_format(['Nurses'-2,'Doctors'-1,'Resuscitators'-1])).
believes(external_hr_request([])).
believes(lended_hr([])).

%% ---------------- EVENTI ESTERNI (E) ----------------

shutdownE :>
    log("Shutting down agent...", []),
    believes(my_ward(Name)),
    send(logger, log_event(shutdown, Name, [])),
    halt.

alarmE(TP, WR, PT) :>
    \+ believes(urgency(_,_,PT)),
    log("====== New urgency from: ~w by patient: ~w ======", [WR, PT]),
    do(def_urgency(TP, WR, PT)),
    believes(my_ward(W)),
    send(logger, log_event(def_urgency, W, [TP, WR, PT])).

human_resource_requestE(Nurses,N,Doctors,D,Resuscitators,R,Rec_Ward,Patient) :>
    log("====== new HR request ======", []),
    believes(my_name(Send_Ward)),
    believes(external_hr_request(Help_req_list)),
    \+ member(Patient-_Value, Help_req_list),
    helper(select_needy([Nurses-N, Doctors-D, Resuscitators-R], Requested)),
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
        Reply = human_resource_lending(Patient, Rec_Ward, Send_Ward)
    ;   log("[REFUSE] not enough HR for patient ~w", [Patient]),
        Reply = human_resource_refuse(Rec_Ward, Patient, Send_Ward)
    ),
    send(hr_coordinator, Reply),
    log("===== HR request handled =====", []).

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
    assert_belief(rrt_assigned(Patient)).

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
    send(logger, log_event(human_resource_restore_ward, Ward_instance,
                           [Old_N,Old_D,Old_R,New_N,New_D,New_R])).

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
    send(logger, log_event(assign_rrt, Wlog, [Result, Patient])).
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
    send(logger, log_event(taking_charge_emergency, Instance, [Patient])).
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
    send(logger, log_event(emergency_handled, Wlog, [Patient])),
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

:- agent(health_sensor_surgery_p5, [cycle(1)]).

believes(my_ward(surgery)).                                    % iniettato
believes(my_patient(p5)).                              % iniettato
believes(alarm_to(ward_surgery)).                              % ward-agent destinatario dell'allarme (routing)
believes(trashold_hr(180)).
believes(trashold_o(89)).
believes(patient_taken_in_charge(0)).

new_hrE(Patient, HR) :>
    believes(patient_taken_in_charge(0)),
    believes(trashold_hr(V)), HR >= V,
    believes(my_ward(WardName)),
    believes(my_patient(Pname)),
    believes(alarm_to(WardAgent)),                             % destinatario = ward_<reparto>
    log("~w has a high hr: ~w", [Patient, HR]),
    send(WardAgent, alarm(high_hr, WardName, Pname)).

new_ooE(Patient, OO) :>
    believes(patient_taken_in_charge(0)),
    believes(trashold_o(V)), V > OO,
    believes(my_ward(WardName)),
    believes(my_patient(Pname)),
    believes(alarm_to(WardAgent)),                             % destinatario = ward_<reparto>
    log("~w has a low SpO2: ~w", [Patient, OO]),
    send(WardAgent, alarm(low_o2, WardName, Pname)).

taking_charge_emergencyE :>
    log("Stop sending: emergency handled", []),
    believes(patient_taken_in_charge(Old)),
    retract_belief(patient_taken_in_charge(Old)),
    assert_belief(patient_taken_in_charge(1)).

emergency_handledE :>
    believes(my_ward(Ward_name)),
    log("Emergency handled by ward ~w", [Ward_name]),
    believes(patient_taken_in_charge(Old)),
    retract_belief(patient_taken_in_charge(Old)),
    assert_belief(patient_taken_in_charge(0)).

:- agent(health_sensor_surgery_p2, [cycle(1)]).

believes(my_ward(surgery)).                                    % iniettato
believes(my_patient(p2)).                              % iniettato
believes(alarm_to(ward_surgery)).                              % ward-agent destinatario dell'allarme (routing)
believes(trashold_hr(180)).
believes(trashold_o(89)).
believes(patient_taken_in_charge(0)).

new_hrE(Patient, HR) :>
    believes(patient_taken_in_charge(0)),
    believes(trashold_hr(V)), HR >= V,
    believes(my_ward(WardName)),
    believes(my_patient(Pname)),
    believes(alarm_to(WardAgent)),                             % destinatario = ward_<reparto>
    log("~w has a high hr: ~w", [Patient, HR]),
    send(WardAgent, alarm(high_hr, WardName, Pname)).

new_ooE(Patient, OO) :>
    believes(patient_taken_in_charge(0)),
    believes(trashold_o(V)), V > OO,
    believes(my_ward(WardName)),
    believes(my_patient(Pname)),
    believes(alarm_to(WardAgent)),                             % destinatario = ward_<reparto>
    log("~w has a low SpO2: ~w", [Patient, OO]),
    send(WardAgent, alarm(low_o2, WardName, Pname)).

taking_charge_emergencyE :>
    log("Stop sending: emergency handled", []),
    believes(patient_taken_in_charge(Old)),
    retract_belief(patient_taken_in_charge(Old)),
    assert_belief(patient_taken_in_charge(1)).

emergency_handledE :>
    believes(my_ward(Ward_name)),
    log("Emergency handled by ward ~w", [Ward_name]),
    believes(patient_taken_in_charge(Old)),
    retract_belief(patient_taken_in_charge(Old)),
    assert_belief(patient_taken_in_charge(0)).

:- agent(health_sensor_cardiology_p1, [cycle(1)]).

believes(my_ward(cardiology)).                                    % iniettato
believes(my_patient(p1)).                              % iniettato
believes(alarm_to(ward_cardiology)).                              % ward-agent destinatario dell'allarme (routing)
believes(trashold_hr(180)).
believes(trashold_o(89)).
believes(patient_taken_in_charge(0)).

new_hrE(Patient, HR) :>
    believes(patient_taken_in_charge(0)),
    believes(trashold_hr(V)), HR >= V,
    believes(my_ward(WardName)),
    believes(my_patient(Pname)),
    believes(alarm_to(WardAgent)),                             % destinatario = ward_<reparto>
    log("~w has a high hr: ~w", [Patient, HR]),
    send(WardAgent, alarm(high_hr, WardName, Pname)).

new_ooE(Patient, OO) :>
    believes(patient_taken_in_charge(0)),
    believes(trashold_o(V)), V > OO,
    believes(my_ward(WardName)),
    believes(my_patient(Pname)),
    believes(alarm_to(WardAgent)),                             % destinatario = ward_<reparto>
    log("~w has a low SpO2: ~w", [Patient, OO]),
    send(WardAgent, alarm(low_o2, WardName, Pname)).

taking_charge_emergencyE :>
    log("Stop sending: emergency handled", []),
    believes(patient_taken_in_charge(Old)),
    retract_belief(patient_taken_in_charge(Old)),
    assert_belief(patient_taken_in_charge(1)).

emergency_handledE :>
    believes(my_ward(Ward_name)),
    log("Emergency handled by ward ~w", [Ward_name]),
    believes(patient_taken_in_charge(Old)),
    retract_belief(patient_taken_in_charge(Old)),
    assert_belief(patient_taken_in_charge(0)).

:- agent(hr_coordinator, [cycle(1)]).

%% --- configurazione iniettata + stato iniziale ---
believes(known_wards([ward_cardiology, ward_surgery])).                          % iniettato dal generatore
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

:- agent(values_simulator, [cycle(1)]).

believes(sim_hr_target(p5, health_sensor_surgery_p5)).
believes(sim_hr_target(p2, health_sensor_surgery_p2)).
believes(sim_hr_target(p1, health_sensor_cardiology_p1)).
believes(sim_oo_target(p5, health_sensor_surgery_p5)).
believes(sim_oo_target(p2, health_sensor_surgery_p2)).
believes(sim_oo_target(p1, health_sensor_cardiology_p1)).

%% --- HR: un messaggio per fire, round-robin ---
send_random_hrI :>
    believes(sim_hr_target(P, S)),                             % primo target
    helper(random_hr(HR)),
    log("Random HR for ~w: ~w", [P, HR]),
    send(S, new_hr(P, HR)),
    retract_belief(sim_hr_target(P, S)),                       % riaccoda -> round-robin
    assert_belief(sim_hr_target(P, S)).
internal_event(send_random_hr, 3, forever, true, forever).

%% --- SpO2: un messaggio per fire, rotazione indipendente ---
send_random_ooI :>
    believes(sim_oo_target(P, S)),                             % primo target
    helper(random_oo(OO)),
    log("Random SpO2 for ~w: ~w", [P, OO]),
    send(S, new_oo(P, OO)),
    retract_belief(sim_oo_target(P, S)),                       % riaccoda -> round-robin
    assert_belief(sim_oo_target(P, S)).
internal_event(send_random_oo, 4, forever, true, forever).

%% helper randomizzatori
helper(random_hr(HR)) :- random(NUM), HR is 60 + integer(NUM * 141).
helper(random_oo(OO)) :- random(NUM), OO is 84 + integer(NUM * 10).

:- agent(logger, [cycle(1)]).

log_eventE(Type, Source, Data) :>
    log("LOG [~w] from ~w: ~w", [Type, Source, Data]).
