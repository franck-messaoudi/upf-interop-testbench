*** Settings ***
Documentation     Usage reporting (URR, TS 29.244 §5.2.2) between the OAI SMF and the OAI UPF.
...
...               With the urr feature, cores/oai/core.env turns enable_usage_reporting on
...               in the SMF, which then installs this URR in every PDU session
...               (oai-cn5g-smf smf_procedure.cpp, pfcp_create_urr):
...                 Measurement Method VOLUM + DURAT, Reporting Triggers PERIO + VOLTH +
...                 TIMTH, Measurement Period 10 s, Volume Threshold DL 1000 B,
...                 Time Threshold 5 s.
...               The SMF logs every Usage Report it receives ("Trigger -> ...",
...               "UR-SEQN -> ...", "Volume ... Downlink -> ..."), which is what these
...               cases read, plus the N4 capture for the IE encoding and, with NWDAF,
...               the analytics built from the reports.
...
...               eBPF: the XDP program counts and raises watermark events, the UPF
...               control plane (control/usage) evaluates the triggers. simple-switch
...               only sends a periodic report every 30 s, so the trigger-specific cases
...               are n/a there.
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Library           DateTime
Resource          ../resources/common.resource

Suite Setup       Usage Reporting Suite Setup

*** Variables ***
${PROVIDER}            oai
${DN_CONTAINER}        oai-ext-dn
${GATEWAY_URL}         http://127.0.0.1
# kong.yml routes match on this Host only: any other Host gets 404 "no Route matched"
${GATEWAY_HOST}         oai-nwdaf-nbi-gateway
${ANALYTICS_PATH}      /nnwdaf-analyticsinfo/v1/analytics
${DB_CONTAINER}        oai-nwdaf-database
${CAPTURE_IMAGE}       oaisoftwarealliance/trf-gen-cn5g:latest
${CAPTURE_DIR}         /tmp/tb_usage_reporting
${NWDAF}               no
# SMF log labels (oai-cn5g-smf smf_context.cpp, handle_report_request)
${SMF_TIMTH}           Trigger${SPACE * 9}-> Time Threshold
${SMF_PERIO}           Trigger${SPACE * 9}-> Periodic Reporting
${SMF_VOLTH}           Trigger${SPACE * 9}-> Volume Threshold

*** Test Cases ***
Verify Usage Reporting Enabled On UPF And SMF
    [Documentation]    Both ends are switched on: the UPF runs with enable_urr: yes (the
    ...                testbench sets it from the urr feature) and the SMF with
    ...                enable_usage_reporting: yes for the UPF (cores/oai/core.env prepare).
    ...                Reads the config each container actually mounted.
    [Tags]    urr    usage-report    config
    Require Usage Reporting
    ${upf}=    Run Process    docker exec ${UPF_CONTAINER} cat /openair-upf/etc/config.yaml
    ...    shell=True    stderr=STDOUT
    Should Match Regexp    ${upf.stdout}    (?m)^\\s*enable_urr:\\s*yes\\b
    ...    msg=the UPF runs with enable_urr off
    ${smf}=    Run Process    docker exec ${SMF_CONTAINER} cat /openair-smf/etc/config.yaml
    ...    shell=True    stderr=STDOUT
    Should Match Regexp    ${smf.stdout}    (?m)^\\s*enable_usage_reporting:\\s*yes\\b
    ...    msg=the SMF runs with enable_usage_reporting off: it installs no URR
    Should Not Match Regexp    ${smf.stdout}    (?m)^\\s*enable_usage_reporting:\\s*no\\b

Verify UPF Started Usage Reporting
    [Documentation]    eBPF: the UPF wired control/usage to the URR maps and started the
    ...                ring buffer consumer for watermark events.
    [Tags]    urr    usage-report    ebpf
    Require Usage Reporting    ebpf
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}
    Should Contain    ${logs}    Usage reporting started
    Should Contain    ${logs}    watermark event consumer started
    ...    msg=no ring buffer consumer: volume thresholds cannot be reported
    Should Not Contain    ${logs}    ring_buffer__new failed

Verify SMF Installed A URR
    [Documentation]    The SMF put a URR in the UE session (rules bitmask on eBPF, UPF
    ...                log on simple-switch). Without it nothing below can be reported.
    [Tags]    urr    usage-report    provision
    Require Usage Reporting
    Core Should Install Rules    URR

