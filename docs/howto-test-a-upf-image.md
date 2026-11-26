# How to test a UPF image

This guide takes one OAI UPF image (a release, a branch build, or your own
build) through the testbench: a quick check, a feature-focused run, and a
regression pass on every core. The examples use the tag
`oaisoftwarealliance/oai-upf:fr`; replace it with yours.

You never edit a compose file or start `docker compose` yourself. `./testbench`
deploys the stack, and the UPF service reads its image from a variable:

```yaml
# cores/<core>/compose.yaml
  oai-upf:
    image: ${UPF_IMAGE:-oaisoftwarealliance/oai-upf:develop}
```

So you choose the image under test for each run; without a choice it is
`oai-upf:develop`.

## 1. Before you start

- Linux, Docker with Compose v2.20+, Python 3.10+, `pip install -r requirements.txt`.
- The image must exist locally or on Docker Hub. A local tag is used as it is;
  only a missing one is pulled. List what you have:

  ```sh
  docker images oaisoftwarealliance/oai-upf
  ```

- If you built the UPF yourself, give the image a tag you will recognise:

  ```sh
  docker tag <image-id> oaisoftwarealliance/oai-upf:my-branch
  ```

- Nothing else must be running: `./testbench down` removes any earlier stack.

## 2. Choose the image

Three ways, all equivalent:

| Way | Scope | Use it when |
|---|---|---|
| `--upf-image <image>` on the command | that one command | you compare tags, or want the tag written in the command (recommended) |
| `export UPF_IMAGE=<image>` | the current terminal | you run many commands on the same tag |
| menu entry `i` | until you leave the menu | you use the menu |

Some details:

- A running stack keeps the image it was deployed with. To change tags, run
  `./testbench down`, then deploy again.
- A rebuilt image under the same tag is picked up at the next `up`.
- To check what is running: `docker inspect oai-upf --format '{{.Config.Image}}'`.
  The menu banner shows it too.

## 2b. Choose the datapath

The same image runs either datapath; `--datapath` picks it (default `ebpf`):

```sh
./testbench run oai --features fr --upf-image oaisoftwarealliance/oai-upf:fr                          # eBPF/XDP
./testbench run oai --features fr --upf-image oaisoftwarealliance/oai-upf:fr --datapath simple-switch # simple-switch
```

Run both when the change touches code the two datapaths share, or the
simple-switch code: oai-cn5g-fed's tutorials deploy the simple-switch UPF.
The menu asks for the datapath after the version. Results go to
`results/<date>_<core>-<version>-<datapath>/`, and the `datapath` group runs the
checks of that datapath only (`tests/datapath/<datapath>/`).

## 3. Quick check (about 2 minutes)

```sh
./testbench run oai --upf-image oaisoftwarealliance/oai-upf:fr
```

`run` deploys the OAI core with the image, runs the interop, features and
OAI-only suites, prints a summary and removes the stack. If the UPF does not
start, see [troubleshooting.md](troubleshooting.md).

## 4. Focus on a feature

Features are off unless you select them, and a feature's tests count as
**n/a** (not selected) when it is off. Select the feature the build is about:

```sh
./testbench run oai --features fr --upf-image oaisoftwarealliance/oai-upf:fr
```

| Feature | `--features` | Tests that start running |
|---|---|---|
| Framed Routing | `fr` | `tests/features/framed_routing_tests.robot` (9 cases, including traffic from and to the subnet 192.168.128.0/24 behind the UE) |
| QoS enforcement | `qer` | `tests/features/qos_tests.robot` and the QoS iperf throughput case |
| Usage reporting | `urr` | URR cases in `feature_tests.robot`; NWDAF suite if `NWDAF_DIR` is set |
| Buffering / multi-access | `bar`, `mar` | BAR / MAR cases in `feature_tests.robot` |
| Ethernet PDU | `eth` | `ethernet_pdu_tests.robot`, on the heavier OAI rfsim RAN |

These suites run behind every core. `eth` needs the OAI core: elsewhere its
cases are **n/p**, not provided by the core. Each feature also has a case
that checks the core really installed that kind of rule in the UE session;
when it did not, that case is n/p too, and the other cases only show that the
UPF side is ready.

