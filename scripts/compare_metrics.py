#!/usr/bin/env python3
"""
compare_metrics.py - metriche osservative sui log del MAS ospedaliero DALI2.

Il sistema e' asincrono e non deterministico (valori vitali random): non esistono unit
test, la verifica e' OSSERVATIVA sul log. Questo script estrae le metriche che useremo
per confrontare ogni fase (baseline -> coda d'attesa -> Contract Net).

Metriche:
  (a) latenza  New urgency -> taken in charge, separando casi INTERNI da casi con PRESTITO
  (b) conservazione risorse (OR-S1): equipe mai negativa; ogni ward torna alla sua baseline
  (c) cicli di prestito completati (lended vs restitution)
  (d) pazienti rimasti appesi in waiting_hr a fine run (deve essere 0)
  (e) mix emergenze high_hr / low_o2

Uso:
    python scripts/compare_metrics.py <log>                 # metriche di un solo log
    python scripts/compare_metrics.py <baseline> <nuovo>    # confronto affiancato
"""

import re
import sys
from pathlib import Path
from statistics import mean, median

# --- una riga di log: "dali2-1  | [HH:MM:SS] [agente] resto" ---
RE_LINE = re.compile(r"\[(\d{2}:\d{2}:\d{2})\]\s+\[([a-z_0-9]+)\]\s+(.*?)\s*$")

RE_URGENCY  = re.compile(r"====== New urgency from: (\w+) by patient: (\w+) ======")
RE_TAKEN    = re.compile(r"=== taking_charge_emergency START === patient: (\w+)")
RE_HRREQ    = re.compile(r"Request for HR for patient: (\w+) from ward: (\w+)")
RE_LENDED   = re.compile(r"HR lended by Ward: (\w+) to (\w+)")
RE_RESTIT   = re.compile(r"HR restitution to Ward (\w+) from (\w+)")
RE_RESTORE  = re.compile(r"after restore \[([^\]]*)\]")
RE_RELEASE  = re.compile(r"equipe after rrt release: \[([^\]]*)\]")
RE_WAIT_ADD = re.compile(r"Belief added: waiting_hr\((\w+)\)")
RE_WAIT_REM = re.compile(r"Belief removed: waiting_hr\((\w+)\)")
RE_DEFURG   = re.compile(r"Sent to logger: (?:inform\()?log_event\(def_urgency,\w+,\[(\w+),")
RE_REFUSE   = re.compile(r"\[REFUSE\] (\w+) non puo' prestare per il paziente (\w+)")
RE_ENDEMERG = re.compile(r"\[END EMERGENCY\] Releasing RRT for patient (\w+)")
RE_CFP      = re.compile(r"\[CFP\] call for proposals")
RE_BID      = re.compile(r"\[BID\] (\w+) offre")
RE_AWARD    = re.compile(r"\[AWARD\] (\w+) vince")


def to_secs(ts):
    h, m, s = map(int, ts.split(":"))
    return h * 3600 + m * 60 + s


def parse_equipe(s):
    """'Nurses-4,Doctors-2,Resuscitators-2' -> {'Nurses':4,...} (ordine variabile)."""
    out = {}
    for part in s.split(","):
        part = part.strip()
        if "-" in part:
            k, _, v = part.rpartition("-")
            try:
                out[k.strip()] = int(v)
            except ValueError:
                pass
    return out


