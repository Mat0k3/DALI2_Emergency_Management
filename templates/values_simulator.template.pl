%% ============================================================
%% VALUES_SIMULATOR - blocco singleton
%% ============================================================
%% Genera parametri vitali randomizzati e li invia a tutti i pazienti in
%% round-robin, con due eventi interni separati (uno per vitale) e un solo
%% messaggio per fire, a periodi sfalsati.
%%
%% PLACEHOLDER:
%%   {{TARGETS}} -> per ogni paziente:
%%                  believes(sim_hr_target(<paziente>, health_sensor_<reparto>_<paziente>)).
%%                  believes(sim_oo_target(<paziente>, health_sensor_<reparto>_<paziente>)).
%%
%% Range: HR 60..200, SpO2 84..93. L'emergenza scatta solo oltre le soglie del
%% sensore (HR>=180 oppure SpO2<89).
%% ============================================================
%%===BODY===
:- agent(values_simulator, [cycle(1)]).

{{TARGETS}}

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
