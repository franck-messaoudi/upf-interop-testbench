#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""End-of-run summary for ./testbench test.

Reads every <run>/<group>/output.xml and prints one table:

  group / suite        pass  fail  skip  n/a  n/p   time

where "n/a" are cases skipped because their feature was not selected for the
run (expected), "n/p" are cases of a selected feature that the core does not
provide (it cannot deploy it, or its SMF installed no such rule), and "skip"
are cases that wanted to check something and could not (a coverage gap worth
reading). Failures, not-provided features and real skips are listed with
their reason. The same content goes to <run>/summary.md, and
all groups are merged into one <run>/report.html + log.html.

usage: summary.py <run-dir>
"""
import glob
import os
import re
import subprocess
import sys

from robot.api import ExecutionResult, ResultVisitor

NOT_SELECTED = re.compile(r"not selected for this run|selected for this run \(FEAT_|not applicable", re.I)
NOT_PROVIDED = re.compile(r"\bnot provided by\b", re.I)
COLS = ("pass", "fail", "skip", "na", "np")
TTY = sys.stdout.isatty()


def c(code, s):
    return f"\033[{code}m{s}\033[0m" if TTY else s


class Collect(ResultVisitor):
    def __init__(self):
        self.suites = {}     # suite name -> counters
        self.fails, self.skips, self.not_provided = [], [], []

    def visit_test(self, test):
        suite = test.parent.name
        s = self.suites.setdefault(suite, dict.fromkeys(COLS, 0) | {"time": 0.0})
        s["time"] += test.elapsed_time.total_seconds()
        msg = (test.message or "").strip().splitlines()[0] if test.message else ""
        if test.status == "PASS":
            s["pass"] += 1
        elif test.status == "FAIL":
            s["fail"] += 1
            self.fails.append((suite, test.name, msg))
        elif NOT_SELECTED.search(test.message or ""):
            s["na"] += 1
        elif NOT_PROVIDED.search(test.message or ""):
            s["np"] += 1
            line = next(l for l in test.message.splitlines() if NOT_PROVIDED.search(l))
            self.not_provided.append((suite, test.name, line.strip()))
        else:
            s["skip"] += 1
            self.skips.append((suite, test.name, msg))


def main(run):
    outputs = sorted(glob.glob(os.path.join(run, "*", "output.xml")))
    if not outputs:
        print(f"no output.xml under {run}")
        return 0
    rows, fails, skips, nps, md = [], [], [], [], []
    tot = dict.fromkeys(COLS, 0) | {"time": 0.0}
    for out in outputs:
        group = os.path.basename(os.path.dirname(out))
        v = Collect()
        ExecutionResult(out).visit(v)
        for suite, s in v.suites.items():
            rows.append((group, suite, s))
            for k in tot:
                tot[k] += s[k]
        fails += [(group, *f) for f in v.fails]
        skips += [(group, *f) for f in v.skips]
        nps += [(group, *f) for f in v.not_provided]

    w = max([len(f"{g} / {s}") for g, s, _ in rows] + [20])
    head = f"  {'group / suite':<{w}}  {'pass':>5} {'fail':>5} {'skip':>5} {'n/a':>5} {'n/p':>5} {'time':>8}"
    print()
    print(c("1", "Summary") + f"  ({run})")
    print(c("2", head))
    md += [f"# Test summary: {os.path.basename(run)}", "",
           "| group / suite | pass | fail | skip | n/a | n/p | time |", "|---|---:|---:|---:|---:|---:|---:|"]

    def line(name, s, bold=False):
        n = {k: f"{s[k]:>5}" for k in COLS}
        txt = "  {:<{w}}  {} {} {} {} {} {:>7.1f}s".format(
            name, c("32", n["pass"]), c("31;1", n["fail"]) if s["fail"] else n["fail"],
            c("33", n["skip"]) if s["skip"] else n["skip"], c("2", n["na"]),
            c("35", n["np"]) if s["np"] else n["np"], s["time"], w=w)
        print(c("1", txt) if bold else txt)
        md.append(f"| {name} | {s['pass']} | {s['fail']} | {s['skip']} | {s['na']} | {s['np']} | {s['time']:.1f}s |")

    for g, s, counts in rows:
        line(f"{g} / {s}", counts)
    line("total", tot, bold=True)
    print(c("2", "  n/a = not selected or not applicable for this run (expected); "
                 "n/p = not provided by the core or the datapath; skip = could not be checked (see below)"))

    if fails:
        print("\n" + c("31;1", f"Failed ({len(fails)})"))
        md += ["", f"## Failed ({len(fails)})", ""]
        for g, s, t, m in fails:
            print(f"  {c('31', '✗')} {g} / {s} / {t}\n      {m}")
            md.append(f"- **{g} / {s} / {t}**: {m}")
    if nps:
        # One line per feature: "QER not provided by open5gs v2.7.6: <why>".
        why = {}
        for g, s, t, m in nps:
            why.setdefault(m.split(":", 1)[0], m)
        print("\n" + c("35;1", f"Not provided by the core or the datapath ({len(why)} feature(s), {len(nps)} case(s) skipped)"))
        md += ["", f"## Not provided by the core or the datapath ({len(why)} feature(s), {len(nps)} case(s) skipped)", ""]
        for m in why.values():
            print(f"  {c('35', '–')} {m}")
            md.append(f"- {m}")
    if skips:
        print("\n" + c("33;1", f"Could not check ({len(skips)})"))
        md += ["", f"## Could not check ({len(skips)})", ""]
        for g, s, t, m in skips:
            print(f"  {c('33', '⊘')} {g} / {s} / {t}\n      {m}")
            md.append(f"- {g} / {s} / {t}: {m}")

    extra = sorted(glob.glob(os.path.join(run, "*", "timeline.html")))
    # One report for the whole run, on top of the per-group ones.
    r = subprocess.run([sys.executable, "-m", "robot.rebot", "--name", os.path.basename(run),
                        "--outputdir", run, "--output", "NONE", "--log", "log.html",
                        "--report", "report.html", *outputs],
                       capture_output=True, text=True)
    print()
    if r.returncode in (0, 1) or os.path.exists(os.path.join(run, "report.html")):
        print(f"  Report:   {os.path.join(run, 'report.html')}")
    for t in extra:
        print(f"  Timeline: {t}")
        md += ["", f"Timeline: {os.path.relpath(t, run)}"]
    with open(os.path.join(run, "summary.md"), "w") as f:
        f.write("\n".join(md) + "\n")
    print(f"  Summary:  {os.path.join(run, 'summary.md')}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]) if len(sys.argv) == 2 else (print(__doc__) or 2))