Verify Time Based Reports Without Traffic
    [Documentation]    TIMTH (5 s) and PERIO (10 s) fire on the UPF's timer, so they
    ...                reach the SMF although the UE sends nothing.
    [Tags]    urr    usage-report    timer    ebpf
    Require Usage Reporting    ebpf
    Wait Until Keyword Succeeds    40s    3s    SMF Log Should Contain    ${SMF_TIMTH}
    Wait Until Keyword Succeeds    40s    3s    SMF Log Should Contain    ${SMF_PERIO}

Verify Periodic Reports On Simple Switch
    [Documentation]    simple-switch: the UPF sends a periodic report every 30 s.
    [Tags]    urr    usage-report    timer    simple-switch
    Require Usage Reporting    simple-switch
    Wait Until Keyword Succeeds    70s    5s    SMF Log Should Contain    ${SMF_PERIO}

Verify Volume Threshold Report After Downlink Traffic
    [Documentation]    Each echo reply carries more than 1000 bytes downlink: the XDP
    ...                watermark fires and the UPF reports VOLTH without waiting for a
    ...                timer.
    [Tags]    urr    usage-report    volume    ebpf    traffic
    Require Usage Reporting    ebpf
    ${before}=    Count In SMF Log    ${SMF_VOLTH}
    Ping UE From DN    count=3    size=1200
    Wait Until Keyword Succeeds    20s    2s    SMF Log Count Should Exceed    ${SMF_VOLTH}    ${before}

Verify Reported Downlink Volume Matches Traffic
    [Documentation]    Sum of the downlink volumes the SMF received since the traffic
    ...                started: at least the ICMP payload sent, and not wildly more (the
    ...                UPF counts whole frames, so headers add up to ~10 %).
    [Tags]    urr    usage-report    volume    accuracy    ebpf    traffic
    Require Usage Reporting    ebpf
    ${count}=    Set Variable    ${20}
    ${size}=    Set Variable    ${1400}
    Sleep    6s    # let the current window close (TIMTH 5 s)
    ${since}=    Get Current Date    UTC    result_format=%Y-%m-%dT%H:%M:%SZ
    Ping UE From DN    count=${count}    size=${size}
    Sleep    12s   # every window that saw this traffic is reported by now
    ${dl}=    Sum SMF Downlink Volume Since    ${since}
    ${min}=    Evaluate    ${count} * ${size}
    ${max}=    Evaluate    ${count} * (${size} + 100) * 2
    Log    SMF received ${dl} downlink bytes for ${count} x ${size} B echo replies    console=yes
    Should Be True    ${min} <= ${dl} <= ${max}
    ...    msg=reported downlink volume ${dl} B outside [${min}, ${max}] for ${count} x ${size} B replies

Verify UR-SEQN Increases By One
    [Documentation]    UR-SEQN (§8.2.71) counts the reports of a URR: 0, 1, 2, ...
    [Tags]    urr    usage-report    sequence
    Require Usage Reporting
    # simple-switch reports every 30 s, and only when traffic moved since the
    # last report: keep a little traffic flowing while waiting for three.
    ${ok}=    Run Keyword And Return Status
    ...    Wait Until Keyword Succeeds    120s    5s    SMF Should Have Reports    3
    @{seqns}=    SMF UR-SEQN List
    ${n}=    Get Length    ${seqns}
    Skip If    ${n} < 3    msg=only ${n} report(s) received in 120 s
    FOR    ${i}    IN RANGE    1    ${n}
        ${prev}=    Evaluate    int($seqns[${i} - 1])
        ${cur}=    Evaluate    int($seqns[${i}])
        Should Be Equal As Integers    ${cur}    ${prev + 1}
        ...    msg=UR-SEQN went from ${prev} to ${cur} (reports ${i - 1} -> ${i})
    END

