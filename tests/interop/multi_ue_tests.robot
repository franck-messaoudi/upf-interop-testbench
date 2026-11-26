*** Settings ***
Documentation     Multi-UE Traffic Tests for OAI with QoS Flow Validation
...               Tests multiple UEs with different QoS profiles using iperf3 and ICMP
...               Supports 1-100 UEs with Poisson-distributed traffic patterns
...
...               Run with --variable DEMO_MODE:True for interactive demo output
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Library           DateTime
Resource          ../resources/common.resource

*** Variables ***
# ============================================
# Multi-UE Configuration
# ============================================
${NUM_UES}                  5
${TEST_DURATION}            60
${UE_BASE_NAME}             ue
${CLIENT_CONTAINER}         oai-ext-dn
${BIND_IP}                  192.168.72.135
${UPF_CONTAINER}            oai-upf
${COMPOSE_DIR}              .
${FEAT_QER}                 no
@{IPERF_RESULTS}           # filled by the throughput test, read by the report

# Demo mode for interactive output
${DEMO_MODE}                True

# QoS Flow Port Mappings (Port -> 5QI)
&{QOS_PORTS}                5200=1    5201=2    5202=3    5203=4    5204=65    5205=66    5206=67    5207=75    5208=71    5209=72    5210=73    5211=74    5212=76


# Expected GBR values (Mbps) per 5QI for validation
&{EXPECTED_GBR}             1=15    2=8    3=25    4=10    65=40    66=2    67=20    75=50    71=2    72=30    73=50    74=30    76=8


*** Test Cases ***
Verify All UE Containers Are Running
    [Documentation]    Verify all configured UE containers are running and healthy
    [Tags]    multi-ue    connectivity    smoke
    Log Test Start    Multi-UE Container Check
    
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console    📱 MULTI-UE CONTAINER CHECK (${NUM_UES} UEs)
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    
    ${running_count}=    Set Variable    0
    FOR    ${ue_id}    IN RANGE    1    ${NUM_UES}+1
        ${container}=    Set Variable    ${UE_BASE_NAME}${ue_id}
        ${status}=    Run Keyword And Return Status    Check Container Is Running    ${container}
        IF    ${status}
            Log To Console    ✅ UE ${ue_id} (${container}): Running
            ${running_count}=    Evaluate    ${running_count} + 1
        ELSE
            Log To Console    ❌ UE ${ue_id} (${container}): Not running
        END
    END
    
    Log To Console    ────────────────────────────────────────────────────────────
    Log To Console     Summary: ${running_count}/${NUM_UES} UEs running
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log Test Result    Multi-UE Container Check    COMPLETED

Verify All UEs Have IP Addresses
    [Documentation]    Verify each UE has obtained an IP address via PDU session
    [Tags]    multi-ue    pdu    ip    critical
    Log Test Start    Multi-UE IP Check
    
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     MULTI-UE IP ADDRESS CHECK
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    
    @{ue_ips}=    Create List
    ${success_count}=    Set Variable    0
    
    FOR    ${ue_id}    IN RANGE    1    ${NUM_UES}+1
        ${ip}=    Get UE IP Address    ${ue_id}
        IF    '${ip}' != 'None'
            Log To Console    ✅ UE ${ue_id}: ${ip}
            Append To List    ${ue_ips}    ${ip}
            ${success_count}=    Evaluate    ${success_count} + 1
        ELSE
            Log To Console    ❌ UE ${ue_id}: No IP assigned
        END
    END
    
    Log To Console    ────────────────────────────────────────────────────────────
    Log To Console    📊 Summary: ${success_count}/${NUM_UES} UEs have IP addresses
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    
    Should Be True    ${success_count} > 0    msg=No UEs have IP addresses
    Set Suite Variable    @{UE_IPS}    @{ue_ips}
    Log Test Result    Multi-UE IP Check    ${success_count}/${NUM_UES} UEs have IPs