def parse_log(path):
    urgencies, takens, hr_reqs = [], [], []
    lended = restitutions = refuses = end_emergencies = 0
    cfps = bids = awards = 0
    urg_types = {}                       # high_hr / low_o2 -> conteggio
    equipe_seen = {}                     # ward -> [dict equipe, ...]
    restores = []                        # (ward, dict equipe)
    waiting = {}                         # ward -> set(pazienti attualmente in waiting_hr)
    t_first = t_last = None
    day_off = 0
    prev = None

    for raw in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
        m = RE_LINE.search(raw)
        if not m:
            continue
        ts, agent, rest = m.group(1), m.group(2), m.group(3)
        cur = to_secs(ts)
        if prev is not None and cur < prev - 3600:   # rollover di mezzanotte
            day_off += 86400
        prev = cur
        t = cur + day_off
        t_first = t if t_first is None else t_first
        t_last = t

        if (g := RE_URGENCY.search(rest)):
            urgencies.append((t, g.group(2)))
        elif (g := RE_TAKEN.search(rest)):
            takens.append((t, g.group(1)))
        elif (g := RE_HRREQ.search(rest)):
            hr_reqs.append((t, g.group(1)))
        elif RE_LENDED.search(rest):
            lended += 1
        elif RE_RESTIT.search(rest):
            restitutions += 1
        elif RE_REFUSE.search(rest):
            refuses += 1
        elif RE_CFP.search(rest):
            cfps += 1
        elif RE_BID.search(rest):
            bids += 1
        elif RE_AWARD.search(rest):
            awards += 1
        elif RE_ENDEMERG.search(rest):
            end_emergencies += 1
        elif (g := RE_DEFURG.search(rest)):
            urg_types[g.group(1)] = urg_types.get(g.group(1), 0) + 1
        elif (g := RE_RESTORE.search(rest)):
            eq = parse_equipe(g.group(1))
            restores.append((agent, eq))
            equipe_seen.setdefault(agent, []).append(eq)
        elif (g := RE_RELEASE.search(rest)):
            equipe_seen.setdefault(agent, []).append(parse_equipe(g.group(1)))
        elif (g := RE_WAIT_ADD.search(rest)):
            waiting.setdefault(agent, set()).add(g.group(1))
        elif (g := RE_WAIT_REM.search(rest)):
            waiting.setdefault(agent, set()).discard(g.group(1))

    # --- (a) latenze: accoppia ogni urgenza con il successivo taken dello stesso paziente ---
    takens_by_p = {}
    for t, p in takens:
        takens_by_p.setdefault(p, []).append(t)
    for v in takens_by_p.values():
        v.sort()

    lat_internal, lat_loan = [], []
    used = {p: 0 for p in takens_by_p}
    for t0, p in sorted(urgencies):
        lst = takens_by_p.get(p, [])
        i = used.get(p, 0)
        while i < len(lst) and lst[i] < t0:
            i += 1
        if i >= len(lst):
            continue                       # emergenza non ancora presa in carico a fine run
        t1 = lst[i]
        used[p] = i + 1
        # prestito se fra urgenza e presa in carico c'e' una richiesta HR per quel paziente
        is_loan = any(t0 <= tr <= t1 and pr == p for tr, pr in hr_reqs)
        (lat_loan if is_loan else lat_internal).append(t1 - t0)

    # --- (b) conservazione: baseline per ward = max componente-per-componente osservato ---
    baselines, returns_to_base, negatives = {}, {}, []
    for ward, eqs in equipe_seen.items():
        roles = set().union(*[set(e) for e in eqs]) if eqs else set()
        baselines[ward] = {r: max(e.get(r, 0) for e in eqs) for r in roles}
        returns_to_base[ward] = sum(1 for e in eqs if e == baselines[ward])
        for e in eqs:
            if any(v < 0 for v in e.values()):
                negatives.append((ward, e))

    never_back = [w for w, c in returns_to_base.items() if c == 0]
    conservation_ok = (not negatives) and (not never_back)

    hanging = sorted({p for s in waiting.values() for p in s})

    return {
        "file": str(path),
        "span_s": (t_last - t_first) if t_first is not None else 0,
        "urgencies": len(urgencies),
        "end_emergencies": end_emergencies,
        "lat_internal": lat_internal,
        "lat_loan": lat_loan,
        "lended": lended,
        "restitutions": restitutions,
        "loan_cycles": min(lended, restitutions),
        "loan_unbalanced": lended != restitutions,
        "refuses": refuses,
        "cfps": cfps,
        "bids": bids,
        "awards": awards,
        "baselines": baselines,
        "returns_to_base": returns_to_base,
        "negatives": negatives,
        "never_back": never_back,
        "conservation_ok": conservation_ok,
        "hanging": hanging,
        "mix": urg_types,
    }


