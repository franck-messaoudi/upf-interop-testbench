*** Settings ***
Documentation     Common resources for UPF Interoperability Testing
...               Supports Open5GS, Free5GC, and OpenAirInterface core networks
Library           Process
Library           String
Library           Collections
Library           OperatingSystem
Library           DateTime
Library           UpfMaps.py

*** Variables ***
# ============================================
# Provider-Specific Container Names (Override per provider)
# ============================================
${PROVIDER}                 open5gs
${UPF_CONTAINER}            oai-upf
${SMF_CONTAINER}            ${EMPTY}
${AMF_CONTAINER}            ${EMPTY}
${GNB_CONTAINER}            ${EMPTY}
${UE_CONTAINER}             ${EMPTY}
${DN_CONTAINER}             oai-ext-dn

# ============================================
# MongoDB Configuration (Open5GS)
# ============================================
${MONGO_CONTAINER}          open5gs-db
${MONGO_DATABASE}           open5gs
${MONGO_COLLECTION}         subscribers
${MONGO_SHELL}              mongosh

# ============================================
# Default Subscriber Values (from ue.yaml)
# ============================================
${DEFAULT_IMSI}             208931234567891
${DEFAULT_KEY_K}            465B5CE8B199B49FAA5F0A2EE238A6BC
${DEFAULT_KEY_OPC}          E8ED289DEBA952E4283B54E88E6183CA
${DEFAULT_KEY_AMF}          8000
${DEFAULT_SST}              1
${DEFAULT_SD}               010203
${DEFAULT_DNN}              internet

# ============================================
# UE Network Configuration
# ============================================
${UE_INTERFACE}             uesimtun0
${UE_IP}                    ${EMPTY}
${DN_IP}                    192.168.72.135

# ============================================
# Test Targets
# ============================================
${PING_TARGET_GOOGLE}       8.8.8.8
${PING_TARGET_CLOUDFLARE}   1.1.1.1
${IPERF_PORT}               5201
${IPERF_DEFAULT_DURATION}   10
${IPERF_DEFAULT_BANDWIDTH}  10M

# ============================================
# Timeouts
# ============================================
${CONTAINER_TIMEOUT}        60s
${PFCP_TIMEOUT}             30s
${PDU_SESSION_TIMEOUT}      60s

# bpftool inside the UPF container; found on first use (PATH, then the copy
# the OAI UPF image ships in /openair-upf/bin).
${BPFTOOL}                  ${EMPTY}

# Set by ./testbench: the core version, and for each feature FEAT_<X> = yes
# (selected), no (not selected) or unsupported (selected, but the core cannot
# provide it: see PROVIDES in cores/<core>/core.env).
${CORE_VERSION}             ${EMPTY}
# UPF datapath under test: ebpf or simple-switch (./testbench --datapath).
${UPF_DATAPATH}             ebpf

*** Keywords ***
Check Container Is Running
    [Documentation]    Checks if a Docker container is running
    [Arguments]    ${container_name}
    ${result}=    Run Process    docker ps --format \{\{.Names\}\}
    ...    shell=True    stderr=STDOUT
    Should Contain    ${result.stdout}    ${container_name}
    ...    msg=Container ${container_name} is not running

Check Container Health
    [Documentation]    Checks if container is healthy (running and responsive)
    [Arguments]    ${container_name}
    ${result}=    Run Process    docker inspect --format \{\{.State.Status\}\} ${container_name}
    ...    shell=True    stderr=STDOUT
    Should Be Equal    ${result.stdout.strip()}    running
    ...    msg=Container ${container_name} is not in running state

Get Container Logs
    [Documentation]    Container logs. Use lines=all (the default) for event checks: a
    ...                long-running UPF fills any tail with heartbeat and NRF chatter.
    [Arguments]    ${container_name}    ${lines}=all
    ${result}=    Run Process    docker logs --tail ${lines} ${container_name}
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${result.rc}    0
    ...    msg=Container ${container_name} not found or not accessible
    RETURN    ${result.stdout}


Get UPF Container Name
    [Documentation]    Auto-detect the UPF container name
    @{upf_names}=    Create List    oai-upf    oai-spgwu    spgwu    upf    vpp-upf
    FOR    ${name}    IN    @{upf_names}
        ${result}=    Run Process    docker ps --filter name\=${name} --format \{\{.Names\}\}
        ...    shell=True    stderr=STDOUT
        IF    '${result.stdout.strip()}' != ''
            Log    Detected UPF container: ${result.stdout.strip()}
            RETURN    ${result.stdout.strip()}
        END
    END
    RETURN    oai-upf

