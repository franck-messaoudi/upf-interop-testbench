# UPF Interop Testbench

Test the [OAI UPF](https://github.com/openairinterface/oai-cn5g-upf), in each
of its datapaths (**eBPF/XDP** and **simple-switch**), against several 5G
cores, **OAI-CN5G, open5gs and free5gc**, at many versions, plus deeper checks
that only the OAI core can drive.

One command deploys a core, swaps its UPF for the OAI UPF, attaches a gNB and a
UE, and runs the Robot Framework suites:

```sh
./testbench run open5gs v2.7.6 --features qer
./testbench run open5gs v2.7.6 --features qer --datapath simple-switch
```

No upstream code is vendored: every core runs from its published images, with a
few config files kept here.

---

## Quick start

**Needs:** Linux, Docker with Compose v2.20+, Python 3.10+, `openssl`, and an
OAI UPF image (the same image runs both datapaths).

```sh
pip install -r requirements.txt

./testbench                             # interactive menu: pick core, version, features, tests
```

**Which UPF is tested.** The UPF service reads its image from `UPF_IMAGE`
(`cores/<core>/compose.yaml`: `image: ${UPF_IMAGE:-oaisoftwarealliance/oai-upf:develop}`),
so you never edit a compose file. Name the image for each run:

```sh
./testbench run oai --features fr --upf-image oaisoftwarealliance/oai-upf:fr   # this command only
export UPF_IMAGE=oaisoftwarealliance/oai-upf:fr                                # this terminal
```

Menu entry `i` does the same. A running stack keeps the image it was deployed
with: to test another tag, run `./testbench down` and deploy again. Step by
step: [docs/howto-test-a-upf-image.md](docs/howto-test-a-upf-image.md).

The menu covers everything below: single-core runs (with a version picker and a
feature prompt), multi-UE Poisson traffic (shared or per-UE gNB, quick and
stress presets), the per-core and full matrices, the N4 and code-quality
suites, and result browsing. Each entry calls one of these commands, which can
also be run directly (scripts, CI):

```sh
./testbench list                        # cores, versions, suites, features
./testbench run oai                     # deploy, test, tear down
./testbench run free5gc v4.2.0 --features qer
./testbench matrix open5gs              # every supported open5gs version
./testbench full-matrix                 # every suite x every feature x every core and version
```

Or step by step:

```sh
./testbench up oai --features qer,urr   # deploy and leave it running
./testbench test                        # interop + features (+ OAI-only suites on OAI)
./testbench test interop                # just one group
./testbench down
```

Reports land in `results/<timestamp>_<core>-<version>/`: one `report.html` and
`log.html` for the whole run, one per group under `<group>/`, and `summary.md`.
Every `test` ends with a summary table in the terminal: pass / fail / skip /
n/a / n/p per suite, where **n/a** is a case whose feature was not selected for
the run (expected), **n/p** a case of a selected feature that the core does
not provide, and **skip** a case that could not check what it wanted to (a
coverage gap). Failures, not-provided features and skips are listed with their
reason.

---

## What is tested

The system under test is **always the OAI UPF**. What changes is the core around it.

| Group | Question | Cores | How to run |
|---|---|---|---|
| **A. interop** | Does the UPF work with *this* vendor's core at *this* version? | all | `./testbench test interop` |
| **B. features** | Is *this UPF feature* really active in the datapath, and does the core use it? | all | `./testbench test features` |
| **G. datapath** | Are *this datapath's* internals right (eBPF maps and `tc`; simple-switch `tun0` and routes)? | all | `./testbench test datapath` |
| **B'. oai** | Session lifecycle and NWDAF, which need OAI-core pieces | OAI-CN5G | `./testbench test oai` |
| **C. n4** | Does the UPF obey TS 29.244 when PFCP is sent to it directly? | none | `./testbench n4` |
| **D. quality** | Does the UPF source pass the CI gates? | none | `UPF_SRC=… ./testbench quality` |

Group A is black-box on purpose: container state, logs, ping and iperf are what
can be observed the same way on every core. Group B checks each feature in a
way that holds on every datapath (config, health, rejections, traffic, rules
installed by the core). Group G holds what only one datapath has, in
`tests/datapath/<datapath>/`. Group B' needs OAI-core pieces (the OAI SMF
logs, NWDAF).