Verify Usage Report Encoding On N4
    [Documentation]    Captures N4 for 12 s and decodes the Session Report Requests:
    ...                Report Type USAR, Usage Report IE with URR ID,
    ...                Start / End Time as NTP timestamps of today (not 1900 / 2036),
    ...                Volume and Duration Measurement.
    [Tags]    urr    usage-report    n4    encoding    ebpf
    Require Usage Reporting    ebpf
    ${pcap}=    Capture N4    12
    ${r}=    Decode In Capture Container    ${pcap}
    ...    -Y 'pfcp.msg_type == 56' -T fields -E separator='|' -e pfcp.report_type.usar -e pfcp.urr_id -e pfcp.start_time -e pfcp.end_time -e pfcp.volume_measurement.dlvol -e pfcp.duration_measurement
    @{lines}=    Split To Lines    ${r}
    Should Not Be Empty    ${lines}    msg=no PFCP Session Report Request in 12 s of N4
    Log    ${r}    console=yes
    ${year}=    Get Current Date    UTC    result_format=%Y
    ${first}=    Set Variable    ${lines}[0]
    @{f}=    Split String    ${first}    |
    Should Match Regexp    ${f}[0]    ^(1|True)$    msg=Report Type is not USAR: '${f}[0]'
    Should Not Be Empty    ${f}[1]    msg=no URR ID in the Usage Report
    Should Contain    ${f}[2]    ${year}    msg=Start Time does not decode to ${year}: '${f}[2]' (NTP encoding?)
    Should Contain    ${f}[3]    ${year}    msg=End Time does not decode to ${year}: '${f}[3]'
    Should Not Be Empty    ${f}[4]    msg=no downlink volume in the Volume Measurement
    Should Not Be Empty    ${f}[5]    msg=no Duration Measurement although the URR measures DURAT

Verify Data Plane Still Works With Usage Reporting
    [Documentation]    Counting and watermark checks in XDP must not drop traffic.
    [Tags]    urr    usage-report    traffic
    Require Usage Reporting
    Ping UE From DN    count=5    size=56

Verify NWDAF Stored The Usage Reports
    [Documentation]    The SMF forwards every report to the NWDAF (QOS_MON event): its
    ...                SBI stores them in mongo testing.smf (qosmonlist[].customized_data
    ...                .usagereport). There must be reports with downlink volume.
    [Tags]    urr    usage-report    nwdaf
    Require Usage Reporting
    Skip If    '${NWDAF}' != 'yes'    msg=NWDAF not deployed (set NWDAF_DIR)
    # In a variable: the '=' of the JavaScript would read as named arguments.
    ${js}=    Set Variable
    ...    let n=0,dl=0; db.smf.find().forEach(d=>(d.qosmonlist||[]).forEach(q=>{n++; dl+=Number(((q.customized_data||{}).usagereport||{}).volume?.downlink||0)})); print(n+" "+dl)
    ${r}=    Run Process    docker exec -i ${DB_CONTAINER} mongosh testing --quiet --eval '${js}'
    ...    shell=True    timeout=30s
    @{v}=    Split String    ${r.stdout.strip()}
    Log    NWDAF stored ${v}[0] usage reports, ${v}[1] downlink bytes in total    console=yes
    Should Be True    int($v[0]) > 0    msg=no usage report stored by the NWDAF (QOS_MON)
    Should Be True    int($v[1]) > 0    msg=the stored usage reports carry no downlink volume

Verify NWDAF UE Communication Analytics
    [Documentation]    The NWDAF builds UE_COMMUNICATION analytics from the usage reports:
    ...                over the last 10 minutes they must show downlink traffic.
    [Tags]    urr    usage-report    nwdaf    analytics
    Require Usage Reporting
    Skip If    '${NWDAF}' != 'yes'    msg=NWDAF not deployed (set NWDAF_DIR)
    ${start}=    Get Current Date    UTC    -10 min    result_format=%Y-%m-%dT%H:%M:%S.000Z
    ${end}=    Get Current Date    UTC    +1 min    result_format=%Y-%m-%dT%H:%M:%S.000Z
    ${q}=    Evaluate    urllib.parse.urlencode({"event-id": "UE_COMMUNICATION", "ana-req": json.dumps({"startTs": $start, "endTs": $end}), "event-filter": "{}", "supported-features": "{}", "tgt-ue": "{}"})    modules=urllib.parse,json
    ${r}=    Run Process    curl -s -H "Host: ${GATEWAY_HOST}" -w '\\n\%{http_code}' "${GATEWAY_URL}${ANALYTICS_PATH}?${q}"    shell=True    timeout=30s
    @{parts}=    Split String From Right    ${r.stdout}    \n    1
    Log    UE_COMMUNICATION -> HTTP ${parts}[1]: ${parts}[0]    console=yes
    Should Be Equal    ${parts}[1]    200
    ${dl}=    Evaluate    sum(int(((u.get("trafChar") or {}).get("dlVol") or 0)) for u in json.loads($parts[0]).get("ueComms", []))    modules=json
    Should Be True    ${dl} > 0    msg=UE_COMMUNICATION analytics show no downlink volume

