%% ============================================================
%% LOGGER - blocco singleton
%% ============================================================
%% Registro centralizzato. Riceve gli eventi tramite la primitiva FIPA inform.
%% ============================================================
%%===BODY===
:- agent(logger, [cycle(1)]).

informE(log_event(Type, Source, Data)) :>
    log("LOG [~w] from ~w: ~w", [Type, Source, Data]).
