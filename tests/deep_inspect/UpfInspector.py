# SPDX-License-Identifier: Apache-2.0
"""Robot Framework library behind the deep-inspect suite.

It watches the UPF from three sides while the suite drives the UE:

  wire      tcpdump in a helper container on the host network captures N4
            (PFCP, udp/8805) and N3 (GTP-U, udp/2152); tshark decodes it.
  datapath  bpftool, run inside the UPF container, dumps the eBPF maps that
            hold the per-session state (UE IP lookup, PDRs, FARs, flags).
  UE        nr-cli (UERANSIM) triggers PDU session release / establishment
            and deregistration.

Every action a test triggers is recorded as a step; at the end the library
writes timeline.html, a ladder diagram of each step's messages, next to the
Robot output and keeps the pcap for Wireshark.
"""
import collections
import html
import json
import os
import re
import subprocess
import time

from robot.api import logger

CAPTURE_NAME = "tb-deep-capture"
PCAP = "n4-n3.pcap"
# Non-first IP fragments carry no UDP header: keep them so that large PFCP
# requests (Session Establishment, Modification) can be reassembled.
CAPTURE_FILTER = "udp port 8805 or udp port 2152 or (ip proto 17 and ip[6:2] & 0x1fff != 0)"
FIELDS = ["frame.time_epoch", "ip.src", "ip.dst", "ip.id", "pfcp.msg_type", "pfcp.seqno",
          "pfcp.seid", "pfcp.cause", "pfcp.ie_type", "pfcp.offending_ie", "pfcp.f_teid.teid",
          "pfcp.outer_hdr_creation.teid", "gtp.message",
          "gtp.teid", "gtp.seq_number"]
PFCP_REQUEST_RESPONSE = {1: 2, 3: 4, 5: 6, 7: 8, 9: 10, 12: 13, 14: 15, 50: 51, 52: 53, 54: 55, 56: 57}
# Fallback names; replaced by the dissector's own tables when tshark has them.
PFCP_MSG = {1: "Heartbeat Request", 2: "Heartbeat Response", 5: "Association Setup Request",
            6: "Association Setup Response", 7: "Association Update Request",
            8: "Association Update Response", 9: "Association Release Request",
            10: "Association Release Response", 12: "Node Report Request", 13: "Node Report Response",
            50: "Session Establishment Request", 51: "Session Establishment Response",
            52: "Session Modification Request", 53: "Session Modification Response",
            54: "Session Deletion Request", 55: "Session Deletion Response",
            56: "Session Report Request", 57: "Session Report Response"}
GTP_MSG = {1: "Echo Request", 2: "Echo Response", 26: "Error Indication", 254: "End Marker", 255: "G-PDU"}
PFCP_CAUSE = {1: "Request accepted"}


def _run(cmd, timeout=60, check=False):
    r = subprocess.run(cmd, shell=isinstance(cmd, str), capture_output=True, text=True, timeout=timeout)
    if check and r.returncode != 0:
        raise AssertionError(f"command failed (rc={r.returncode}): {cmd}\n{r.stdout}{r.stderr}")
    return r


def _ints(value):
    out = []
    for v in (value or "").split(","):
        v = v.strip()
        if v:
            try:
                out.append(int(v, 0))
            except ValueError:
                pass
    return out


def _first(value):
    return (value or "").split(",")[0]


def teid_matches(a, b):
    """bpftool prints TEIDs as host-order u32 of network bytes: accept both orders."""
    swapped = int.from_bytes(int(b).to_bytes(4, "little"), "big")
    return int(a) in (int(b), swapped)


