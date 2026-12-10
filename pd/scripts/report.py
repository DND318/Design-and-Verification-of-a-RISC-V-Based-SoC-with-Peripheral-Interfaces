#!/usr/bin/env python3
# Print a short PPA + signoff summary from an OpenLane 2 run (final/metrics.json)
import json, sys, pathlib

run = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
mfile = run / "final" / "metrics.json"
if not mfile.exists():
    sys.exit(f"no {mfile}: did the flow finish?")
m = json.loads(mfile.read_text())

def g(key):
    if key in m:
        return m[key]
    # per-corner metrics: take the worst value over all corners
    vals = [v for k, v in m.items() if k.startswith(key + "__corner:") and isinstance(v, (int, float))]
    if not vals:
        return None
    return min(vals) if ("__ws" in key or "__wns" in key or "__tns" in key) else max(vals)

def fmt(v, unit=""):
    if v is None: return "n/a"
    if isinstance(v, float): return f"{v:.4g}{unit}"
    return f"{v}{unit}"

rows = [
    ("Area / size", None, None),
    ("Die area", "design__die__area", " um^2"),
    ("Core area", "design__core__area", " um^2"),
    ("Std-cell area", "design__instance__area", " um^2"),
    ("Utilization", "design__instance__utilization", ""),
    ("Cell count", "design__instance__count", ""),
    ("Wire length", "route__wirelength", " um"),
    ("Timing (50 MHz, all corners)", None, None),
    ("Setup worst slack", "timing__setup__ws", " ns"),
    ("Setup TNS", "timing__setup__tns", " ns"),
    ("Setup violations", "timing__setup_vio__count", ""),
    ("Hold worst slack", "timing__hold__ws", " ns"),
    ("Hold violations", "timing__hold_vio__count", ""),
    ("Clock skew (setup)", "clock__skew__worst_setup", " ns"),
    ("Max slew / cap violations", "design__max_slew_violation__count", ""),
    ("Power (nom corner)", None, None),
    ("Total power", "power__total", " W"),
    ("Signoff", None, None),
    ("Router DRC errors", "route__drc_errors", ""),
    ("Magic DRC errors", "magic__drc_error__count", ""),
    ("KLayout DRC errors", "klayout__drc_error__count", ""),
    ("LVS errors", "design__lvs_error__count", ""),
    ("Antenna violating nets", "antenna__violating__nets", ""),
    ("Magic vs KLayout GDS XOR", "design__xor_difference__count", ""),
]
lines = [f"# Layout report: {run}", ""]
for name, key, unit in rows:
    if key is None:
        lines += ["", f"## {name}", "", "| Metric | Value |", "|---|---|"]
    else:
        lines.append(f"| {name} | {fmt(g(key), unit)} |")
text = "\n".join(lines) + "\n"
print(text)
(run / "report.md").write_text(text)
print(f"saved {run / 'report.md'}")