## 5. Regression pass

Check that the build broke nothing else: every feature together on OAI, then
interop with the other cores. One stack runs at a time; the four runs take
about 7 minutes.

```sh
IMG=oaisoftwarealliance/oai-upf:fr
./testbench run oai --features fr                 --upf-image $IMG
./testbench run oai --features fr                 --upf-image $IMG --datapath simple-switch
./testbench run oai --features qer,urr,bar,mar,fr --upf-image $IMG
./testbench run open5gs v2.7.6 --features fr      --upf-image $IMG
./testbench run free5gc v4.2.0 --features fr      --upf-image $IMG
```

To cover every supported version of a core instead (much longer):

```sh
./testbench matrix open5gs --features fr --upf-image $IMG
```

To run everything (every suite, every feature, every core and version, about
45 minutes) and get one conclusion that says which core provides which
feature:

```sh
./testbench full-matrix --upf-image $IMG
./testbench full-matrix open5gs:v2.7.6 oai --upf-image $IMG   # a subset
```

`./testbench list` shows the cores and their versions.

## 6. Same thing from the menu

```sh
./testbench
```

1. `i`: enter the image, e.g. `oaisoftwarealliance/oai-upf:fr`.
2. `1`, `2` or `3`: OAI, Open5GS or free5gc. Pick a version.
3. At **Features**, type the features (`fr`, or `qer,urr,bar,mar,fr`), then press Enter.
4. Answer `N` to *Leave the stack up* to tear it down afterwards.
5. `8`: latest results with pass / fail counts.

## 7. Read the results

Every run ends with a table like this:

```
  group / suite                      pass  fail  skip   n/a   n/p     time
  interop / Pfcp Tests                 10     0     0     0     0     1.7s
  features / Framed Routing Tests       6     0     0     0     1     4.6s
  features / Qos Tests                  0     0     0     9     0     0.0s
  total                                34     0     0    28     1    33.9s
```

- **fail**: a real problem. It is listed under the table with its reason.
- **skip**: the test could not check what it wanted to (a coverage gap). It is
  listed with its reason.
- **n/a**: the feature was not selected. This is expected.
- **n/p**: the feature was selected but the core does not provide it. It is
  listed under the table, once per feature, with the reason.

The files are in `results/<date>_<core>-<version>/`: `report.html` and
`log.html` for the whole run (open `log.html` to see each step of a failed
test), one folder per group, and `summary.md`.

If the stack never comes up (`core did not become ready`), no test runs. The
logs of every container are kept in `results/<date>_<core>-<version>_deploy-failed/`,
and [troubleshooting.md](troubleshooting.md) lists the usual causes.

## 8. Work on a running stack

To rerun one suite while you investigate, keep the stack up:

```sh
./testbench up oai --features fr --upf-image oaisoftwarealliance/oai-upf:fr
./testbench test                                        # default suites
./testbench test tests/features/framed_routing_tests.robot   # one suite
docker logs oai-upf                                     # UPF logs
./testbench down
```

## 9. Compare two images

Run the same command twice, once per tag, and compare the two summaries.
Write the tag on each line so the run that used each tag is clear:

```sh
./testbench run oai --features fr --upf-image oaisoftwarealliance/oai-upf:develop
./testbench run oai --features fr --upf-image oaisoftwarealliance/oai-upf:fr
```

## 10. Deep inspection (optional, disruptive)

`deep-inspect` drives every UPF interaction it can trigger. It releases and
re-creates sessions and restarts the UE and the UPF. It checks each
interaction on the wire, in the eBPF maps and in the data plane, and writes
`timeline.html` and a pcap. Run it on purpose, on a stack you can lose:

```sh
./testbench up oai --features fr --upf-image oaisoftwarealliance/oai-upf:fr
./testbench test deep-inspect
./testbench down
```

Or use menu entry `d`. See the README section *E. deep-inspect* for what each
case checks.

## 11. Clean up

```sh
./testbench down      # or menu 9
```

This removes every container, network and volume of the testbench stack. Your
results stay in `results/`.