Wait For Container
    [Documentation]    Waits for a container to be running
    [Arguments]    ${container_name}    ${timeout}=${CONTAINER_TIMEOUT}
    Wait Until Keyword Succeeds    ${timeout}    5s    
    ...    Check Container Is Running    ${container_name}

Execute In Container
    [Documentation]    Executes a command in a Docker container
    [Arguments]    ${container}    @{command}    ${timeout}=60s
    # Join command arguments into a single string for shell execution
    ${cmd_str}=    Catenate    SEPARATOR=${SPACE}    @{command}
    ${result}=    Run Process    docker exec ${container} ${cmd_str}
    ...    shell=True    stderr=STDOUT    timeout=${timeout}
    RETURN    ${result}

# ============================================
# MongoDB Keywords
# ============================================
Check MongoDB Is Accessible
    [Documentation]    Verifies MongoDB is accessible (tries mongosh first, then mongo)
    # Try mongosh first (newer MongoDB)
    ${result_mongosh}=    Run Process    docker exec ${MONGO_CONTAINER} mongosh ${MONGO_DATABASE} --quiet --eval "db.stats()"
    ...    shell=True    stderr=STDOUT
    IF    ${result_mongosh.rc} == 0
        Log    MongoDB is accessible via mongosh
        Set Suite Variable    ${MONGO_SHELL}    mongosh
        RETURN
    END
    # Fall back to mongo (older MongoDB)
    ${result_mongo}=    Run Process    docker exec ${MONGO_CONTAINER} mongo ${MONGO_DATABASE} --quiet --eval "db.stats()"
    ...    shell=True    stderr=STDOUT
    IF    ${result_mongo.rc} == 0
        Log    MongoDB is accessible via mongo
        Set Suite Variable    ${MONGO_SHELL}    mongo
        RETURN
    END
    Fail    MongoDB is not accessible: mongosh=${result_mongosh.stdout}, mongo=${result_mongo.stdout}

Execute MongoDB Query
    [Documentation]    Executes a MongoDB query using detected shell
    [Arguments]    ${query}
    ${result}=    Run Process    docker exec ${MONGO_CONTAINER} ${MONGO_SHELL} ${MONGO_DATABASE} --quiet --eval "${query}"
    ...    shell=True    stderr=STDOUT
    RETURN    ${result}

# ============================================
# UE Keywords
# ============================================
Get UE IP Address
    [Documentation]    Gets the UE IP address from the tunnel interface
    ${result}=    Execute In Container    ${UE_CONTAINER}    ip    addr    show    ${UE_INTERFACE}
    ${ip_match}=    Get Regexp Matches    ${result.stdout}    inet (\\d+\\.\\d+\\.\\d+\\.\\d+)    1
    IF    len($ip_match) > 0
        Set Suite Variable    ${UE_IP}    ${ip_match}[0]
        RETURN    ${ip_match}[0]
    ELSE
        Fail    Could not get UE IP address from ${UE_INTERFACE}
    END

Check UE Interface Exists
    [Documentation]    Verifies UE tunnel interface exists
    ${result}=    Execute In Container    ${UE_CONTAINER}    ip    link    show    ${UE_INTERFACE}
    Should Contain    ${result.stdout}    ${UE_INTERFACE}
    Should Contain    ${result.stdout}    UP

Install Iperf3 In Container
    [Documentation]    Installs iperf3 in a container if not present
    [Arguments]    ${container}
    ${check}=    Execute In Container    ${container}    which    iperf3
    IF    ${check.rc} != 0
        Log    Installing iperf3 in ${container}...
        ${install}=    Run Process    docker exec ${container} bash -c "apt-get update -qq && apt-get install -y iperf3"
        ...    shell=True    stderr=STDOUT    timeout=120s
    END

Log Test Start
    [Documentation]    Logs the start of a test with timestamp
    [Arguments]    ${test_name}
    ${timestamp}=    Get Current Date    result_format=%Y-%m-%d %H:%M:%S
    Log    ========== ${test_name} started at ${timestamp} ==========    console=yes

Log Test Result
    [Documentation]    Logs test result summary
    [Arguments]    ${test_name}    ${status}    ${details}=${EMPTY}
    ${timestamp}=    Get Current Date    result_format=%Y-%m-%d %H:%M:%S
    Log    [${timestamp}] ${test_name}: ${status} ${details}    console=yes

