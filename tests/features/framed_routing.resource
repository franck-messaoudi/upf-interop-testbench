*** Settings ***
Documentation     Variables and keywords shared by framed_routing_tests.robot and
...               tests/datapath/*/framed_routing_*_tests.robot.
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          ../resources/common.resource

*** Variables ***
# The subnet behind the UE. The core provisions it as the UE's framed route
# when fr is selected (OAI: cores/oai/core.env before_ran), and every core's
# UPF entrypoint routes it out of N6 like the UE pool.
${FR_SUBNET}                192.168.128.0/24
${FR_HOST}                  192.168.128.1
${UPF_N6_IP}                192.168.72.129
${PROVIDER}                 oai
${UPF_CONTAINER}            oai-upf
${SMF_CONTAINER}            oai-smf
${UE_CONTAINER}             ue1
${DN_CONTAINER}             oai-ext-dn
${UE_INTERFACE}             uesimtun0
${UPF_CONFIG_PATH}          /openair-upf/etc/config.yaml

# Set by the runner. Default 'no' so the suite self-skips on an unrelated run.
${FEAT_FR}                  no
${FEAT_ETH}                 no
${PING_COUNT}               5

*** Keywords ***
Set Up Framed Subnet
    [Documentation]    Puts ${FR_HOST} on the UE's tunnel interface with a policy rule
    ...                that sends the subnet's traffic into the PDU session, and
    ...                routes the subnet from the DN via the UPF N6 address.
    ...                Idempotent; undone by Remove Framed Subnet.
    Run Process    docker    exec    ${UE_CONTAINER}    sh    -c
    ...    ip addr replace ${FR_HOST}/32 dev ${UE_INTERFACE} && (ip rule del from ${FR_SUBNET} lookup 201 2>/dev/null; ip rule add from ${FR_SUBNET} lookup 201) && ip route replace default dev ${UE_INTERFACE} table 201
    ...    stderr=STDOUT
    ${r}=    Run Process    docker    exec    ${DN_CONTAINER}    ip    route    replace    ${FR_SUBNET}    via    ${UPF_N6_IP}
    ...    stderr=STDOUT
    Should Be Equal As Integers    ${r.rc}    0    msg=could not route ${FR_SUBNET} on the DN: ${r.stdout}

Remove Framed Subnet
    Run Process    docker    exec    ${UE_CONTAINER}    sh    -c
    ...    ip rule del from ${FR_SUBNET} lookup 201; ip route flush table 201; ip addr del ${FR_HOST}/32 dev ${UE_INTERFACE}
    ...    stderr=STDOUT
    Run Process    docker    exec    ${DN_CONTAINER}    ip    route    del    ${FR_SUBNET}    stderr=STDOUT

Read UPF Config
    [Documentation]    Reads the UPF's running config file from inside the container.
    ${result}=    Run Process    docker exec ${UPF_CONTAINER} cat ${UPF_CONFIG_PATH}
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${result.rc}    0
    ...    msg=Could not read ${UPF_CONFIG_PATH} from ${UPF_CONTAINER}: ${result.stdout}
    RETURN    ${result.stdout}

Verify UPF Datapath Healthy
    [Documentation]    UPF container running, never restarted, no crash / BPF load
    ...                failure in its logs.
    Check Container Health    ${UPF_CONTAINER}
    ${restarts}=    Run Process    docker inspect --format \{\{.RestartCount\}\} ${UPF_CONTAINER}
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${restarts.stdout.strip()}    0
    ...    msg=UPF RestartCount=${restarts.stdout.strip()} - enabling framed routing may have crashed the datapath
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    Should Not Match Regexp    ${logs}    (?i)(segfault|signal 11|terminate called|bpf.*load.*fail|failed to load.*bpf|aborting)
    ...    msg=UPF reported a crash / BPF load failure with framed routing enabled
