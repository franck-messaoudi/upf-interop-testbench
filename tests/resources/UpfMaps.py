# SPDX-License-Identifier: Apache-2.0
"""What the core's SMF installed in the UPF, read from the UPF's eBPF maps.

Used to tell "the core does not provide this feature" from "the UPF broke it":
with a feature enabled in the UPF, session_rules_enabled_map holds, for each
PFCP session, a u32 bitmask of the rule types the SMF created (bit 0 QER,
bit 1 URR, bit 2 BAR, bit 3 MAR: rules_enabled_flags.h in the UPF; the map's
BTF type is a 4 x u8 struct, but the kernel and user space both use the
bitmask), and
m_framed_route_mapping holds the framed routes the SMF sent. A zero there
means the core never asked the UPF for the feature.

The simple-switch datapath has no eBPF maps: there the same answer comes from
the UPF log, which prints every rule a PDR links to ("Linked QER: 1") and every
framed route it installs ("framed routing ip: 192.168.128.0/24").
"""
import re
import json
import subprocess

from robot.api import logger

ROBOT_LIBRARY_SCOPE = "GLOBAL"

# Kernel map names are cut to 15 characters.
RULES_MAP = "session_rules_enabled_map"[:15]
FRAMED_MAP = "m_framed_route_mapping"[:15]
# The BTF struct fields, in byte order: together they are the u32 bitmask.
FLAGS = ["qer_enabled", "urr_enabled", "bar_enabled", "mar_enabled"]
RULE_BIT = {"QER": 1 << 0, "URR": 1 << 1, "BAR": 1 << 2, "MAR": 1 << 3}


class MapUnavailable(Exception):
    """The map could not be read: the check cannot be made (a skip, not a 'not provided')."""


def _bpftool(container):
    r = subprocess.run(["docker", "exec", container, "sh", "-c",
                        "command -v bpftool || ls /openair-upf/bin/bpftool"],
                       capture_output=True, text=True)
    path = r.stdout.strip().splitlines()[:1]
    if r.returncode or not path:
        raise MapUnavailable(f"bpftool not found in {container}")
    return path[0]


def _dump(container, name):
    r = subprocess.run(["docker", "exec", container, _bpftool(container), "-j", "map", "dump", "name", name],
                       capture_output=True, text=True)
    if r.returncode:
        raise MapUnavailable(f"cannot dump {name} in {container}: {(r.stderr or r.stdout).strip()}")
    return json.loads(r.stdout or "[]")


def _mask(entry):
    """The rules_enabled bitmask of one session_rules_enabled_map entry."""
    raw = entry.get("value")
    if isinstance(raw, list) and raw:                            # raw bytes, little-endian
        return int.from_bytes(bytes(int(b, 16) for b in raw[:4]), "little")
    f = entry.get("formatted", {}).get("value", {})              # BTF struct: one byte per field
    return sum((int(f.get(k, 0)) & 0xFF) << (8 * i) for i, k in enumerate(FLAGS))


def _log_rule_count(feature, container):
    r = subprocess.run(["docker", "logs", container], capture_output=True, text=True)
    if r.returncode:
        raise MapUnavailable(f"cannot read the logs of {container}: {r.stderr.strip()}")
    log = r.stdout + r.stderr
    if feature == "FR":
        pat = r"framed routing ip: \S+"
    else:
        pat = rf"Linked {feature}: \d+|pfcp_session::add\({feature.lower()}\)"
    n = len(re.findall(pat, log))
    logger.info(f"{container} log: {n} line(s) matching {pat!r}")
    return n


def session_rule_count(feature, container="oai-upf", datapath="ebpf"):
    """Number of <feature> rules the SMF installed.

    feature: QER, URR, BAR, MAR or FR. On the eBPF datapath, the number of
    live sessions whose bitmask has the feature (FR: framed routes in the map); on the others, counted in the UPF log since it
    started. Raises MapUnavailable when the source cannot be read.
    """
    feature = feature.upper()
    if datapath != "ebpf":
        return _log_rule_count(feature, container)
    if feature == "FR":
        n = len(_dump(container, FRAMED_MAP))
        logger.info(f"{FRAMED_MAP}: {n} framed route(s)")
        return n
    if feature not in RULE_BIT:
        raise ValueError(f"no session rule flag for {feature}")
    entries = _dump(container, RULES_MAP)
    if not entries:
        raise MapUnavailable(f"{RULES_MAP} is empty: no PFCP session to inspect")
    masks = [_mask(e) for e in entries]
    n = sum(1 for m in masks if m & RULE_BIT[feature])
    logger.info(f"{RULES_MAP}: masks {[hex(m) for m in masks]}: {n} session(s) with {feature}")
    return n
