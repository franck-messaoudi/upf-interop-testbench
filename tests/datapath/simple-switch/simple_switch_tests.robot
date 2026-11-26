*** Settings ***
Documentation     Simple-switch datapath internals. The simple-switch UPF forwards in user
...               space through a tun0 device: the kernel routes the UE pools (and each
...               framed subnet) to tun0, the UPF reads them there and encapsulates them
...               to the gNB; uplink it decapsulates and writes them back to tun0.
...
...               Simple-switch datapath only (./testbench up <core> --datapath
...               simple-switch). Traffic and feature cases are in tests/interop and
...               tests/features and run on every datapath.
Library           Process
Library           String
Resource          ../../resources/common.resource
Suite Setup       Require Datapath    simple-switch

*** Variables ***
${UPF_CONFIG_PATH}          /openair-upf/etc/config.yaml
${FR_SUBNET}                192.168.128.0/24

*** Test Cases ***
Verify UPF Runs The Simple-Switch Datapath
    [Documentation]    enable_bpf_datapath is 'no' in the running config and the UPF
    ...                startup banner shows it.
    [Tags]    simple-switch    upf    config    critical
    ${r}=    Run Process    docker    exec    ${UPF_CONTAINER}    cat    ${UPF_CONFIG_PATH}    stderr=STDOUT
    Should Match Regexp    ${r.stdout}    (?im)^\\s*enable_bpf_datapath:\\s*no
    ...    msg=enable_bpf_datapath is not 'no' in ${UPF_CONFIG_PATH}: the runner should have set it
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}
    Should Match Regexp    ${logs}    (?i)Enable\\s+BPF\\s+Datapath[.: ]*No
    ...    msg=the UPF startup banner does not show "Enable BPF Datapath: No"

Verify UPF Has Its Own Network Namespace
    [Documentation]    The simple-switch UPF creates tun0, routes and NAT rules: it must
    ...                not run in the host network namespace.
    [Tags]    simple-switch    upf    deployment
    ${r}=    Run Process    docker    inspect    --format    {{.HostConfig.NetworkMode}}    ${UPF_CONTAINER}
    Should Not Be Equal    ${r.stdout.strip()}    host
    ...    msg=the simple-switch UPF runs with network_mode host and would change the host's routes and iptables

Verify Tun0 Has An IPv4 Address
    [Documentation]    The UPF gives tun0 the gateway address of an IPv4 DNN. Without one,
    ...                no UE route can point at tun0. (The UPF takes it from the first
    ...                DNN of its config, so an Ethernet DNN listed first leaves tun0
    ...                without an address.)
    [Tags]    simple-switch    upf    tun
    ${r}=    Run Process    docker    exec    ${UPF_CONTAINER}    ip    -4    -o    addr    show    dev    tun0
    ...    stderr=STDOUT
    Should Match Regexp    ${r.stdout}    inet \\d+\\.\\d+\\.\\d+\\.\\d+/\\d+
    ...    msg=tun0 has no IPv4 address in ${UPF_CONTAINER}: ${r.stdout}

Verify UE Address Is Routed To Tun0
    [Documentation]    The UE's address must route to tun0 in the UPF, otherwise
    ...                downlink never reaches the user-space datapath.
    [Tags]    simple-switch    upf    tun    critical
    ${eth}=    Get Variable Value    ${FEAT_ETH}    no
    Skip If    '${eth}' == 'yes'    msg=Ethernet (L2) PDU session: no UE IP to route, not applicable
    ${ue_ip}=    Get UE IP Address
    ${r}=    Run Process    docker    exec    ${UPF_CONTAINER}    ip    route    get    ${ue_ip}    stderr=STDOUT
    Should Contain    ${r.stdout}    dev tun0
    ...    msg=${ue_ip} does not route to tun0 in the UPF: ${r.stdout}

Verify Framed Subnet Is Routed To Tun0
    [Documentation]    With Framed Routing, the UPF adds a kernel route for each framed
    ...                subnet to tun0 when the session gets its Framed-Route.
    [Tags]    simple-switch    fr    feature    tun
    Core Should Install Rules    FR
    ${r}=    Run Process    docker    exec    ${UPF_CONTAINER}    ip    route    show    ${FR_SUBNET}
    ...    stderr=STDOUT
    Should Contain    ${r.stdout}    dev tun0
    ...    msg=no route for ${FR_SUBNET} to tun0 in the UPF although the session has the Framed-Route: ${r.stdout}
