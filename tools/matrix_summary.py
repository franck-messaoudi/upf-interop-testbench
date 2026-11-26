#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Conclusion of ./testbench full-matrix.

Reads <matrix-dir>/runs.tsv (core, version, datapath, features, rc, results dir), then
every output.xml of each run, and prints:

  1. one line per run: pass / fail / skip / n/a / n/p and the verdict;
  2. a feature grid, one row per core version: for each UPF feature, whether
     it passed, failed, or is not provided by that core;
  3. the conclusion: which core versions do not provide which feature (and
     why), the failures, and what could not be checked.

The same content goes to <matrix-dir>/summary.md.

usage: matrix_summary.py <matrix-dir>
"""
import csv
import glob
import os
import re
import sys

from robot.api import ExecutionResult, ResultVisitor

NOT_SELECTED = re.compile(r"not selected for this run|not applicable", re.I)
NOT_PROVIDED = re.compile(r"\bnot provided by\b", re.I)
FEATURES = [("qer", "QER"), ("urr", "URR"), ("bar", "BAR"), ("mar", "MAR"), ("fr", "FR"), ("ethernet", "ETH")]
TTY = sys.stdout.isatty()


def c(code, s):
    return f"\033[{code}m{s}\033[0m" if TTY else s


def status(test):
    """pass / fail / na / np / skip for one test."""
    if test.status == "PASS":
        return "pass"
    if test.status == "FAIL":
        return "fail"
    msg = test.message or ""
    if NOT_SELECTED.search(msg):
        return "na"
    if NOT_PROVIDED.search(msg):
        return "np"
    return "skip"


def reason(test):
    lines = [l.strip() for l in (test.message or "").splitlines() if l.strip()]
    for l in lines:
        if NOT_PROVIDED.search(l):
            return l
    return lines[-1] if lines else ""


class Collect(ResultVisitor):
    def __init__(self):
        self.tests = []          # (suite, name, status, reason, feature or None)

    def visit_test(self, test):
        tags = {t.lower() for t in test.tags}
        feat = next((name for tag, name in FEATURES if tag in tags), None)
        self.tests.append((test.parent.name, test.name, status(test), reason(test), feat))


def feature_cell(results):
    """One grid cell from the statuses of a feature's cases in a core version."""
    st = {s for s, _ in results} - {"na"}
    if not st:
        return "—"
    if "fail" in st:
        return "FAIL"
    if "np" in st:
        return "UPF ok, n/p" if "pass" in st else "n/p"
    if "pass" in st:
        return "PASS" if "skip" not in st else "PASS*"
    return "skip"


def colour(cell):
    return {"FAIL": "31;1", "PASS": "32", "PASS*": "32", "n/p": "35", "UPF ok, n/p": "35",
            "skip": "33", "DEPLOY FAIL": "31"}.get(cell, "2")


def versions_text(core, versions, all_versions):
    if len(versions) == len(all_versions) and len(all_versions) > 1:
        return f"{core} (all {len(all_versions)} versions)"
    return f"{core} " + ", ".join(versions)