# ============================================
# UPF eBPF maps
# ============================================
Find UPF Bpftool
    [Documentation]    Path of bpftool in the UPF container. Skips (not fails) when
    ...                there is none, as the map cases cannot be checked then.
    IF    '${BPFTOOL}' != ''    RETURN    ${BPFTOOL}
    ${r}=    Run Process    docker    exec    ${UPF_CONTAINER}    sh    -c
    ...    command -v bpftool || ls /openair-upf/bin/bpftool    stderr=STDOUT
    Skip If    ${r.rc} != 0 or not $r.stdout.strip()
    ...    msg=bpftool not found in ${UPF_CONTAINER} (PATH or /openair-upf/bin) - cannot inspect BPF maps
    ${path}=    Evaluate    $r.stdout.strip().splitlines()[0]
    Set Global Variable    ${BPFTOOL}    ${path}
    RETURN    ${path}

List UPF BPF Maps
    [Documentation]    `bpftool map show` in the UPF container. Map names in it are
    ...                cut to 15 characters by the kernel: check them with
    ...                UPF BPF Map Should Be Loaded.
    ${bpftool}=    Find UPF Bpftool
    ${r}=    Run Process    docker    exec    ${UPF_CONTAINER}    ${bpftool}    map    show    stderr=STDOUT
    Skip If    ${r.rc} != 0    msg=bpftool map show failed in ${UPF_CONTAINER} (rc=${r.rc}): ${r.stdout}
    RETURN    ${r.stdout}

UPF BPF Map Should Be Loaded
    [Arguments]    ${maps}    ${map_name}
    ${kernel_name}=    Evaluate    $map_name[:15]
    Should Match Regexp    ${maps}    name ${kernel_name}\\s
    ...    msg=${map_name} absent from the loaded BPF maps

Dump UPF BPF Map
    [Documentation]    Dump one BPF map by its full name. Skips when it is not loaded.
    [Arguments]    ${map_name}
    ${bpftool}=    Find UPF Bpftool
    ${kernel_name}=    Evaluate    $map_name[:15]
    ${r}=    Run Process    docker    exec    ${UPF_CONTAINER}    ${bpftool}    map    dump    name    ${kernel_name}
    ...    stderr=STDOUT
    Skip If    ${r.rc} != 0    msg=Could not dump ${map_name} (rc=${r.rc}): ${r.stdout.strip()}
    RETURN    ${r.stdout}

# ============================================
# Features: selected / not selected / not provided by the core
# ============================================
Require Feature
    [Documentation]    Skips the case unless feature ${feat} (QER, URR, BAR, MAR, FR,
    ...                ETH) is selected for the run. A feature the core cannot
    ...                provide is reported as "not provided by <core>", which the
    ...                summaries list on their own.
    [Arguments]    ${feat}
    ${v}=    Get Variable Value    ${FEAT_${feat}}    no
    ${who}=    Get Variable Value    ${FEAT_${feat}_WHY}    ${PROVIDER} ${CORE_VERSION}
    Skip If    '${v}' == 'unsupported'
    ...    msg=${feat} not provided by ${who}: ${who} cannot deploy it (PROVIDES in cores/<core>/core.env, datapath_provides in ./testbench)
    Skip If    '${v}' != 'yes'    msg=${feat} not selected for this run (FEAT_${feat}=${v})

Core Should Install Rules
    [Documentation]    The feature is selected and enabled in the UPF; checks that the
    ...                core actually used it, i.e. its SMF installed ${feat} rules
    ...                (framed routes for FR) in the UE's PFCP session. If not, the
    ...                case skips as "not provided by <core>": the UPF-side cases of
    ...                the feature still ran, but nothing exercised the rules.
    [Arguments]    ${feat}
    Require Feature    ${feat}
    ${status}    ${n}=    Run Keyword And Ignore Error    Session Rule Count    ${feat}    ${UPF_CONTAINER}    ${UPF_DATAPATH}
    Skip If    '${status}' == 'FAIL'    msg=could not read the UPF session rules: ${n}
    ${what}=    Set Variable If    '${feat}' == 'FR'    framed route    ${feat} rule
    Skip If    ${n} == 0
    ...    msg=${feat} not provided by ${PROVIDER} ${CORE_VERSION}: its SMF installed no ${what} in the UE session
    Log    ${PROVIDER} ${CORE_VERSION} installed ${n} ${feat} rule(s) in the UPF    console=yes

Require Datapath
    [Documentation]    Skips (as n/a) unless the UPF under test runs ${datapath}. For
    ...                suites in tests/datapath/<datapath>/, which check one
    ...                datapath's internals.
    [Arguments]    ${datapath}
    Skip If    '${UPF_DATAPATH}' != '${datapath}'
    ...    msg=${datapath} datapath internals: not applicable to the ${UPF_DATAPATH} datapath
