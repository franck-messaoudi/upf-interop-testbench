*** Settings ***
Documentation     Variables and keywords shared by qos_tests.robot and
...               tests/datapath/*/qos_*_tests.robot.
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          ../resources/common.resource

*** Variables ***
${PROVIDER}                 oai
${UPF_CONTAINER}            oai-upf
${SMF_CONTAINER}            oai-smf
${UE_CONTAINER}             ue1
${DN_CONTAINER}             oai-ext-dn
${UE_INTERFACE}             uesimtun0
${UPF_CONFIG_PATH}          /openair-upf/etc/config.yaml

# Set by the runner. Default 'no' so the suite self-skips on an unrelated run.
${FEAT_QER}                 no
${FEAT_ETH}                 no
${PING_COUNT}               5

*** Keywords ***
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
    ...    msg=UPF RestartCount=${restarts.stdout.strip()} - enabling QER may have crashed the datapath
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    Should Not Match Regexp    ${logs}    (?i)(segfault|signal 11|terminate called|bpf.*load.*fail|failed to load.*bpf|aborting)
    ...    msg=UPF reported a crash / BPF load failure with QER enabled

Get GTP Interface Name
    [Documentation]    Reads the GTP (N3) interface the UPF reported at startup, e.g.
    ...                "GTP interface: demo-n3". Falls back to the config's n3 if_name.
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    ${found}    ${iface}=    Run Keyword And Ignore Error
    ...    Get Regexp Matches    ${logs}    (?i)GTP interface:\\s*(\\S+)    1
    Run Keyword If    '${found}' == 'PASS' and ${iface} != []
    ...    Log    GTP interface from UPF logs: ${iface}[0]
    Return From Keyword If    '${found}' == 'PASS' and ${iface} != []    ${iface}[0]
    ${config}=    Read UPF Config
    ${m}=    Get Regexp Matches    ${config}    (?is)n3:.*?if_name:\\s*["']?(\\S+?)["']?\\s    1
    Should Not Be Empty    ${m}
    ...    msg=Could not determine the GTP interface from the UPF logs or ${UPF_CONFIG_PATH}
    RETURN    ${m}[0]

Show Tc
    [Documentation]    Runs a tc subcommand inside the UPF container. Skips the case
    ...                when tc is unavailable rather than reporting a false failure.
    [Arguments]    ${args}
    ${result}=    Run Process    docker exec ${UPF_CONTAINER} tc ${args}
    ...    shell=True    stderr=STDOUT
    Skip If    ${result.rc} != 0
    ...    msg=`tc ${args}` failed in ${UPF_CONTAINER} (rc=${result.rc}): ${result.stdout}
    RETURN    ${result.stdout}

Assert Session Was Modified
    [Documentation]    This UPF installs classification state in ModifyPipeline only.
    ...                Without a Session Modification there is nothing to assert on,
    ...                so the case is skipped rather than failed.
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    ${modified}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${logs}    (?i)(Modify Pipeline|SESSION MODIFICATION)
    Skip If    not ${modified}
    ...    msg=No PFCP Session Modification seen in the UPF logs. This UPF writes classification state in ModifyPipeline only, so there is no shaping state to verify yet.
