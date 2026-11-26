# How the testbench works

## One stack at a time

```
            core network (OAI-CN5G | open5gs | free5gc)
     AMF ── SMF ── NRF ── UDM/UDR/AUSF/PCF ── db
      │      │ N4 (PFCP)
      │      ▼
      │   ┌──────────────┐  N6   ┌────────────┐
 N2   │   │   OAI UPF    │──────▶│ oai-ext-dn │──▶ internet
      │   │ (eBPF, host  │       └────────────┘
      │   │  netns)      │
      │   └──────▲───────┘
      │          │ N3 (GTP-U)
   ┌──┴──────────┴──┐
   │  gNB (UERANSIM │──── UE(s)
   │  or OAI rfsim) │
   └────────────────┘
```

Each core folder replaces that core's own UPF with the OAI UPF and adds the same
data network container (`oai-ext-dn`). Everything else is the vendor's stock NFs,
run from their published images:

| Core | Images | Config |
|---|---|---|
| OAI-CN5G | `oaisoftwarealliance/oai-*` | `cores/oai/conf/config.yaml`, shared by every NF |
| open5gs | `ghcr.io/borjis131/*` ([docker-open5gs](https://github.com/Borjis131/docker-open5gs)) | `cores/open5gs/conf/v2.6/` or `v2.7/` |
| free5gc | `free5gc/*` | `cores/free5gc/conf/` |

All containers belong to one Compose project, `testbench`, so `./testbench down`
removes everything whichever core was deployed.

## The UPF runs in the host network namespace

The eBPF datapath attaches to real interfaces, so the UPF container uses
`network_mode: host` and sees the Docker bridges directly:

| Bridge | Role |
|---|---|
| `demo-oai` / `demo-open5gs` / `demo-free5gc` | control plane, incl. N4 |
| `demo-n3` | N3, gNB side |
| `demo-n6` | N6, towards `oai-ext-dn` |

The UPF entrypoint in each `compose.upf-ebpf.yaml` adds policy routes sending
the UE pool (`12.1.1.0/24`, `10.45.0.0/24` or `10.60.0.0/24`) and the framed
subnet `192.168.128.0/24` to `oai-ext-dn` through `demo-n6`.
`bpf_fib_lookup()` reads the host FIB, so without it uplink traffic has no next
hop. Its N4, N3 and N6 addresses are the bridge gateways (`192.168.70.1` or
`10.33.33.1` / `10.100.200.1`, `192.168.71.1` or `.129`, `192.168.72.129`).

## The simple-switch UPF has its own namespace

The simple-switch datapath forwards in user space through `tun0` and installs
routes and NAT rules for the UE pools and framed subnets. In the host
namespace these would change the machine's routing, so
`compose.upf-simple-switch.yaml` runs the UPF on the bridges like any other
container. It takes the addresses the eBPF UPF has; `./testbench up
--datapath simple-switch` exports `SIMPLE_SWITCH_GATEWAYS` from `core.env`
(`TB_GW_PUBLIC`, `TB_GW_N3`, `TB_GW_N6`), which moves each bridge gateway to an
unused address (`.254`, `.190`), so the SMF, gNB and DN configs do not change.
The entrypoint then renames the container's interfaces after the bridges
(`demo-oai`, `demo-n3`, `demo-n6`), as the UPF config names them, and adds
the same policy routes as above inside the container. Two details follow
from tun0: the UPF's own copy of the config lists IP DNNs before Ethernet
ones (it builds tun0 from the first DNN), and the free5gc SMF hands out UE
addresses from `10.60.0.128/25`, as the UPF puts `10.60.0.1` on tun0.

## Feature flags never touch tracked files

`./testbench up --features qer,urr` copies the core's UPF config to
`.run/upf.yaml`, sets the `enable_*` keys (`qer→enable_qos`, `urr`, `bar`, `mar`,
`fr`, `eth→enable_eth_pdu`), and the compose file mounts it through `UPF_CONFIG`.
Unlisted features are set to `no`, so each run starts from a known state. The
same flags reach the test suites as `FEAT_*` variables, and suites skip what is off.

## What `up` does

1. Source `cores/<core>/core.env`: container names, supported versions, and
   `use_version()`, which exports the image tag (and, for open5gs, the config generation).
2. Write `.run/upf.yaml`, then run `prepare()` if the core defines one. free5gc
   uses it to generate the SBI key pairs its OAuth needs.
3. `docker compose up --wait` on `compose.yaml`: the core, the UPF, the DN.
   With `urr` on the OAI core, `compose.nwdaf.yaml` is layered on top.
4. `docker compose up --wait` on the RAN: `compose.ran.yaml` (UERANSIM gNB + `ue1`),
   or `compose.rfsim.yaml` (OAI gNB + Ethernet UE) when `eth` is on.
5. Record core, version and features in `.run/state` for `./testbench test`.

Subscribers are seeded at database start-up: `database/oai_db.sql` for OAI and
`mongo-init/*.js` for open5gs and free5gc (100 UEs each).