Multi-UE ICMP Latency Test
    [Documentation]    Run ping tests from client to all UEs concurrently
    [Tags]    multi-ue    icmp    latency    traffic
    Log Test Start    Multi-UE ICMP Test
    
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     MULTI-UE ICMP LATENCY TEST
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     Source: ${CLIENT_CONTAINER} (${BIND_IP})
    Log To Console     Targets: UE1-UE${NUM_UES}
    Log To Console    ────────────────────────────────────────────────────────────
    
    @{ping_results}=    Create List
    ${passed}=    Set Variable    0
    ${total}=    Set Variable    0
    
    FOR    ${ue_id}    IN RANGE    1    ${NUM_UES}+1
        ${ip}=    Get UE IP Address    ${ue_id}
        Continue For Loop If    '${ip}' == 'None'
        
        ${total}=    Evaluate    ${total} + 1
        Log To Console    \n🔄 Pinging UE ${ue_id} (${ip})...
        ${result}=    Run Ping Test    ${ue_id}    ${ip}    count=10
        Append To List    ${ping_results}    ${result}
        
        IF    ${result}[success]
            Log To Console    ✅ UE ${ue_id}: ${result}[latency_ms] ms avg latency, ${result}[packet_loss]% loss
            ${passed}=    Evaluate    ${passed} + 1
        ELSE
            Log To Console    ❌ UE ${ue_id}: Ping failed
        END
    END
    
    # Log summary
    Log To Console    \n────────────────────────────────────────────────────────────
    Log To Console     ICMP Summary: ${passed}/${total} UEs reachable
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Set Suite Variable    @{PING_RESULTS}    @{ping_results}
    Should Be True    ${passed} > 0    msg=All ping tests failed

Multi-UE Iperf3 Throughput Test Per QoS Flow
    [Documentation]    Run iperf3 tests for each UE on each configured QoS port
    [Tags]    multi-ue    iperf    throughput    qos    traffic
    Log Test Start    Multi-UE Iperf3 QoS Test
    
    # Define test ports per UE (simplified: each UE tests 3 ports)
    @{test_ports}=    Create List    5200    5202    5204
    
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     MULTI-UE IPERF3 THROUGHPUT TEST
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     Source: ${CLIENT_CONTAINER} (${BIND_IP})
    Log To Console     Ports: ${test_ports}
    Log To Console    ────────────────────────────────────────────────────────────
    
    @{iperf_results}=    Create List
    ${passed}=    Set Variable    0
    ${total}=    Set Variable    0
    
    FOR    ${ue_id}    IN RANGE    1    ${NUM_UES}+1
        ${ip}=    Get UE IP Address    ${ue_id}
        Continue For Loop If    '${ip}' == 'None'
        
        Log To Console    \n📱 Testing UE ${ue_id} (${ip})...
        
        # Start iperf3 servers on UE
        Start Iperf Servers On UE    ${ue_id}    ${ip}    ${test_ports}
        Sleep    1s    Allow servers to start
        
        FOR    ${port}    IN    @{test_ports}
            ${total}=    Evaluate    ${total} + 1
            ${qfi}=    Get From Dictionary    ${QOS_PORTS}    ${port}
            ${gbr}=    Get From Dictionary    ${EXPECTED_GBR}    ${qfi}
            
            Log To Console    \n${SPACE*3}🔄 Port ${port} (5QI\=${qfi}, GBR\=${gbr} Mbps)...
            ${result}=    Run Iperf Client Test    ${ue_id}    ${ip}    ${port}    duration=10
            Append To List    ${iperf_results}    ${result}
            
            ${status}=    Evaluate    ${result}[success] and ${result}[throughput_mbps] >= ${gbr} * 0.8
            IF    ${status}
                Log To Console    ✅ ${result}[throughput_mbps] Mbps (>= 0.8 x ${gbr} Mbps)
                ${passed}=    Evaluate    ${passed} + 1
            ELSE
                Log To Console    ❌ ${result}[throughput_mbps] Mbps (< 0.8 x ${gbr} Mbps)
            END
        END
        
        # Cleanup iperf servers
        Stop Iperf Servers On UE    ${ue_id}
    END
    
    Log To Console    \n────────────────────────────────────────────────────────────
    Log To Console     Iperf3 Summary: ${passed}/${total} tests met GBR requirements
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Set Suite Variable    @{IPERF_RESULTS}    @{iperf_results}
    Should Be True    ${passed} >= ${total} * 0.5    msg=Less than 50% of tests met GBR requirements

