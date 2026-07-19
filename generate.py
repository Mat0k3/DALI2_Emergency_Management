#!/usr/bin/env python3
"""
generate.py — espande i template DALI2 in examples/emergency_hospital.pl

Il generatore NON contiene logica DALI: fa solo (1) parsing di reparti/pazienti,
(2) sostituzione di placeholder, (3) espansione e concatenazione dei template.
La logica degli agenti vive nei file templates/*.pl: per cambiarla si modifica il
template e si rigenera, MAI questo script.

Deterministico: stesso input -> stesso output byte-identico (l'ordine dei blocchi
segue l'ordine dei file di config; nessun dict influenza l'ordine di emissione).

Uso:   python generate.py
"""

import re
import sys
from pathlib import Path

# --- percorsi (relativi alla root del progetto = cartella di questo file) ---
ROOT      = Path(__file__).resolve().parent
REPARTI   = ROOT / "config" / "reparti"
PAZIENTI  = ROOT / "config" / "pazienti"
TEMPLATES = ROOT / "templates"
OUTPUT    = ROOT / "examples" / "emergency_hospital.pl"

STAFF       = ["Nurses", "Doctors", "Resuscitators"]  # ordine di reparti: [nurses, doctors, resuscitators]
MARKER_LINE = "%%===BODY==="                          # riga-marcatore: doc sopra scartata, corpo sotto emesso

RE_REPARTO  = re.compile(r"^\s*reparto\(\s*(\w+)\s*,\s*\[\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\]\s*\)\s*\.\s*$")
RE_PAZIENTE = re.compile(r"^\s*patient\(\s*(\w+)\s*,\s*(\w+)\s*\)\s*\.\s*$")

HEADER = """\
%% ============================================================
%% FILE GENERATO da generate.py  —  NON MODIFICARE A MANO
%% Per cambiare la logica: modificare i template in templates/ e rigenerare:
%%     python generate.py
%% Sorgenti di configurazione: config/reparti, config/pazienti
%% ============================================================
"""


def parse_config(path, regex, kind):
    """Legge un file di config saltando righe vuote e commenti (%); applica la regex
    a ogni riga significativa. Ritorna una lista di tuple, in ordine di file."""
    rows = []
    for n, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("%"):
            continue
        m = regex.match(line)
        if not m:
            sys.exit(f"[generate.py] {path.name}:{n}: riga {kind} non riconosciuta: {raw!r}")
        rows.append(m.groups())
    return rows


def strip_doc(name, txt):
    """Ritorna il corpo del template: tutto cio' che segue la riga-marcatore.
    Il marcatore deve comparire come RIGA A SE' (match esatto dopo strip) ed
    ESATTAMENTE una volta: cosi' un '%%===BODY===' dentro una stringa/commento
    non viene mai scambiato per delimitatore. Fallisce forte in caso contrario."""
    lines = txt.splitlines(keepends=True)
    hits = [i for i, ln in enumerate(lines) if ln.strip() == MARKER_LINE]
    if len(hits) != 1:
        sys.exit(f"[generate.py] {name}: atteso 1 marcatore '{MARKER_LINE}' su riga "
                 f"propria, trovati {len(hits)}")
    return "".join(lines[hits[0] + 1:])


def template_body(name):
    """Legge un template e restituisce solo il corpo (dopo la riga-marcatore)."""
    return strip_doc(name, (TEMPLATES / name).read_text(encoding="utf-8"))


def expand(body, mapping):
    """Sostituisce {{KEY}} -> value; fallisce se restano placeholder non risolti."""
    for key, val in mapping.items():
        body = body.replace("{{" + key + "}}", val)
    leftover = re.findall(r"\{\{(\w+)\}\}", body)
    if leftover:
        sys.exit(f"[generate.py] placeholder non risolti: {sorted(set(leftover))}")
    return body


def equipe_atom(nurses, doctors, resuscitators):
    """[4,2,2] -> ['Nurses'-4,'Doctors'-2,'Resuscitators'-2]"""
    pairs = (f"'{name}'-{val}" for name, val in zip(STAFF, (nurses, doctors, resuscitators)))
    return "[" + ",".join(pairs) + "]"


def main():
    reparti  = parse_config(REPARTI, RE_REPARTO, "reparto")
    pazienti = parse_config(PAZIENTI, RE_PAZIENTE, "patient")

    # validazione: ogni paziente deve appartenere a un reparto dichiarato
    ward_names = {w for (w, *_ ) in reparti}
    for (pid, ward) in pazienti:
        if ward not in ward_names:
            sys.exit(f"[generate.py] paziente {pid}: reparto '{ward}' assente in reparti")

    ward_tpl   = template_body("ward.template.pl")
    sensor_tpl = template_body("health_sensor.template.pl")
    sim_tpl    = template_body("values_simulator.template.pl")

    parts = [HEADER]

    # 1) ward blocks — ordine di 'reparti'
    for (w, n, d, r) in reparti:
        parts.append(expand(ward_tpl, {
            "AGENT_NAME": f"ward_{w}",
            "WARD":       w,
            "EQUIPE":     equipe_atom(n, d, r),
        }))

    # 2) health_sensor blocks — ordine di 'pazienti'
    for (pid, ward) in pazienti:
        parts.append(expand(sensor_tpl, {
            "AGENT_NAME": f"health_sensor_{ward}_{pid}",
            "WARD":       ward,
            "PATIENT":    pid,
        }))

    # 3) hr_coordinator — blocco fisso
    hrc = TEMPLATES / "hr_coordinator.block.pl"
    if hrc.exists():
        wards_atom = "[" + ", ".join(f"ward_{w}" for (w, *_ ) in reparti) + "]"
        parts.append(expand(template_body("hr_coordinator.block.pl"), {"WARDS": wards_atom}))
    else:
        sys.stderr.write(
            "[generate.py] AVVISO: templates/hr_coordinator.block.pl assente -> "
            "hr_coordinator NON incluso: il percorso di prestito fra reparti "
            "non sara' funzionante.\n"
        )
        parts.append(
            "%% ============================================================\n"
            "%% hr_coordinator: BLOCCO MANCANTE\n"
            "%% ============================================================\n"
        )

    # 4) values_simulator — target iniettati = TUTTI i pazienti (ordine di 'pazienti')
    hr_targets = "\n".join(
        f"believes(sim_hr_target({pid}, health_sensor_{ward}_{pid}))."
        for (pid, ward) in pazienti
    )
    oo_targets = "\n".join(
        f"believes(sim_oo_target({pid}, health_sensor_{ward}_{pid}))."
        for (pid, ward) in pazienti
    )
    parts.append(expand(sim_tpl, {"TARGETS": hr_targets + "\n" + oo_targets}))

    # 5) logger — blocco fisso
    parts.append(template_body("logger.block.pl"))

    OUTPUT.write_text("\n".join(parts), encoding="utf-8")
    print(f"[generate.py] scritto {OUTPUT.relative_to(ROOT)}: "
          f"{len(reparti)} ward, {len(pazienti)} health_sensor, +values_simulator +logger"
          + ("" if hrc.exists() else " (hr_coordinator MANCANTE)"))


if __name__ == "__main__":
    main()