class UpfInspector:
    ROBOT_LIBRARY_SCOPE = "SUITE"

    def __init__(self, upf="oai-upf", ue="ue1", dn="oai-ext-dn", gnb="gnb",
                 capture_image="oaisoftwarealliance/trf-gen-cn5g:latest"):
        self.upf, self.ue, self.dn, self.gnb, self.image = upf, ue, dn, gnb, capture_image
        self.outdir = None
        self.steps = []          # [(t, name)]
        self.notes = collections.defaultdict(list)   # step -> [text]
        self.snapshots = []      # [(t, step, {map: {seid: n}})]
        self._bpftool = None
        self._imsi = None
        self._names_loaded = False

    # ------------------------------------------------------------------ wire

    def start_capture(self, outdir):
        self.outdir = os.path.abspath(outdir)
        os.makedirs(self.outdir, exist_ok=True)
        _run(["docker", "rm", "-f", CAPTURE_NAME])
        _run(["docker", "run", "-d", "--name", CAPTURE_NAME,
              "--label", "com.docker.compose.project=testbench",
              "--net", "host", "--cap-add", "NET_RAW", "--cap-add", "NET_ADMIN",
              "-v", f"{self.outdir}:/cap", self.image,
              "tcpdump", "-U", "-Z", "root", "-i", "any", "-s", "0", "-w", f"/cap/{PCAP}", CAPTURE_FILTER],
             check=True)
        for _ in range(20):   # tcpdump is capturing once the file exists
            if os.path.exists(os.path.join(self.outdir, PCAP)):
                break
            time.sleep(0.5)
        time.sleep(1)
        self.mark_step("Start")

    def stop_capture(self):
        if not self.outdir:
            return
        time.sleep(1)
        _run(["docker", "stop", "-t", "5", CAPTURE_NAME])
        # tcpdump wrote as root: hand the files back to the user running the suite.
        _run(["docker", "run", "--rm", "-v", f"{self.outdir}:/cap", self.image,
              "chown", "-R", f"{os.getuid()}:{os.getgid()}", "/cap"])
        _run(["docker", "rm", "-f", CAPTURE_NAME])

    def _tshark(self, *args):
        return _run(["docker", "run", "--rm", "-v", f"{self.outdir}:/cap", self.image,
                     "tshark", "-n", *args], timeout=120)

    def _load_names(self):
        if self._names_loaded:
            return
        self._names_loaded = True
        r = _run(["docker", "run", "--rm", self.image, "tshark", "-G", "values"], timeout=60)
        self.ie_names = {}
        for line in r.stdout.splitlines():
            p = line.split("\t")
            if len(p) < 4 or p[0] != "V":
                continue
            table = {"pfcp.msg_type": PFCP_MSG, "pfcp.cause": PFCP_CAUSE, "gtp.message": GTP_MSG,
                     "pfcp.ie_type": self.ie_names}.get(p[1])
            if table is not None and p[2].isdigit():
                table[int(p[2])] = p[3]

    def packets(self):
        """Decoded PFCP + GTP-U packets, de-duplicated (veth and bridge copies)."""
        path = os.path.join(self.outdir or "", PCAP)
        if not self.outdir or not os.path.exists(path):
            return []
        size = os.path.getsize(path)
        if getattr(self, "_cache", None) and self._cache[0] == size:
            return self._cache[1]
        self._load_names()
        cmd = ["-r", f"/cap/{PCAP}", "-Y", "pfcp or gtp", "-T", "fields", "-E", "separator=|",
               "-E", "occurrence=a", "-E", "aggregator=,"]
        for f in FIELDS:
            cmd += ["-e", f]
        r = self._tshark(*cmd)
        seen, out = set(), []
        for line in r.stdout.splitlines():
            p = line.split("|")
            if len(p) != len(FIELDS):
                continue
            row = dict(zip(FIELDS, p))
            key = (_first(row["ip.src"]), _first(row["ip.dst"]), _first(row["ip.id"]),
                   row["pfcp.seqno"], row["gtp.teid"], row["gtp.seq_number"])
            if key in seen:
                continue
            seen.add(key)
            pkt = {"t": float(row["frame.time_epoch"]), "src": _first(row["ip.src"]),
                   "dst": _first(row["ip.dst"])}
            if row["pfcp.msg_type"]:
                mt = _ints(row["pfcp.msg_type"])[0]
                seids = _ints(row["pfcp.seid"])
                causes = _ints(row["pfcp.cause"])
                pkt.update(proto="PFCP", type=mt, name=PFCP_MSG.get(mt, f"PFCP type {mt}"),
                           seq=(_ints(row["pfcp.seqno"]) or [None])[0],
                           seid=seids[0] if seids and mt not in (1, 2, 5, 6, 7, 8, 9, 10) else None,
                           fseid=seids[1] if len(seids) > 1 else None,
                           cause=causes[0] if causes else None,
                           ies=_ints(row["pfcp.ie_type"]),
                           f_teids=_ints(row["pfcp.f_teid.teid"]),
                           ohc_teids=_ints(row["pfcp.outer_hdr_creation.teid"]),
                           offending=_ints(row["pfcp.offending_ie"]))
            elif row["gtp.message"]:
                mt = _ints(row["gtp.message"])[0]
                pkt.update(proto="GTP-U", type=mt, name=GTP_MSG.get(mt, f"GTP-U type {mt}"),
                           teid=(_ints(row["gtp.teid"]) or [None])[0],
                           seq=(_ints(row["gtp.seq_number"]) or [None])[0])
            else:
                continue
            out.append(pkt)
        out.sort(key=lambda x: x["t"])
        self._cache = (size, out)
        return out

    def ie_name(self, ie):
        self._load_names()
        return self.ie_names.get(int(ie), f"IE {ie}")

    # ----------------------------------------------------------------- steps

    def mark_step(self, name):
        """Start a new step: everything captured from now on belongs to it."""
        self.steps.append((time.time(), name))
        return self.steps[-1][0]

    def note(self, text):
        """Attach a line of findings to the current step (shown in timeline.html)."""
        step = self.steps[-1][1] if self.steps else "Start"
        self.notes[step].append(str(text))
        logger.info(str(text))

    def _since(self, since):
        return float(since) if since not in (None, "", "None") else (self.steps[-1][0] if self.steps else 0)

    def pfcp_messages(self, msg_type=None, since=None, seid=None):
        since = self._since(since)
        msgs = [p for p in self.packets() if p.get("proto") == "PFCP" and p["t"] >= since - 0.05]
        if msg_type not in (None, ""):
            msgs = [p for p in msgs if p["type"] == int(msg_type)]
        if seid not in (None, ""):
            msgs = [p for p in msgs if p.get("seid") == int(seid)]
        return msgs

    def gtp_messages(self, msg_type=None, since=None):
        since = self._since(since)
        msgs = [p for p in self.packets() if p.get("proto") == "GTP-U" and p["t"] >= since - 0.05]
        if msg_type not in (None, ""):
            msgs = [p for p in msgs if p["type"] == int(msg_type)]
        return msgs

    def wait_for_pfcp(self, msg_type, timeout=30, since=None, seid=None):
        """Wait for a PFCP message of this type; returns it. Fails on timeout."""
        deadline = time.time() + float(timeout)
        since = self._since(since)
        while True:
            msgs = self.pfcp_messages(msg_type, since, seid)
            if msgs:
                return msgs[0]
            if time.time() > deadline:
                raise AssertionError(f"no {PFCP_MSG.get(int(msg_type), msg_type)} on N4 within {timeout}s"
                                     + (f" for SEID {seid}" if seid not in (None, "") else ""))
            time.sleep(1)

    def split_gpdus(self, packets):
        """(downlink, uplink) G-PDUs: sent by / sent to the UPF."""
        ips = self.upf_addresses()
        return [p for p in packets if p["src"] in ips], [p for p in packets if p["dst"] in ips]

    def gnb_teids(self, upf_seid=None):
        """TEIDs the SMF told the UPF to put on downlink G-PDUs (Outer Header
        Creation in Session Establishment/Modification Requests)."""
        out = set()
        for p in self.packets():
            if p.get("proto") == "PFCP" and p["type"] in (50, 52) and (upf_seid in (None, "") or
                                                                       p.get("seid") == int(upf_seid)):
                out.update(p.get("ohc_teids", []))
        return sorted(out)

    def any_teid_matches(self, packets, teid):
        """True if one of the G-PDUs carries this TEID (either byte order)."""
        return any(teid_matches(p["teid"], teid) for p in packets)

    def wait_for_gtp(self, msg_type, timeout=10, since=None):
        deadline = time.time() + float(timeout)
        while True:
            msgs = self.gtp_messages(msg_type, since)
            if msgs:
                return msgs[0]
            if time.time() > deadline:
                return None
            time.sleep(1)

    def pfcp_exchange(self, request_type, timeout=30, since=None, seid=None):
        """Wait for a request and its response (same sequence number, reversed
        peers). Returns (request, response); fails if the response is missing or
        its cause is not 'Request accepted'."""
        req = self.wait_for_pfcp(request_type, timeout, since, seid)
        rsp_type = PFCP_REQUEST_RESPONSE[int(request_type)]
        deadline = time.time() + 10
        while True:
            rsp = [p for p in self.pfcp_messages(rsp_type, req["t"])
                   if p["seq"] == req["seq"] and p["src"] == req["dst"]]
            if rsp:
                rsp = rsp[0]
                break
            if time.time() > deadline:
                raise AssertionError(f"{req['name']} (seq {req['seq']}, {req['src']} -> {req['dst']}) "
                                     f"got no {PFCP_MSG.get(rsp_type)}")
            time.sleep(1)
        rtt = (rsp["t"] - req["t"]) * 1000
        cause = "" if rsp["cause"] is None else f", cause {rsp['cause']} ({PFCP_CAUSE.get(rsp['cause'], '?')})"
        self.note(f"{req['name']} {req['src']} -> {req['dst']} answered in {rtt:.1f} ms{cause}")
        if rsp["cause"] not in (None, 1):   # Heartbeat Response has no Cause IE
            off = ", ".join(self.ie_name(i) for i in rsp["offending"]) or "none given"
            raise AssertionError(f"{rsp['name']} rejected: cause {rsp['cause']} "
                                 f"({PFCP_CAUSE.get(rsp['cause'], '?')}), offending IE: {off}")
        return req, rsp

    def count_ies(self, message):
        """{IE name: count} for a decoded PFCP message (top-level and grouped IEs)."""
        c = collections.Counter(self.ie_name(i) for i in message.get("ies", []))
        return dict(c)

    def upf_seids(self):
        """SEIDs the UPF allocated: the F-SEID of its Session Establishment Responses."""
        return {p["fseid"] for p in self.packets()
                if p.get("proto") == "PFCP" and p["type"] == 51 and p.get("fseid") is not None}

    def unanswered_and_rejected(self):
        """Over the whole capture: requests with no response, and responses whose
        cause is not 'Request accepted'. Returns (unanswered, rejected, latency,
        peer_errors): a peer error is a request for a SEID the UPF never
        allocated, correctly answered 'Session context not found' (65)."""
        msgs = [p for p in self.packets() if p.get("proto") == "PFCP"]
        end = msgs[-1]["t"] if msgs else 0
        unanswered, rejected, peer_errors = [], [], []
        latency = collections.defaultdict(list)
        upf_seids = self.upf_seids()
        requests = {(p["seq"], p["src"]): p for p in msgs if p["type"] in PFCP_REQUEST_RESPONSE}
        for req in msgs:
            rt = PFCP_REQUEST_RESPONSE.get(req["type"])
            if rt is None:
                if req.get("cause") not in (None, 1):
                    asked = requests.get((req["seq"], req["dst"]))
                    if (req["cause"] == 65 and asked is not None
                            and (asked.get("seid") or 0) not in upf_seids):
                        peer_errors.append({**req, "request_seid": asked.get("seid")})
                    else:
                        rejected.append(req)
                continue
            rsp = next((p for p in msgs if p["type"] == rt and p["seq"] == req["seq"]
                        and p["src"] == req["dst"] and p["t"] >= req["t"]), None)
            if rsp is None:
                if end - req["t"] > 5:   # still in flight at the end is not a miss
                    unanswered.append(req)
            else:
                latency[req["name"]].append((rsp["t"] - req["t"]) * 1000)
        return unanswered, rejected, dict(latency), peer_errors

    # --------------------------------------------------------------- datapath

    def _bpf(self, *args):
        if self._bpftool is None:
            r = _run(["docker", "exec", self.upf, "sh", "-c",
                      "command -v bpftool || ls /openair-upf/bin/bpftool"])
            if r.returncode != 0 or not r.stdout.strip():
                raise AssertionError(f"bpftool not found in {self.upf}")
            self._bpftool = r.stdout.strip().splitlines()[0]
        return _run(["docker", "exec", self.upf, self._bpftool, *args], timeout=60)

    def bpf_map(self, name):
        """Dump an eBPF map by its full name (the kernel keeps 15 characters)."""
        r = self._bpf("map", "dump", "name", name[:15], "-j")
        if r.returncode != 0:
            raise AssertionError(f"cannot dump BPF map {name}: {r.stderr.strip() or r.stdout.strip()}")
        return [e.get("formatted", e) for e in json.loads(r.stdout or "[]")]

    @staticmethod
    def _seid_of(entry):
        k, v = entry.get("key"), entry.get("value")
        if isinstance(k, dict) and "seid" in k:
            return k["seid"]
        if isinstance(v, dict) and "seid" in v:
            return v["seid"]
        return k if isinstance(k, int) else None

    SESSION_MAPS = ["session_by_ue_ip_map", "pdrs_per_session_map", "rules_match_pdr_map",
                    "session_rules_enabled_map"]

    def map_snapshot(self, label=None):
        """{map: {seid: entries}} for the per-session maps; recorded for the report."""
        snap = {}
        for m in self.SESSION_MAPS:
            try:
                c = collections.Counter(self._seid_of(e) for e in self.bpf_map(m))
                snap[m] = {str(k): n for k, n in sorted(c.items(), key=lambda x: str(x[0]))}
            except AssertionError as e:
                snap[m] = {"error": str(e)}
        step = label or (self.steps[-1][1] if self.steps else "Start")
        self.snapshots.append((time.time(), step, snap))
        logger.info(f"BPF maps ({step}): {json.dumps(snap)}")
        return snap

    def seids_in_maps(self):
        snap = self.map_snapshot()
        return sorted({int(s) for m in snap.values() for s in m if s.isdigit()})

    def ue_ip_entry(self, ue_ip):
        """session_by_ue_ip_map value for this UE IP, or None."""
        want = [int(x) for x in ue_ip.split(".")]
        for e in self.bpf_map("session_by_ue_ip_map"):
            k = e.get("key")
            if isinstance(k, int):
                b = list(k.to_bytes(4, "little"))
                if b == want or b[::-1] == want:
                    return e.get("value")
        return None

    def session_flags(self, seid):
        for e in self.bpf_map("session_rules_enabled_map"):
            if self._seid_of(e) == int(seid):
                return e.get("value")
        return None

    # --------------------------------------------------------------------- UE

    def _nr(self, command, timeout=20):
        if self._imsi is None:
            r = _run(["docker", "exec", self.ue, "nr-cli", "--dump"], check=True)
            self._imsi = r.stdout.split()[0]
        r = _run(["docker", "exec", self.ue, "nr-cli", self._imsi, "-e", command], timeout=timeout)
        logger.info(f"nr-cli {command}: {r.stdout.strip()} {r.stderr.strip()}")
        return r

    def ue_sessions(self):
        """PDU sessions from nr-cli ps-list: [{id, state, address, sst, sd, apn}]."""
        r = self._nr("ps-list")
        out, cur = [], None
        for line in r.stdout.splitlines():
            m = re.match(r"PDU Session(\d+):", line.strip())
            if m:
                cur = {"id": int(m.group(1))}
                out.append(cur)
                continue
            m = re.match(r"\s*(state|address|apn|sst|sd):\s*(\S*)", line)
            if m and cur is not None:
                cur[m.group(1)] = m.group(2)
        return out

    def active_sessions(self):
        return [s for s in self.ue_sessions() if s.get("state") == "PS-ACTIVE" and s.get("address") not in (None, "", "null")]

    def wait_for_active_session(self, timeout=60, exclude=None):
        """Wait until the UE has an active PDU session (not one of `exclude` ids)."""
        exclude = {int(x) for x in (exclude or [])}
        deadline = time.time() + float(timeout)
        while True:
            try:
                s = [x for x in self.active_sessions() if x["id"] not in exclude]
            except (AssertionError, subprocess.SubprocessError):
                s = []
            if s:
                return s[0]
            if time.time() > deadline:
                raise AssertionError(f"UE has no active PDU session after {timeout}s")
            time.sleep(2)

    def release_pdu_session(self, psi):
        self._nr(f"ps-release {int(psi)}")

    def release_all_pdu_sessions(self):
        self._nr("ps-release-all")

    def establish_pdu_session_like(self, session):
        """Request one more PDU session with the same slice and DNN as `session`."""
        cmd = "ps-establish IPv4"
        if session.get("sst"):
            cmd += f" --sst {int(session['sst'], 0)}"
        if session.get("sd") and int(session["sd"], 0):
            cmd += f" --sd {int(session['sd'], 0)}"
        if session.get("apn"):
            cmd += f" --dnn {session['apn']}"
        self._nr(cmd)

    def deregister_ue(self):
        self._nr("deregister switch-off")

    def restart_container(self, name, timeout=120):
        _run(["docker", "restart", name], timeout=timeout, check=True)

    def container_restarts(self, name):
        r = _run(["docker", "inspect", "-f", "{{.RestartCount}} {{.State.Status}}", name])
        return r.stdout.strip()

    # ------------------------------------------------------------- data plane

    def ping_ue(self, ue_ip, count=3):
        """Ping the UE from the DN; returns the number of replies."""
        r = _run(["docker", "exec", self.dn, "ping", "-c", str(count), "-W", "1", "-i", "0.3", ue_ip], timeout=30)
        m = re.search(r"(\d+) received", r.stdout)
        return int(m.group(1)) if m else 0

    def send_udp(self, container, dst_ip, dst_port, payload_hex):
        """Send one UDP datagram (hex payload) from a container, via bash /dev/udp."""
        esc = "".join(f"\\x{payload_hex[i:i + 2]}" for i in range(0, len(payload_hex), 2))
        _run(["docker", "exec", container, "bash", "-c",
              f"printf '{esc}' > /dev/udp/{dst_ip}/{int(dst_port)}"], check=True)

    @staticmethod
    def gtp_echo_request(seq=0x4242):
        """GTP-U Echo Request: version 1, PT=1, S=1, TEID 0, with a sequence number."""
        return "32" "01" "0004" "00000000" + f"{seq:04x}" + "00" "00"

    @staticmethod
    def gtp_gpdu(teid, src_ip, dst_ip):
        """G-PDU carrying an ICMP echo request, with valid checksums."""
        def csum(b):
            s = sum((b[i] << 8) + (b[i + 1] if i + 1 < len(b) else 0) for i in range(0, len(b), 2))
            while s >> 16:
                s = (s & 0xFFFF) + (s >> 16)
            return (~s) & 0xFFFF
        icmp = bytearray(b"\x08\x00\x00\x00\x13\x37\x00\x01" + b"deep-inspect")
        icmp[2:4] = csum(icmp).to_bytes(2, "big")
        ip = bytearray(b"\x45\x00" + (20 + len(icmp)).to_bytes(2, "big") + b"\x00\x01\x00\x00\x40\x01\x00\x00"
                       + bytes(int(x) for x in src_ip.split(".")) + bytes(int(x) for x in dst_ip.split(".")))
        ip[10:12] = csum(ip).to_bytes(2, "big")
        inner = bytes(ip + icmp)
        gtp = b"\x30\xff" + len(inner).to_bytes(2, "big") + int(teid).to_bytes(4, "big")
        return (gtp + inner).hex()

    # ----------------------------------------------------------------- report

    def write_report(self, title="deep-inspect"):
        """Write timeline.html (ladder diagram per step) and interactions.json."""
        if not self.outdir:
            return None
        pkts = self.packets()
        steps = self.steps or [(0, "Start")]
        bounds = [(t, name, steps[i + 1][0] if i + 1 < len(steps) else float("inf"))
                  for i, (t, name) in enumerate(steps)]
        t0 = steps[0][0]
        unanswered, rejected, latency, peer_errors = self.unanswered_and_rejected()
        upf_ips = self.upf_addresses()

        rows = []
        for t, name, end in bounds:
            sel = [p for p in pkts if t <= p["t"] < end]
            rows.append(f'<tr class="step"><td colspan="4">{html.escape(name)}'
                        f'<span class="when">+{t - t0:.1f}s</span></td></tr>')
            for n in self.notes.get(name, []):
                rows.append(f'<tr class="note"><td colspan="4">{html.escape(n)}</td></tr>')
            gpdu = collections.Counter()
            for p in sel:
                if p["proto"] == "GTP-U" and p["type"] == 255:
                    gpdu[(p["src"], p["dst"], p["teid"])] += 1
                    continue
                bad = p["proto"] == "PFCP" and p.get("cause") not in (None, 1)
                label = p["name"]
                if p.get("seid") is not None:
                    label += f" · SEID {p['seid']}"
                if p.get("teid") is not None and p["proto"] == "GTP-U":
                    label += f" · TEID {p['teid']:#x}"
                if p.get("cause") is not None:
                    label += f" · cause {p['cause']}"
                ies = ""
                if p["proto"] == "PFCP" and p["type"] in (50, 52, 56):
                    c = self.count_ies(p)
                    keep = {k: v for k, v in c.items() if re.match(r"(Create|Update|Remove) |Usage Report|Downlink Data", k)}
                    ies = ", ".join(f"{v}× {k}" for k, v in sorted(keep.items()))
                rows.append(self._arrow_row(p["t"] - t0, p["proto"], p["src"] in upf_ips, label, ies, bad))
            for (s, d, teid), n in gpdu.items():
                rows.append(self._arrow_row(None, "GTP-U", s in upf_ips,
                                            f"{n}× G-PDU {s} → {d} · TEID {teid:#x}", "", False, dim=True))
            snap = next((sn for ts, st, sn in reversed(self.snapshots) if st == name), None)
            if snap:
                txt = "; ".join(f"{m.replace('_map', '')}: " + (", ".join(f"SEID {k}×{v}" for k, v in s.items()) or "empty")
                                for m, s in snap.items())
                rows.append(f'<tr class="maps"><td colspan="4">eBPF maps → {html.escape(txt)}</td></tr>')

        lat = "".join(f"<tr><td>{html.escape(k)}</td><td>{len(v)}</td><td>{sum(v) / len(v):.1f}</td>"
                      f"<td>{max(v):.1f}</td></tr>" for k, v in sorted(latency.items()))
        problems = "".join(f"<li>unanswered: {html.escape(p['name'])} seq {p['seq']} {p['src']} → {p['dst']}</li>"
                           for p in unanswered)
        problems += "".join(f"<li>rejected: {html.escape(p['name'])} cause {p['cause']}</li>" for p in rejected)
        problems += "".join(f"<li>peer error: request for SEID {p['request_seid']} that the UPF never allocated "
                            f"(answered cause {p['cause']}, correct)</li>" for p in peer_errors)
        doc = REPORT_TEMPLATE.format(title=html.escape(title), rows="\n".join(rows), lat=lat,
                                     problems=problems or "<li>none</li>", pcap=PCAP,
                                     n_pfcp=sum(1 for p in pkts if p["proto"] == "PFCP"),
                                     n_gtp=sum(1 for p in pkts if p["proto"] == "GTP-U"))
        path = os.path.join(self.outdir, "timeline.html")
        with open(path, "w") as f:
            f.write(doc)
        with open(os.path.join(self.outdir, "interactions.json"), "w") as f:
            json.dump({"steps": [{"t": t, "name": n, "notes": self.notes.get(n, [])} for t, n in steps],
                       "packets": [p for p in pkts if not (p["proto"] == "GTP-U" and p["type"] == 255)],
                       "map_snapshots": [{"t": t, "step": s, "maps": m} for t, s, m in self.snapshots],
                       "latency_ms": latency}, f, indent=1)
        logger.info(f'Interaction timeline: <a href="timeline.html">timeline.html</a> · '
                    f'capture: <a href="{PCAP}">{PCAP}</a>', html=True)
        return path

    def upf_addresses(self):
        """IPv4 addresses of the UPF side (all host addresses: network_mode host)."""
        r = _run(["docker", "exec", self.upf, "sh", "-c", "ip -4 -o addr show 2>/dev/null || hostname -I"])
        return set(re.findall(r"inet (\d+\.\d+\.\d+\.\d+)", r.stdout)) or set(r.stdout.split())

    @staticmethod
    def _arrow_row(t, proto, from_upf, label, ies, bad, dim=False):
        """One ladder row. PFCP runs between the control-plane lane and the UPF,
        GTP-U between the UPF and the N3 lane."""
        cls = "bad" if bad else ("dim" if dim else "")
        if proto == "PFCP":
            d = "l" if from_upf else "r"
        else:
            d = "r" if from_upf else "l"
        arrow = "→" if d == "r" else "←"
        msg = (f'<td class="msg {cls}" colspan="2"><div class="arr {d}"><span>{arrow} {html.escape(label)}</span></div>'
               + (f'<div class="ies">{html.escape(ies)}</div>' if ies else "") + "</td>")
        t = f'<td class="t">{"+%.2fs" % t if t is not None else ""}</td>'
        return f"<tr>{t}{msg}<td></td></tr>" if proto == "PFCP" else f"<tr>{t}<td></td>{msg}</tr>"