def main(mdir):
    with open(os.path.join(mdir, "runs.tsv")) as f:
        runs = list(csv.DictReader(f, delimiter="\t"))
    if not runs:
        print("no runs recorded")
        return 1

    md = [f"# Full test matrix: {os.path.basename(mdir)}", ""]
    out = []

    def emit(term, text=None):
        out.append(term)
        md.append(term if text is None else text)

    # ---- 1. runs --------------------------------------------------------------
    grid = {}            # (core, version, datapath) -> {feature: [(status, reason)]}
    order = []           # (core, version, datapath) in run order
    deploy_failed = set()
    failures, skips, not_provided = [], [], {}
    run_rows = []
    totals = dict.fromkeys(("pass", "fail", "skip", "na", "np"), 0)
    for r in runs:
        r["datapath"] = r.get("datapath") or "ebpf"
        key = (r["core"], r["version"], r["datapath"])
        if key not in grid:
            grid[key] = {name: [] for _, name in FEATURES}
            order.append(key)
        counts = dict.fromkeys(totals, 0)
        if r["rc"] == "3" or not r["results"] or r["results"].endswith("_deploy-failed"):
            deploy_failed.add(key)
            run_rows.append((r, counts, "DEPLOY FAIL"))
            continue
        v = Collect()
        for x in sorted(glob.glob(os.path.join(r["results"], "*", "output.xml"))):
            ExecutionResult(x).visit(v)
        for suite, name, st, why, feat in v.tests:
            counts[st] += 1
            if feat:
                grid[key][feat].append((st, why))
            where = f"{r['core']} {r['version']} {r['datapath']} [{r['features']}] / {suite} / {name}"
            if st == "fail":
                failures.append((where, why))
            elif st == "skip":
                skips.append((where, why))
            elif st == "np" and feat:
                not_provided.setdefault(feat, {}).setdefault(f"{r['core']} [{r['datapath']}]", {}).setdefault(r["version"], why)
        for k in totals:
            totals[k] += counts[k]
        verdict = "FAIL" if counts["fail"] or r["rc"] not in ("0", "") else "PASS"
        run_rows.append((r, counts, verdict))

    w = max(len(f"{r['core']} {r['version']} {r['datapath']}  {r['features']}") for r in runs) + 2
    head = f"  {'core version datapath  features':<{w}} {'pass':>5} {'fail':>5} {'skip':>5} {'n/a':>5} {'n/p':>5}  result"
    emit(c("1", "Runs"), "## Runs")
    emit(c("2", head), "| core | version | datapath | features | pass | fail | skip | n/a | n/p | result |")
    md.append("|---|---|---|---|---:|---:|---:|---:|---:|---|")
    for r, n, verdict in run_rows:
        label = f"{r['core']} {r['version']} {r['datapath']}  {r['features']}"
        out.append(f"  {label:<{w}} {n['pass']:>5} {n['fail']:>5} {n['skip']:>5} {n['na']:>5} {n['np']:>5}  "
                   + c(colour(verdict), verdict))
        md.append(f"| {r['core']} | {r['version']} | {r['datapath']} | {r['features']} | {n['pass']} | {n['fail']} | "
                  f"{n['skip']} | {n['na']} | {n['np']} | {verdict} |")

    # ---- 2. feature grid --------------------------------------------------------
    names = [name for _, name in FEATURES]
    cw = 13
    emit("", "")
    emit(c("1", "Features per core version and datapath"), "## Features per core version and datapath")
    emit(c("2", f"  {'core version datapath':<32}" + "".join(f"{n:<{cw}}" for n in names)),
         "| core | version | datapath | " + " | ".join(names) + " |")
    md.append("|---|---|---|" + "---|" * len(names))
    for key in order:
        if key in deploy_failed and not any(grid[key].values()):
            cells = ["DEPLOY FAIL"] * len(names)
        else:
            cells = [feature_cell(grid[key][n]) for n in names]
        out.append(f"  {' '.join(key):<32}" + "".join(c(colour(x), f"{x:<{cw}}") for x in cells))
        md.append(f"| {key[0]} | {key[1]} | {key[2]} | " + " | ".join(cells) + " |")
    legend = ("PASS = every case passed, the core installed the rules; UPF ok, n/p = the UPF side "
              "passed but the core never installed the rules; n/p = not provided by the core or the datapath; "
              "PASS* = passed, some cases could not be checked; — = no case")
    emit(c("2", "  " + legend), "\n" + legend)

    # ---- 3. conclusion --------------------------------------------------------
    all_versions = {}
    for core, version, dp in order:
        all_versions.setdefault(f"{core} [{dp}]", []).append(version)
    ok = len(runs) - len(deploy_failed)
    emit("", "")
    emit(c("1", "Conclusion"), "## Conclusion")
    emit(f"  {len(order)} core version x datapath combinations, {len(runs)} runs ({len(deploy_failed)} did not deploy, {ok} ran): "
         f"{totals['pass']} passed, {totals['fail']} failed, {totals['skip']} could not be checked, "
         f"{totals['np']} not provided by the core or the datapath, {totals['na']} n/a.",
         f"{len(order)} core version x datapath combinations, {len(runs)} runs ({len(deploy_failed)} did not deploy, {ok} ran): "
         f"**{totals['pass']} passed, {totals['fail']} failed**, {totals['skip']} could not be checked, "
         f"{totals['np']} not provided by the core or the datapath, {totals['na']} n/a.")

    if not_provided:
        emit("", "")
        emit(c("35;1", "  Not provided by the core or the datapath (these cases were skipped):"),
             "### Not provided by the core or the datapath (these cases were skipped)")
        for feat in names:
            if feat not in not_provided:
                continue
            by_reason = {}       # same reason on several cores -> one line
            for core, vers in not_provided[feat].items():
                for version, why in vers.items():
                    why = why.split(":", 1)[1].strip() if ":" in why else why
                    by_reason.setdefault(why, {}).setdefault(core, []).append(version)
            for why, cores in by_reason.items():
                where = ", ".join(versions_text(core, vs, all_versions[core]) for core, vs in cores.items())
                text = f"{feat}: {where} - {why}"
                emit(f"    {c('35', '–')} {text}", f"- {text}")
        ran = {f: [feature_cell(grid[k][f]) for k in order if feature_cell(grid[k][f]) != "—"] for f in names}
        provided_everywhere = [f for f in names if f not in not_provided and ran[f]
                               and all(x in ("PASS", "PASS*", "FAIL") for x in ran[f])]
        if provided_everywhere:
            emit(f"    provided wherever it ran: {', '.join(provided_everywhere)}",
                 f"- Provided wherever it ran: {', '.join(provided_everywhere)}")

    if deploy_failed:
        emit("", "")
        emit(c("31;1", "  Did not deploy (no test ran; container logs in results/*_deploy-failed/):"),
             "### Did not deploy")
        for key in order:
            if key in deploy_failed:
                emit(f"    {c('31', '✗')} {' '.join(key)}", f"- {' '.join(key)}")

    if failures:
        emit("", "")
        emit(c("31;1", f"  Failed ({len(failures)}):"), f"### Failed ({len(failures)})")
        for where, why in failures:
            emit(f"    {c('31', '✗')} {where}\n        {why}", f"- **{where}**: {why}")

    if skips:
        emit("", "")
        emit(c("33;1", f"  Could not check ({len(skips)}):"), f"### Could not check ({len(skips)})")
        for where, why in skips:
            emit(f"    {c('33', '⊘')} {where}\n        {why}", f"- {where}: {why}")

    print()
    print(c("1", "Full matrix") + f"  ({mdir})")
    print("\n".join(out))
    with open(os.path.join(mdir, "summary.md"), "w") as f:
        f.write("\n".join(md) + "\n")
    print(f"\n  Summary:  {os.path.join(mdir, 'summary.md')}")
    print(f"  Per run:  the results/ folder in each line of {os.path.join(mdir, 'runs.tsv')}")
    return 1 if failures or deploy_failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]) if len(sys.argv) == 2 else (print(__doc__) or 2))