def fmt_lat(lst):
    if not lst:
        return "n/d (0 casi)"
    return f"{mean(lst):.1f}s medio / {median(lst):.1f}s mediano  (n={len(lst)})"


def fmt_mix(mix):
    if not mix:
        return "n/d"
    tot = sum(mix.values()) or 1
    return "  ".join(f"{k}={v} ({100*v/tot:.0f}%)" for k, v in sorted(mix.items()))


def rows(m):
    """Righe (etichetta, valore) per la tabella."""
    return [
        ("durata run",                  f"{m['span_s']}s ({m['span_s']/60:.1f} min)"),
        ("emergenze aperte / chiuse",   f"{m['urgencies']} / {m['end_emergencies']}"),
        ("(a) latenza INTERNA",         fmt_lat(m["lat_internal"])),
        ("(a) latenza con PRESTITO",    fmt_lat(m["lat_loan"])),
        ("(c) cicli prestito completi", f"{m['loan_cycles']}  (lended={m['lended']}, restit={m['restitutions']})"
                                        + ("  !! SBILANCIATI" if m["loan_unbalanced"] else "")),
        ("    rifiuti espliciti",       str(m["refuses"])),
        ("    contract net cfp/offerte/aggiudicazioni",
                                        f"{m['cfps']} / {m['bids']} / {m['awards']}"),
        ("(b) conservazione OR-S1",     "OK" if m["conservation_ok"] else "!! VIOLATA"),
        ("(d) appesi in waiting_hr",    ("0 OK" if not m["hanging"] else f"!! {len(m['hanging'])}: {', '.join(m['hanging'])}")),
        ("(e) mix emergenze",           fmt_mix(m["mix"])),
    ]


def print_single(m):
    print(f"\n=== METRICHE - {m['file']} ===\n")
    w = max(len(k) for k, _ in rows(m))
    for k, v in rows(m):
        print(f"  {k.ljust(w)}  {v}")
    print_conservation_detail(m)


def print_conservation_detail(m):
    print("\n  -- dettaglio conservazione (baseline dedotta = max osservato) --")
    for ward in sorted(m["baselines"]):
        base = m["baselines"][ward]
        base_s = ",".join(f"{k}-{base[k]}" for k in sorted(base))
        n = m["returns_to_base"][ward]
        flag = "  !! MAI tornata alla baseline" if n == 0 else ""
        print(f"     {ward}: baseline [{base_s}] - ritorni alla baseline: {n}{flag}")
    if m["negatives"]:
        print("     !! EQUIPE NEGATIVE rilevate:")
        for ward, e in m["negatives"][:5]:
            print(f"        {ward}: {e}")


def print_compare(a, b):
    ra, rb = rows(a), rows(b)
    label_w = max(len(k) for k, _ in ra)
    col_w = max([len(v) for _, v in ra] + [len(v) for _, v in rb] + [len(Path(a["file"]).name), len(Path(b["file"]).name)])
    print(f"\n=== CONFRONTO ===\n")
    print(f"  {'metrica'.ljust(label_w)}  {Path(a['file']).name.ljust(col_w)}  {Path(b['file']).name}")
    print(f"  {'-'*label_w}  {'-'*col_w}  {'-'*col_w}")
    for (k, va), (_, vb) in zip(ra, rb):
        print(f"  {k.ljust(label_w)}  {va.ljust(col_w)}  {vb}")
    for m in (a, b):
        print(f"\n  [{Path(m['file']).name}]", end="")
        print_conservation_detail(m)


def main():
    args = sys.argv[1:]
    if not 1 <= len(args) <= 2:
        print(__doc__)
        sys.exit(1)
    for p in args:
        if not Path(p).exists():
            sys.exit(f"[compare_metrics] file non trovato: {p}")
    if len(args) == 1:
        print_single(parse_log(args[0]))
    else:
        print_compare(parse_log(args[0]), parse_log(args[1]))


if __name__ == "__main__":
    main()