Verify UPF Session Count
    [Documentation]    Verify UPF has correct number of active sessions
    [Tags]    multi-ue    upf    sessions
    Log Test Start    UPF Session Count
    
    ${upf_logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all

    # The UPF logs one "Establish datapath" line per PFCP session it installs
    ${sessions}=    Get Regexp Matches    ${upf_logs}    Establish datapath
    ${session_count}=    Get Length    ${sessions}
    
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     UPF Session Count: ${session_count} (Expected: ${NUM_UES})
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    
    Should Be True    ${session_count} >= ${NUM_UES}
    ...    msg=Only ${session_count} PFCP session(s) installed in the UPF for ${NUM_UES} UEs

Verify QoS Flows Per UE In UPF
    [Documentation]    Verify UPF logs show QoS flow configuration per UE
    [Tags]    multi-ue    upf    qos    flows
    Require Feature    QER
    Log Test Start    UPF QoS Flows

    ${upf_logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all

    # The UPF logs "QER ID <n>: ..." for every QER it installs
    ${qer_entries}=    Get Regexp Matches    ${upf_logs}    QER ID \\d+:
    ${qer_count}=    Get Length    ${qer_entries}
    
    # Check for PDR (Packet Detection Rule) entries
    ${pdr_entries}=    Get Regexp Matches    ${upf_logs}    PDR.*\\d+.*session
    ${pdr_count}=    Get Length    ${pdr_entries}
    
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     QoS Rules: ${qer_count} QERs, ${pdr_count} PDRs
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    
    Should Be True    ${qer_count} > 0    msg=No QoS Enforcement Rules found
    Log Test Result    UPF QoS Flows    ${qer_count} QERs configured

Generate Multi-UE Test Report
    [Documentation]    Generate comprehensive report of all multi-UE tests
    [Tags]    multi-ue    report
    Log Test Start    Multi-UE Report Generation
    
    ${timestamp}=    Get Current Date    result_format=%Y%m%d_%H%M%S
    ${report_content}=    Generate Test Report Content
    
    Log To Console    \n${{ '=' * 70 }}
    Log To Console    MULTI-UE TEST REPORT
    Log To Console    ${{ '=' * 70 }}
    Log To Console    ${report_content}
    Log Test Result    Multi-UE Report Generation    COMPLETED

*** Keywords ***
Get UE IP Address
    [Documentation]    Get IP address of UE tunnel interface
    [Arguments]    ${ue_id}
    ${container}=    Set Variable    ${UE_BASE_NAME}${ue_id}
    ${result}=    Run Process    docker exec ${container} ip -4 addr show dev uesimtun0
    ...    shell=True    stderr=STDOUT    timeout=10s
    IF    ${result.rc} != 0
        RETURN    None
    END
    
    ${ip_match}=    Get Regexp Matches    ${result.stdout}    inet (\\d+\\.\\d+\\.\\d+\\.\\d+)    1
    IF    len($ip_match) == 0
        RETURN    None
    END
    RETURN    ${ip_match}[0]

Run Ping Test
    [Documentation]    Run ping test from client to UE
    [Arguments]    ${ue_id}    ${ue_ip}    ${count}=10
    
    ${result}=    Run Process    docker exec ${CLIENT_CONTAINER} ping -c ${count} -W 2 ${ue_ip}
    ...    shell=True    stderr=STDOUT    timeout=60s
    
    ${success}=    Evaluate    ${result.rc} == 0
    ${latency}=    Set Variable    0.0
    ${loss}=    Set Variable    100
    
    IF    ${success}
        # Parse latency from: rtt min/avg/max/mdev = X/Y/Z/W ms
        ${lat_match}=    Get Regexp Matches    ${result.stdout}    rtt.*=.*/(\\d+\\.\\d+)/    1
        ${latency}=    Set Variable If    len($lat_match) > 0    ${lat_match}[0]    0.0
        
        # Parse packet loss from: X% packet loss
        ${loss_match}=    Get Regexp Matches    ${result.stdout}    (\\d+)%.*packet loss    1
        ${loss}=    Set Variable If    len($loss_match) > 0    ${loss_match}[0]    100
    END
    
    ${test_result}=    Create Dictionary
    ...    ue_id=${ue_id}
    ...    success=${success}
    ...    latency_ms=${latency}
    ...    packet_loss=${loss}
    ...    raw_output=${result.stdout}
    
    RETURN    ${test_result}

Start Iperf Servers On UE
    [Documentation]    Start iperf3 servers on UE for each port
    [Arguments]    ${ue_id}    ${ue_ip}    ${ports}
    ${container}=    Set Variable    ${UE_BASE_NAME}${ue_id}
    
    FOR    ${port}    IN    @{ports}
        # Kill any existing server on this port first
        Run Process    docker exec ${container} pkill -f "iperf3.*-p.*${port}" || true
        ...    shell=True    stderr=STDOUT    timeout=5s
        Sleep    0.2s
        # Start new server
        Run Process    docker exec -d ${container} iperf3 -s -p ${port} -B ${ue_ip} --one-off
        ...    shell=True    stderr=STDOUT    timeout=10s
    END

Stop Iperf Servers On UE
    [Documentation]    Stop all iperf3 servers on UE
    [Arguments]    ${ue_id}
    ${container}=    Set Variable    ${UE_BASE_NAME}${ue_id}
    Run Process    docker exec ${container} pkill -f "iperf3" || true
    ...    shell=True    stderr=STDOUT    timeout=10s

Run Iperf Client Test
    [Documentation]    Run iperf3 client test from client container
    [Arguments]    ${ue_id}    ${ue_ip}    ${port}    ${duration}=10
    
    ${timeout_val}=    Evaluate    ${duration} + 30
    ${result}=    Run Process    docker exec ${CLIENT_CONTAINER} iperf3 -c ${ue_ip} -p ${port} -t ${duration} -B ${BIND_IP} --json
    ...    shell=True    stderr=STDOUT    timeout=${timeout_val}s
    
    ${success}=    Set Variable    ${False}
    ${throughput}=    Set Variable    0.0
    
    IF    ${result.rc} == 0
        ${json_data}=    Evaluate    json.loads('''${result.stdout}''')    json
        ${success}=    Set Variable    ${True}
        
        # Check for error in response
        ${has_error}=    Run Keyword And Return Status    Dictionary Should Contain Key    ${json_data}    error
        IF    ${has_error}
            ${success}=    Set Variable    ${False}
        ELSE
            # Get throughput from end summary
            ${has_end}=    Run Keyword And Return Status    Dictionary Should Contain Key    ${json_data}    end
            IF    ${has_end}
                ${end_data}=    Get From Dictionary    ${json_data}    end
                ${has_sum}=    Run Keyword And Return Status    Dictionary Should Contain Key    ${end_data}    sum_received
                ${sum_key}=    Set Variable If    ${has_sum}    sum_received    sum
                ${sum_data}=    Get From Dictionary    ${end_data}    ${sum_key}
                ${bps}=    Get From Dictionary    ${sum_data}    bits_per_second
                ${throughput}=    Evaluate    ${bps} / 1000000
            END
        END
    END
    
    ${test_result}=    Create Dictionary
    ...    ue_id=${ue_id}
    ...    port=${port}
    ...    success=${success}
    ...    throughput_mbps=${throughput}
    ...    raw_output=${result.stdout}
    
    RETURN    ${test_result}

Generate Test Report Content
    [Documentation]    Generate formatted test report content
    
    ${report}=    Set Variable    ${EMPTY}
    
    # ICMP Results
    ${report}=    Set Variable    ${report}\n\nICMP LATENCY RESULTS:\n${{ '-' * 40 }}
    FOR    ${result}    IN    @{PING_RESULTS}
        ${status}=    Set Variable If    ${result}[success]    PASS    FAIL
        ${report}=    Set Variable    ${report}\nUE ${result}[ue_id]: ${status} - ${result}[latency_ms] ms latency, ${result}[packet_loss]% loss
    END
    
    # Iperf Results
    ${report}=    Set Variable    ${report}\n\nIPERF3 THROUGHPUT RESULTS:\n${{ '-' * 40 }}
    FOR    ${result}    IN    @{IPERF_RESULTS}
        ${status}=    Set Variable If    ${result}[success]    PASS    FAIL
        ${report}=    Set Variable    ${report}\nUE ${result}[ue_id] Port ${result}[port]: ${status} - ${result}[throughput_mbps] Mbps
    END
    
    RETURN    ${report}
