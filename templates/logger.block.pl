%% ============================================================
%% LOGGER - blocco singleton
%% ============================================================
%% Registro centralizzato: riceve log_event/3 da ward e coordinator.
%% ============================================================
%%===BODY===
:- agent(logger, [cycle(1)]).

log_eventE(Type, Source, Data) :>
    log("LOG [~w] from ~w: ~w", [Type, Source, Data]).