REPORT_TEMPLATE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title} timeline</title>
<style>
:root {{ --bg:#fff; --fg:#1b1f24; --muted:#6a737d; --line:#d0d7de; --step:#f3f5f8; --bad:#c62828; --ok:#1a7f37; --accent:#0969da; }}
@media (prefers-color-scheme: dark) {{ :root {{ --bg:#0d1117; --fg:#e6edf3; --muted:#8b949e; --line:#30363d; --step:#161b22; --bad:#ff7b72; --ok:#3fb950; --accent:#58a6ff; }} }}
body {{ background:var(--bg); color:var(--fg); font:14px/1.45 system-ui,sans-serif; margin:24px auto; max-width:1100px; padding:0 16px; }}
h1 {{ font-size:20px; margin:0 0 4px }} .sub {{ color:var(--muted); margin-bottom:20px }}
table {{ border-collapse:collapse; width:100% }}
th {{ text-align:center; padding:6px; border-bottom:2px solid var(--line); font-weight:600 }}
td {{ padding:3px 6px; vertical-align:top }}
td.t {{ color:var(--muted); font:12px ui-monospace,monospace; white-space:nowrap; width:70px }}
tr.step td {{ background:var(--step); font-weight:600; padding:8px 6px; border-top:1px solid var(--line) }}
.when {{ color:var(--muted); font-weight:400; margin-left:8px; font-size:12px }}
tr.note td, tr.maps td {{ color:var(--muted); font-size:12px; padding-left:76px }}
td.msg .arr {{ border-bottom:2px solid var(--accent); position:relative; font-size:13px; text-align:center }}
td.msg .arr.r::after {{ content:""; position:absolute; right:-1px; bottom:-6px; border:5px solid transparent; border-left:8px solid var(--accent) }}
td.msg .arr.l::before {{ content:""; position:absolute; left:-1px; bottom:-6px; border:5px solid transparent; border-right:8px solid var(--accent) }}
td.msg.bad .arr {{ border-color:var(--bad); color:var(--bad) }}
td.msg.dim .arr {{ border-bottom-style:dashed; color:var(--muted) }}
.ies {{ color:var(--muted); font-size:11px; text-align:center }}
.cards {{ display:flex; gap:24px; flex-wrap:wrap; margin:24px 0 }} .cards > div {{ flex:1 1 300px }}
.cards td, .cards th {{ border-bottom:1px solid var(--line); text-align:left }}
a {{ color:var(--accent) }}
</style></head><body>
<h1>{title} — UPF interaction timeline</h1>
<div class="sub">{n_pfcp} PFCP and {n_gtp} GTP-U packets captured on N4/N3 · full capture: <a href="{pcap}">{pcap}</a> (open in Wireshark)</div>
<table>
<thead><tr><th></th><th>Control plane (SMF · N4 peer)</th><th>UPF</th><th>N3 (gNB · DN probe)</th></tr></thead>
<tbody>
{rows}
</tbody></table>
<div class="cards">
<div><h2>PFCP response time (ms)</h2><table><tr><th>Request</th><th>n</th><th>avg</th><th>max</th></tr>{lat}</table></div>
<div><h2>Protocol problems</h2><ul>{problems}</ul></div>
</div>
</body></html>
"""