*** Keywords ***
SMF Should Have Reports
    [Arguments]    ${count}
    Ping UE From DN    2
    @{seqns}=    SMF UR-SEQN List
    ${n}=    Get Length    ${seqns}
    Should Be True    ${n} >= ${count}    msg=only ${n} report(s)

Usage Reporting Suite Setup
    ${ip}=    Run Keyword And Ignore Error    Get UE IP Address
    Run Process    mkdir -p ${CAPTURE_DIR}    shell=True

Require Usage Reporting
    [Documentation]    URR selected on the OAI core, and optionally a given datapath.
    [Arguments]    ${datapath}=${EMPTY}
    Require Feature    URR
    Skip If    '${PROVIDER}' != 'oai'
    ...    msg=only the OAI core is set up to install a reporting URR (enable_usage_reporting)
    IF    '${datapath}' != '${EMPTY}'
        Skip If    '${UPF_DATAPATH}' != '${datapath}'
        ...    msg=checks the ${datapath} usage reporting; not applicable to ${UPF_DATAPATH}
    END

SMF Log Should Contain
    [Arguments]    ${text}
    ${logs}=    Get Container Logs    ${SMF_CONTAINER}
    Should Contain    ${logs}    ${text}

Count In SMF Log
    [Arguments]    ${text}
    ${logs}=    Get Container Logs    ${SMF_CONTAINER}
    ${n}=    Get Count    ${logs}    ${text}
    RETURN    ${n}

SMF Log Count Should Exceed
    [Arguments]    ${text}    ${before}
    ${n}=    Count In SMF Log    ${text}
    Should Be True    ${n} > ${before}    msg=no new '${text}' report (still ${n})

SMF UR-SEQN List
    ${logs}=    Get Container Logs    ${SMF_CONTAINER}
    @{seqns}=    Get Regexp Matches    ${logs}    UR-SEQN\\s+-> (\\d+)    1
    RETURN    @{seqns}

Sum SMF Downlink Volume Since
    [Documentation]    Sum of "Volume ... Downlink -> N" lines logged by the SMF since ${since}.
    [Arguments]    ${since}
    ${r}=    Run Process    docker logs --since ${since} ${SMF_CONTAINER} 2>&1    shell=True
    ${text}=    Set Variable    ${r.stdout}
    # The volume block is "Volume Total -> T" followed by "Uplink -> U" and "Downlink -> D".
    @{dl}=    Get Regexp Matches    ${text}    Volume Total\\s+-> \\d+[^\\n]*\\n[^\\n]*Uplink\\s+-> \\d+[^\\n]*\\n[^\\n]*Downlink -> (\\d+)    1
    ${sum}=    Evaluate    sum(int(x) for x in $dl)
    RETURN    ${sum}

Ping UE From DN
    [Arguments]    ${count}=3    ${size}=56
    ${ue_ip}=    Get UE IP Address
    ${r}=    Run Process    docker exec ${DN_CONTAINER} ping -c ${count} -s ${size} -i 0.3 -W 2 ${ue_ip}
    ...    shell=True    stderr=STDOUT    timeout=60s
    Should Contain    ${r.stdout}    bytes from    msg=DN -> UE ping failed: ${r.stdout}

Capture N4
    [Documentation]    tcpdump on the demo-oai bridge (N4) in a helper container on the
    ...                host network, as deep-inspect does; returns the pcap path.
    [Arguments]    ${seconds}
    ${pcap}=    Set Variable    n4_usage.pcap
    ${r}=    Run Process
    ...    docker run --rm --net host --cap-add NET_ADMIN --cap-add NET_RAW -v ${CAPTURE_DIR}:/cap --entrypoint timeout ${CAPTURE_IMAGE} ${seconds} tcpdump -U -i demo-oai -s 0 -w /cap/${pcap} udp port 8805
    ...    shell=True    stderr=STDOUT    timeout=${{ int($seconds) + 30 }}s
    File Should Exist    ${CAPTURE_DIR}/${pcap}    msg=N4 capture failed: ${r.stdout}
    RETURN    ${pcap}

Decode In Capture Container
    [Arguments]    ${pcap}    ${args}
    ${r}=    Run Process
    ...    docker run --rm -v ${CAPTURE_DIR}:/cap --entrypoint tshark ${CAPTURE_IMAGE} -r /cap/${pcap} ${args} 2>/dev/null
    ...    shell=True    timeout=60s
    RETURN    ${r.stdout.strip()}