### UPF datapaths

`--datapath` (or the menu's datapath prompt) picks how the UPF forwards. The
image is the same; the testbench sets `enable_bpf_datapath` and deploys the
UPF from `cores/<core>/compose.upf-<datapath>.yaml`:

| Datapath | `--datapath` | UPF deployment | Datapath suites |
|---|---|---|---|
| eBPF/XDP | `ebpf` (default) | host network namespace: XDP attaches to the host side of the `demo-*` bridges | [tests/datapath/ebpf/](tests/datapath/ebpf/): BPF maps, framed routing flag, QoS HTB qdisc/classes/classifier |
| simple-switch | `simple-switch` | its own network namespace: it creates `tun0`, routes and NAT rules, which must not land on the host. It takes the addresses the eBPF UPF has on the host, the bridge gateways move away (`SIMPLE_SWITCH_GATEWAYS` in `core.env`), so the core, gNB and DN configs are the same | [tests/datapath/simple-switch/](tests/datapath/simple-switch/): `tun0` address, UE and framed routes to `tun0`, own namespace |
| DPDK | not yet | a third `compose.upf-dpdk.yaml` per core, an entry in `DATAPATHS` in `./testbench`, and `tests/datapath/dpdk/` | |

The datapath is in the results folder name: `results/<date>_<core>-<version>-<datapath>/`.
`eth`, `bar` and `mar` are not provided by the simple-switch datapath and are
reported as n/p there: its code has no Ethernet PDU sessions yet, and it ignores
the SMF's Create BAR and Create MAR (they are handled by the eBPF pipeline only). deep-inspect reads the eBPF
maps and runs on `ebpf` only.

### Features

`--features` enables UPF features before deployment. Every case of a feature
that is not selected is **n/a**, not failed.

A selected feature can still be **not provided by the core** (n/p), in two ways:

- the core cannot deploy it: `PROVIDES` in `cores/<core>/core.env` lists what
  it can. `eth` needs the OAI core; on Open5GS or free5gc it is left out of the
  stack and its cases are reported as "ETH not provided by open5gs v2.7.6";
- the core deploys it but never uses it: each feature suite has a case that
  reads the UE's PFCP session in the UPF: on eBPF, the rules bitmask in
  `session_rules_enabled_map` and `m_framed_route_mapping`; on simple-switch,
  the UPF log ("Linked QER: 1", "framed routing ip: ..."). If the SMF installed
  no rule of that kind, the case reports "URR not provided by oai develop: its
  SMF installed no URR rule in the UE session". The feature's other cases
  still run and show that the UPF side is ready.

Measured on 2026-11-25 with every feature enabled, for the default UE
session: the OAI and free5gc v4.2.0 SMFs install QERs only; the Open5GS v2.7.6
SMF installs QERs, a URR and a BAR. None installs a MAR. With `fr`, the OAI core is given a framed route
for its UE (`before_ran` in `cores/oai/core.env`) and installs it; the other
cores are not provisioned and report FR as n/p.

| Feature | UPF key | Effect on the tests |
|---|---|---|
| `qer` | `enable_qos` | enables the QoS assertions in A3 and the B1 suite |
| `urr` | `enable_urr` | B2 URR cases; on OAI, also deploys NWDAF (needs `NWDAF_DIR`) and runs B5 |
| `bar` | `enable_bar` | B2 BAR cases |
| `mar` | `enable_mar` | B2 MAR cases |
| `fr`  | `enable_fr` | B3 Framed Routing |
| `eth` | `enable_eth_pdu` | OAI core only: rfsim RAN with an Ethernet UE, runs B4 and B' but not group A (it needs the UERANSIM RAN), IP data-plane cases are n/a. Elsewhere: n/p |

---

## Test specification

### A. Interop: every core ([tests/interop/](tests/interop/))

**A1. PFCP / N4** ([pfcp_tests.robot](tests/interop/pfcp_tests.robot))

| ID | Test case | Pass criterion |
|---|---|---|
| IOP-PFCP-01 | Verify UPF Container Is Running | `oai-upf` running |
| IOP-PFCP-02 | Verify SMF Container Is Running | the core's SMF running |
| IOP-PFCP-03 | Verify PFCP Association Established | association visible in SMF/UPF logs |
| IOP-PFCP-04 | Verify UPF PFCP Heartbeat | heartbeat exchanged |
| IOP-PFCP-05 | Verify SMF Session Rules | PDR/FAR (and QER) created |
| IOP-PFCP-06 | Verify UPF N3 Interface Configuration | N3 configured |
| IOP-PFCP-07 | Verify UPF N6 Interface Configuration | N6 configured |
| IOP-PFCP-08 | Verify PFCP Session Modification Support | modification accepted |
| IOP-PFCP-09 | Check UPF Resource Utilization | within limits |
| IOP-PFCP-10 | Verify No PFCP Errors In Logs | no PFCP error lines |

**A2. Connection / data plane** ([connection_tests.robot](tests/interop/connection_tests.robot))

| ID | Test case | Pass criterion |
|---|---|---|
| IOP-CON-01 | Verify gNB Connection To AMF | NG Setup successful |
| IOP-CON-02 | Verify UE Registration Success | UE registered |
| IOP-CON-03 | Verify PDU Session Establishment | PDU session up |
| IOP-CON-04 | Verify UE Has IP Address | IP on `uesimtun0` |
| IOP-CON-05 | Verify AMF Registration Logs | registration in AMF logs |
| IOP-CON-06 | Verify SMF PDU Session Logs | session in SMF logs |
| IOP-CON-07 | Verify UPF Session Handling | session in UPF logs |
| IOP-CON-08 | Ping UE From DN | downlink ICMP succeeds |
| IOP-CON-09 | Ping Internet From UE | UE reaches 8.8.8.8 or 1.1.1.1 |

**A3. Throughput / QoS** ([throughput_tests.robot](tests/interop/throughput_tests.robot))

| ID | Test case | Pass criterion |
|---|---|---|
| IOP-PERF-01 | Verify UE Has Network Connectivity Via DN | reachable |
| IOP-PERF-02 | Run QoS Iperf Tests For UE | GBR flows ≥ 0.8 × GBR, non-GBR ≤ 1.2 × MBR (**needs `qer`**) |
| IOP-PERF-03 | ICMP Latency Test From DN To UE | latency measured, loss under threshold |

**A4. Multi-UE** ([multi_ue_tests.robot](tests/interop/multi_ue_tests.robot)): `./testbench ues 5 && ./testbench test multi-ue` (OAI core)

| ID | Test case | Pass criterion |
|---|---|---|
| IOP-MUE-01 | Verify All UE Containers Are Running | all N running |
| IOP-MUE-02 | Verify All UEs Have IP Addresses | at least one has an IP |
| IOP-MUE-03 | Multi-UE ICMP Latency Test | at least one reachable |
| IOP-MUE-04 | Multi-UE Iperf3 Throughput Test Per QoS Flow | ≥ 50 % of flows reach 0.8 × GBR |
| IOP-MUE-05 | Verify UPF Session Count | one PFCP session per UE |
| IOP-MUE-06 | Verify QoS Flows Per UE In UPF | QERs installed (**needs `qer`**) |
| IOP-MUE-07 | Generate Multi-UE Test Report | report written |

**Verdict.** A (core, version) pair is **interoperable** when A1 and A2 pass,
and **QoS-interoperable** when A3 also passes with `qer` on.

### B. Features: every core ([tests/features/](tests/features/))

Each feature has UPF-side cases (enabled in the running config, datapath
healthy, no rule rejections, data plane works) and one **core installs** case
(`provision` tag) that skips as n/p when the core's SMF put no such rule in
the UE session.

| Suite | Cases | Runs when |
|---|---|---|
| B1 [qos_tests](tests/features/qos_tests.robot) | QER enabled · datapath healthy · data plane works · **core installs QER rules** (eBPF: HTB qdisc, classes, classifier and maps in G) | `qer` |
| B2 [feature_tests](tests/features/feature_tests.robot) | per feature (URR, BAR, MAR): enabled in UPF · datapath healthy · no rule rejections · data plane works · **core installs the rules** | `urr`, `bar`, `mar` |
| B3 [framed_routing_tests](tests/features/framed_routing_tests.robot) | enabled · datapath healthy · no rejections · data plane works · **core installs a framed route** · **uplink from the framed subnet reaches the DN** · **downlink to the framed subnet reaches the UE** (192.168.128.0/24 behind the UE; provisioned by the OAI core, n/p on cores that install no framed route) | `fr` |
| B4 [ethernet_pdu_tests](tests/features/ethernet_pdu_tests.robot) | datapath flag · Ethernet DNN · subscriber · no errors · tap interface · tap configured · ARPing through the UPF | `eth` (OAI core and eBPF; n/p elsewhere) |

On the simple-switch datapath "core installs" reads the UPF log (`Linked QER:`,
`framed routing ip:`) instead of the eBPF maps.

### G. Datapath internals ([tests/datapath/](tests/datapath/))

Run for the deployed datapath only; on the other datapath they would not apply.

| Suite | Cases | Runs when |
|---|---|---|
| G1 [ebpf/qos_ebpf_tests](tests/datapath/ebpf/qos_ebpf_tests.robot) | HTB qdisc on the GTP interface · HTB classes · BPF classifier attached · QoS maps loaded · no failed `tc` op | `ebpf` + `qer` |
| G2 [ebpf/framed_routing_ebpf_tests](tests/datapath/ebpf/framed_routing_ebpf_tests.robot) | framed routing BPF maps · **flag pushed to the kernel** | `ebpf` + `fr` |
| G3 [ebpf/session_lifecycle_ebpf_tests](tests/datapath/ebpf/session_lifecycle_ebpf_tests.robot) | UE IP mapped · rule maps populated · *no stale state after deletion* (`known-issue`) | `ebpf` |
| G4 [simple-switch/simple_switch_tests](tests/datapath/simple-switch/simple_switch_tests.robot) | datapath is simple-switch · own network namespace · `tun0` has an IPv4 address · UE address routed to `tun0` · framed subnet routed to `tun0` (`fr`) | `simple-switch` |

### B'. OAI core only ([tests/oai/](tests/oai/))

| Suite | IDs | Cases | Runs when |
|---|---|---|---|
| B5 [nwdaf_tests](tests/oai/nwdaf_tests.robot) | OAI-NWDAF-01…06 | containers · gateway · Analytics Info API · Events Subscription API · SBI collected AMF data · SMF data | `urr` + `NWDAF_DIR` |
| B6 [session_lifecycle_tests](tests/oai/session_lifecycle_tests.robot) | OAI-LIFE-01…08 | association without decode errors · PDRs installed · modification accepted · no rejection causes · datapath stable (map checks: G3) | always |
| B8 [usage_reporting_tests](tests/oai/usage_reporting_tests.robot) | 12 cases | UPF `enable_urr` + SMF `enable_usage_reporting` both on · eBPF: usage reporting started · time-based reports without traffic (TIMTH, PERIO) · VOLTH after downlink traffic · reported downlink volume matches the traffic · Usage Report IE on N4 (USAR, NTP Start/End Time, volume, duration); simple-switch: periodic reports; both: SMF installed a URR · UR-SEQN +1 · data plane works; with NWDAF: reports stored · UE_COMMUNICATION analytics show the volume | `urr` (the SMF gets `enable_usage_reporting: yes`) |

**B7. Multi-UE Poisson traffic** (`./testbench traffic -n 20 -d 120 [--per-ue-gnb]`)
drives [tools/multi_ue_traffic.py](tools/multi_ue_traffic.py): UEs arrive and
leave following a Poisson process and run iperf3/ICMP per QoS flow. It reports
metrics and has **no pass/fail criterion yet**.

### C. N4 conformance, no core ([tests/n4/](tests/n4/README.md))

A PFCP client plays the SMF. No gNB, no UE, and exact control over what reaches
the UPF. Needs [`pfcpkit`](https://github.com/openairinterface/pfcp-kit), **not
public yet**. Without it `./testbench n4` exits **77** (skipped).

| Scenarios | Expected today |
|---|---|
| 01 establishment · 02 chosen TEID · 03 duplicate · 15 QER flag at establishment | PASS (`smoke`) |
| 04 map pruning · 05 pruning on delete · 06 QoS rate change · 07 QoS at establishment · 08 QER removal · 09 QoS class cleanup · 10 static IP re-attach · 11 PDR with existing FAR · 12/13 single rebuild · 14 `tc` failures · 16 repeated modification | FAIL: each documents an open UPF defect (`regression`) and should turn green when it is fixed |

### D. Code quality ([tests/quality/](tests/quality/code_quality_tests.robot))

`UPF_SRC=../oai-cn5g-upf ./testbench quality` runs `clang-format-12` compliance
(QA-01) and DCO sign-off (QA-02) on a UPF checkout.

### E. deep-inspect, on request ([tests/deep_inspect/](tests/deep_inspect/deep_inspect_tests.robot))

`./testbench test deep-inspect` (or menu entry `d`) drives every UPF interaction
it can trigger from a running stack and checks each one from three sides: the
N4/N3 messages on the wire (captured on the host, decoded with tshark), the UPF
eBPF maps (bpftool in the UPF container) and the data plane (ping DN -> UE).

| # | Action | Checked |
|---|---|---|
| 01 | N4 heartbeat | request answered with the same sequence number, Recovery Time Stamp present |
| 02 | steady-state session | UE IP lookup, PDR list, rules and feature flags all hold the same SEID |
| 03 | N3 data plane | uplink G-PDUs on the UPF's TEID, downlink on the gNB TEID the SMF set |
| 04 | PDU session release + re-establishment | Deletion / Establishment / Modification accepted, no map entry left for the old SEID, new TEIDs used, traffic |
| 05 | feature rules | Create PDR/FAR/QER/URR/BAR/MAR sent vs. per-session flags vs. selected features |
| 06 | second PDU session on the same DNN | releasing it leaves the first session mapped and forwarding |
| 07 | GTP-U echo | Echo Response with the same sequence number (TS 29.281 7.2.1) |
| 08 | G-PDU with an unknown TEID | not forwarded, UPF stays up, Error Indication sent (TS 29.281 7.3.1) |
| 09 | UE deregistration + re-registration | session deleted on N4 and in the maps, new session works |
| 10 | UPF restart | N4 re-association accepted, heartbeats resume, data plane recovers |
| 11 | whole run | every PFCP request answered, no rejection; peer errors (e.g. a deletion for a SEID the UPF never allocated) are named, not blamed on the UPF |

It is **disruptive** (it releases sessions and restarts the UE and the UPF) and
is never part of the default suites or of `matrix`. Next to its `log.html` it
writes `timeline.html`, a ladder diagram of every step with its PFCP / GTP-U
messages and the eBPF map state, `n4-n3.pcap` for Wireshark, and
`interactions.json`. The capture runs in a short-lived container from the
`oaisoftwarealliance/trf-gen-cn5g` image (tcpdump + tshark), so the host needs
neither tool nor sudo.

### F. Full matrix, on request

`./testbench full-matrix` (or menu entry `f`) runs the default suites (A, B,
G, and B' on OAI) on **every core, version and datapath, with every feature
selected** (`--datapath ebpf` or `simple-switch` restricts it to one). A
core that provides `eth` gets a second run with `eth` alone, as Ethernet needs
another RAN. It takes about 45 minutes; `--deep` adds deep-inspect to each run.
Restrict it with `full-matrix open5gs` or `full-matrix open5gs:v2.7.6 oai`.

It ends with one conclusion, also written to
`results/full-matrix_<timestamp>/summary.md`:

- one line per run: pass / fail / skip / n/a / n/p and the verdict;
- a grid with one row per core version and one column per feature: `PASS`,
  `FAIL`, `n/p` (not provided by the core or the datapath), or `UPF ok, n/p` (the UPF side
  passed, but the core never installed the rules);
- the features each core does not provide, grouped by core, with the reason
  (e.g. "URR: free5gc (all 4 versions) - its SMF installed no URR rule in
  the UE session", "BAR: open5gs [simple-switch] - the simple-switch datapath
  cannot deploy it"), the versions that did not deploy, the failures, and what
  could not be checked.

---

## Supported cores and validation status

| Core | Versions | Last validated |
|---|---|---|
| OAI-CN5G | `develop` images | 2026-11-24 — A1–A3 22/22, B 28 passed / 5 skipped / 0 failed (`qer,urr,bar,mar,fr`), A4 7/7 with 3 UEs |
| open5gs | v2.5.8, v2.6.1–v2.6.4, v2.6.6, v2.7.0–v2.7.2, v2.7.5, v2.7.6 | 2026-11-24 — see the matrix below |
| free5gc | v4.0.0, v4.0.1, v4.1.0, v4.2.0 | 2026-11-24 — see the matrix below |

Not supported: open5gs ≤ v2.5.6 and free5gc v3.x. Both use an older subscriber
schema than the seed scripts.

Matrix, `--features qer`, group A (22 cases each):

<!-- matrix -->

UPF under test: a local build of `oai-cn5g-upf` with the eBPF datapath.

---

## Repository layout

```
testbench               the only entry point (bash)
cores/<core>/
  core.env              versions, features it provides (PROVIDES), container names, version → image mapping
  compose.yaml          core NFs + data network
  compose.upf-<datapath>.yaml   the OAI UPF for that datapath (ebpf, simple-switch)
  compose.ran.yaml      UERANSIM gNB + ue1
  conf/                 NF, UPF, gNB and UE configs
  (oai) compose.rfsim.yaml, compose.nwdaf.yaml, database/, policies/
tests/
  interop/              group A, every core
  features/             group B, UPF features, every core and datapath
  datapath/<datapath>/  group G, internals of one datapath (ebpf, simple-switch)
  oai/                  group B', OAI core only
  deep_inspect/         group E, on request
  n4/                   group C, PFCP scenarios (pytest + pfcpkit)
  quality/              group D
  resources/            shared Robot keywords, UPF map reader, console listener
tools/
  summary.py            end-of-run summary table
  matrix_summary.py     full-matrix conclusion
  gen_ues.py            UE/gNB configs for N UEs (generated, never committed)
  multi_ue_traffic.py   Poisson multi-UE traffic generator
docs/                   architecture, adding a core, troubleshooting
```

Runtime files (UPF config with flags, generated UEs, certificates) go to
`.run/`, reports to `results/`. Both are git-ignored, and tracked files are never
modified.

## Documentation

- [docs/howto-test-a-upf-image.md](docs/howto-test-a-upf-image.md): test a UPF build: quick check, feature focus, regression pass
- [docs/architecture.md](docs/architecture.md): networks, the host-netns UPF, what `up` does
- [docs/adding-a-core.md](docs/adding-a-core.md): new versions and new cores
- [docs/troubleshooting.md](docs/troubleshooting.md)
- [CONTRIBUTING.md](CONTRIBUTING.md)

## Known limitations

- open5gs and free5gc are validated with one UE: multi-UE tooling is wired for the OAI core.
- B7 and the multi-UE throughput test have no strict pass criterion yet.
- The NWDAF images are not published: build them from
  [oai-cn5g-nwdaf](https://gitlab.eurecom.fr/oai/cn5g/oai-cn5g-nwdaf) and set `NWDAF_DIR`.
- With `--datapath ebpf` the UPF runs privileged in the host network namespace
  and adds policy routes for its UE pool and the framed subnet
  ([details](docs/architecture.md#the-upf-runs-in-the-host-network-namespace)).
  Use a lab machine. The simple-switch UPF stays in its own namespace.
- DPDK is not wired yet (see *UPF datapaths*).

## License

[Apache-2.0](LICENSE). The N4 suite in `tests/n4/` keeps its MIT headers.
