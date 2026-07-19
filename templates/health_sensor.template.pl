%% ============================================================
%% HEALTH_SENSOR - template
%% ============================================================
%% Espanso dal generatore una volta per ogni paziente in config/pazienti.
%% Confronta i parametri vitali con due soglie e allarma il proprio reparto.
%%
%% PLACEHOLDER:
%%   {{AGENT_NAME}} -> health_sensor_<reparto>_<paziente>
%%   {{WARD}}       -> reparto di degenza                  es. cardiology
%%   {{PATIENT}}    -> id paziente                         es. p1
%% ============================================================
%%===BODY===
:- agent({{AGENT_NAME}}, [cycle(1)]).

believes(my_ward({{WARD}})).                                    % iniettato
believes(my_patient({{PATIENT}})).                              % iniettato
believes(alarm_to(ward_{{WARD}})).                              % ward-agent destinatario dell'allarme (routing)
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
