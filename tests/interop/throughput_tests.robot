*** Settings ***
Documentation     QoS-Aware Iperf3 Throughput Tests for OAI-UPF
...               Tests respect PCC rule filter descriptions:
...               - iperf3 server runs on UE (12.1.1.x:port)
...               - iperf3 client runs on DN (192.168.72.135) connecting TO UE
...               - Traffic direction: DN → UE (downlink)
...
...               Provider-aware: OAI runs all QoS tests, Open5GS/Free5GC runs basic tests
...               UE-aware: Each UE has different PCC policies configured
...
...               Run with: robot --variable PROVIDER:oai --variable UE_ID:1 tests/iperf_tests.robot
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          ../resources/common.resource

*** Variables ***
# ============================================
# Provider Configuration (override via CLI: --variable PROVIDER:oai)
# ============================================
${PROVIDER}                 oai
${UE_ID}                    1

# Selected UPF features (set by the runner from the user's hex choice).
# QoS-enforcement tests only make sense when QER was enabled in the UPF.
${FEAT_QER}                 no
${FEAT_URR}                 no
${FEAT_BAR}                 no
${FEAT_MAR}                 no

# ============================================
# Container Configuration
# ============================================
${CLIENT_CONTAINER}         oai-ext-dn
${DN_BIND_IP}               192.168.72.135
${UE_SUBNET}                12.1.1.0/24
${UE_INTERFACE}             uesimtun0
${DEFAULT_DURATION}         10

# Demo mode - shows interactive output
${DEMO_MODE}                True

# ============================================
# QoS Flow Port Mapping from PCC rules
# Port → 5QI mapping based on pcc_rules.yaml
# ============================================
&{QOS_PORT_5QI}             5200=1    5201=2    5202=3    5203=4    5204=65    5205=66    5206=67    5207=75    5208=71    5209=72    5210=73    5211=74    5212=76

# 5QI → Port
# 1  → 5200
# 2  → 5201
# 3  → 5202
# 4  → 5203
# 65 → 5204
# 66 → 5205
# 67 → 5206
# 75 → 5207
# 71 → 5208
# 72 → 5209
# 73 → 5210
# 74 → 5211
# 76 → 5212


# ============================================
# Expected GBR values (Mbps downlink) from qos_data.yaml
# ============================================
&{QOS_GBR_DL}               1=15    2=8    3=25    4=10    65=40    66=2    67=20    75=50    71=2    72=30    73=50    74=30    76=8

# ============================================
# Expected MBR values (Mbps downlink) from qos_data.yaml
# ============================================
&{QOS_MBR_DL}               1=20    2=25    3=80    4=12    65=50    66=5    67=30    75=70    71=10    72=40    73=60    74=50   76=10

# ============================================
# 5QI Service Type Names for display
# ============================================
&{QOS_5QI_NAMES}            1=Conversational Voice    2=Conversational Video    3=Real-time Gaming    4=Non-Conv Video    65=MC-PTT    66=Low Latency eMBB    67=MC Data    75=V2X    71=Live UL Stream    72=Live DL Stream    73=AR/VR Stream    74=Cloud Gaming    76=Live UL Stream 2

# GBR tolerance (allow 80% of expected)
${GBR_TOLERANCE}            0.8

# MBR Max Tolerance (allow 120% of expected)
${MBR_MAX_TOLERANCE}            1.2

# ============================================
# UE-SPECIFIC QOS POLICIES PER PROVIDER
# Format: UE_ID → list of ports to test
# UPDATE THESE BASED ON YOUR pcc_rules.yaml and policy_decision.yaml
# ============================================

# OAI Provider: Full QoS testing per UE
# Each UE may have different PCC rules assigned
# Ports correspond to: 5200=5QI1, 5201=5QI2, 5202=5QI3, etc.

&{OAI_UE_POLICIES}
...    1=5200,5201,5202,5205,5206,5207,5208
...    2=5200,5204,5206
...    3=5200
...    4=5200,5210
...    5=5200,5210,5202,5212
...    6=5202,5203,5204,5205,5206
...    7=5200
...    8=5209,5210,5211,5212
...    9=5202,5203,5204,5205,5206,5207,5208
...    10=5204,5205,5206,5207,5208,5203
...    11=5200,5204,5209
...    12=5202,5203
...    13=5205,5206,5207
...    14=5208
...    15=5200,5201,5202,5203
...    16=5210,5211
...    17=5204,5212
...    18=5201
...    19=5202,5205,5208,5211
...    20=5200,5204,5206,5207,5209
...    21=5201,5202,5203
...    22=5200,5204,5205
...    23=5206,5207
...    24=5208,5209
...    25=5210,5211,5212
...    26=5200
...    27=5202,5204
...    28=5205,5206,5207
...    29=5208
...    30=5200,5201
...    31=5203,5204,5205
...    32=5206
...    33=5207,5208,5209
...    34=5210
...    35=5200,5202,5203
...    36=5204,5206
...    37=5201,5205
...    38=5208,5212
...    39=5200
...    40=5209,5210
...    41=5200,5201,5202
...    42=5203
...    43=5204,5205
...    44=5206,5207,5208
...    45=5209
...    46=5210,5211
...    47=5212
...    48=5200,5204
...    49=5202,5206
...    50=5201,5203,5205
...    51=5207
...    52=5208,5209
...    53=5210
...    54=5200,5206,5212
...    55=5204
...    56=5202,5203
...    57=5205,5207
...    58=5208
...    59=5209,5210
...    60=5201
...    61=5200,5201
...    62=5202
...    63=5203,5204
...    64=5205
...    65=5206,5207
...    66=5208
...    67=5209,5210
...    68=5211
...    69=5212
...    70=5200,5202,5204
...    71=5206
...    72=5207,5208
...    73=5209
...    74=5210,5211
...    75=5212
...    76=5201,5203
...    77=5205
...    78=5206,5208
...    79=5209
...    80=5200,5210
...    81=5201
...    82=5202,5203
...    83=5204
...    84=5205,5206
...    85=5207
...    86=5208,5209
...    87=5210
...    88=5211,5212
...    89=5200
...    90=5201,5204
...    91=5202
...    92=5203,5205
...    93=5206
...    94=5207,5208
...    95=5209
...    96=5210,5212
...    97=5200,5202
...    98=5203
...    99=5204,5206
...    100=5207,5211
...    default=5200


# Open5GS Provider: Basic QoS testing (typically only default bearer)
&{OPEN5GS_UE_POLICIES}
...    1=5200
...    2=5200
...    3=5200
...    default=5200

# Free5GC Provider: Basic QoS testing
&{FREE5GC_UE_POLICIES}
...    1=5200
...    2=5200
...    3=5200
...    default=5200

*** Test Cases ***
Verify UE Has Network Connectivity Via DN
    [Documentation]    Test ICMP connectivity per PCC rule: permit out icmp from any to assigned
    ...                Ping FROM DN (oai-ext-dn) TO UE
    [Tags]    ${PROVIDER}    connectivity    icmp    qos    prerequisite
    Skip If    '${FEAT_ETH}' == 'yes'
    ...    msg=UPF is in Ethernet (L2) mode (ETH selected) - IP data-plane connectivity is not applicable
    Log Test Start    UE${UE_ID} Connectivity via DN
    
    ${ue_ip}=    Get UE IP Address
    Should Not Be Empty    ${ue_ip}    msg=UE${UE_ID} has no IP address
    
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     PING TEST: DN (${CLIENT_CONTAINER}) → UE${UE_ID} (${ue_ip})
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     Provider: ${PROVIDER}
    Log To Console     UE: ue${UE_ID}
    Log To Console    ────────────────────────────────────────────────────────────
    
    ${result}=    Run Process    docker exec ${CLIENT_CONTAINER} ping -c 5 -W 2 ${ue_ip}
    ...    shell=True    stderr=STDOUT    timeout=30s
    
    # Show ping output for demo
    Log To Console    \n${result.stdout}\n
    
    Should Contain    ${result.stdout}    bytes from
    Should Not Contain    ${result.stdout}    100% packet loss

    # Extract and display latency
    ${latency_line}=    Get Lines Containing String    ${result.stdout}    rtt min/avg/max
    Log To Console     Ping successful! ${latency_line}
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log Test Result    UE${UE_ID} Connectivity via DN    PASS - Ping from DN to UE works

#Run QoS Iperf Tests For UE
#    [Documentation]    Run iperf3 tests for all QoS flows configured for this UE
#    ...                Tests are dynamically selected based on PROVIDER and UE_ID
#    [Tags]    ${PROVIDER}    iperf    qos    gbr    dynamic
#    
#    # Get the list of ports to test for this UE and provider
#    ${ports_to_test}=    Get UE QoS Ports    ${PROVIDER}    ${UE_ID}
#    
#    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#    Log To Console     QOS IPERF TESTS FOR UE${UE_ID} (${PROVIDER})
#    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#    Log To Console     Ports to test: ${ports_to_test}
#    Log To Console    ────────────────────────────────────────────────────────────
#    
#    ${ue_ip}=    Get UE IP Address
#    Should Not Be Empty    ${ue_ip}    msg=UE${UE_ID} has no IP address
#    ${ue_container}=    Get UE Container Name
#    
#    # Track results
#    ${total_tests}=    Set Variable    0
#    ${passed_tests}=    Set Variable    0
#    @{test_results}=    Create List
#    
#    # Run test for each configured port
#    FOR    ${port}    IN    @{ports_to_test}
#        ${total_tests}=    Evaluate    ${total_tests} + 1
#        
#        # Get 5QI and expected GBR/MBR for this port
#        ${5qi}=    Get From Dictionary    ${QOS_PORT_5QI}    ${port}
#        ${expected_gbr}=    Get From Dictionary    ${QOS_GBR_DL}    ${5qi}
#        ${expected_mbr}=    Get From Dictionary    ${QOS_MBR_DL}    ${5qi}
#        ${service_name}=    Get From Dictionary    ${QOS_5QI_NAMES}    ${5qi}
#        
#        Log To Console    \n┌──────────────────────────────────────────────────────────┐
#        Log To Console    │ TEST ${total_tests}: Port ${port} | 5QI=${5qi} | ${service_name}      
#        Log To Console    │ Expected GBR: ${expected_gbr} Mbps (min: ${expected_gbr}*0.8 Mbps)    
#        Log To Console    │ Expected MBR: ${expected_mbr} Mbps (max allowed *1.2)                
#        Log To Console    └──────────────────────────────────────────────────────────┘
#        
#        # Run the iperf test
#        ${result}=    Run Single QoS Iperf Test    
#        ...    ue_container=${ue_container}    
#        ...    ue_ip=${ue_ip}    
#        ...    port=${port}    
#        ...    5qi=${5qi}    
#        ...    expected_gbr=${expected_gbr}
#        ...    expected_mbr=${expected_mbr}
#        
#        # Check GBR
#        ${min_expected}=    Evaluate    ${expected_gbr} * ${GBR_TOLERANCE}
#        ${max_expected}=    Evaluate    ${expected_mbr} * ${MBR_MAX_TOLERANCE}
#
#        # Determine pass/fail
#        ${test_passed}=    Evaluate    ${result} >= ${min_expected} and ${result} <= ${max_expected}
#        #${test_passed}=    Evaluate    ${result} >= ${min_expected}
#        
#        # Format numbers for logging
#        ${result_fmt}=    Evaluate    f"{${result}:0.2f}"
#        ${min_fmt}=       Evaluate    f"{${min_expected}:0.2f}"
#        ${max_fmt}=       Evaluate    f"{${max_expected}:0.2f}"
#
#        ${result_str}=    Convert To String    ${result_fmt}
#        ${min_str}=       Convert To String    ${min_fmt}
#        ${max_str}=       Convert To String    ${max_fmt}
#
#        # Log result
#        IF    ${test_passed}
#            Log To Console    ✅ PASS: ${result_str} Mbps (within GBR and MBR range: ${min_str}-${max_str})
#            ${passed_tests}=    Evaluate    ${passed_tests} + 1
#        ELSE IF    ${result} > 0
#            IF    ${result} < ${min_expected}
#                Log To Console    ⚠️ WARN:  ( ${result_str} Mbps (< min GBR ${min_str}), but traffic flows)
#            END
#            IF    ${result} > ${max_expected}
#                Log To Console    ⚠️ WARN:  ( ${result_str} Mbps (> max MBR ${max_str}), but traffic flows)
#            END
#        END
#
#        #IF    ${test_passed}
#        #    Log To Console    ✅ PASS: ${result:.2f} Mbps (>= ${min_expected} Mbps)
#        #    ${passed_tests}=    Evaluate    ${passed_tests} + 1
#        #ELSE IF    ${result} > 0
#        #    Log To Console    ⚠️ WARN: ${result:.2f} Mbps (< ${min_expected} Mbps, but traffic flows)
#        #ELSE
#        #    Log To Console    ❌ FAIL: No throughput measured (0 Mbps)
#        #END
#        
#        # Store result
#        ${test_info}=    Create Dictionary    
#        ...    port=${port}    
#        ...    5qi=${5qi}    
#        ...    service=${service_name}
#        ...    throughput=${result}    
#        ...    expected=${expected_gbr}
#        ...    expected_mbr=${expected_mbr}
#        ...    passed=${test_passed}
#        Append To List    ${test_results}    ${test_info}
#    END
#    
#    # Final summary
#    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#    Log To Console     TEST SUMMARY FOR UE${UE_ID}
#    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#    Log To Console    Provider: ${PROVIDER}
#    Log To Console    Total tests: ${total_tests}
#    Log To Console    Passed: ${passed_tests}
#    Log To Console    Failed: ${{ ${total_tests} - ${passed_tests} }}
#    Log To Console    Pass rate: ${{ round(${passed_tests} / ${total_tests} * 100, 1) if ${total_tests} > 0 else 0 }}%
#    Log To Console    ────────────────────────────────────────────────────────────
#    FOR    ${r}    IN    @{test_results}
#        ${status}=    Set Variable If    ${r}[passed]    ✅    ❌
#        Log To Console    ${status} Port ${r}[port] (5QI=${r}[5qi] ${r}[service]): ${r}[throughput]:.2f}/${r}[expected] Mbps (GBR) / ${r}[expected_mbr] Mbps (MBR)
#
#    END
#    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
#    
#    # At least some tests should pass
#    Should Be True    ${passed_tests} > 0    msg=All QoS tests failed for UE${UE_ID}

Run QoS Iperf Tests For UE
    [Documentation]    Run iperf3 tests for all QoS flows for this UE
    ...                OAI: enforce QoS limits; Open5GS/Free5GC: just run throughput test
    ...                Skipped unless QER was selected for this run — without QER the
    ...                UPF does not enforce per-5QI rate limits, so the QoS assertions
    ...                are not applicable.
    [Tags]    ${PROVIDER}    iperf    qos    gbr    dynamic
    Require Feature    QER

    ${ue_ip}=    Get UE IP Address
    Should Not Be Empty    ${ue_ip}    msg=UE${UE_ID} has no IP address
    ${ue_container}=    Get UE Container Name

    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console    QOS IPERF TESTS FOR UE${UE_ID} (${PROVIDER})
    Log To Console    ────────────────────────────────────────────────────────────

    # Track results
    ${total_tests}=    Set Variable    0
    ${passed_tests}=    Set Variable    0
    @{test_results}=    Create List

    IF    '${PROVIDER}' == 'oai'
        # OAI: run per-port QoS tests
        ${ports_to_test}=    Get UE QoS Ports    ${PROVIDER}    ${UE_ID}
        FOR    ${port}    IN    @{ports_to_test}
            ${total_tests}=    Evaluate    ${total_tests} + 1

            # Get 5QI and expected GBR/MBR for this port
            ${5qi}=    Get From Dictionary    ${QOS_PORT_5QI}    ${port}
            ${expected_gbr}=    Get From Dictionary    ${QOS_GBR_DL}    ${5qi}
            ${expected_mbr}=    Get From Dictionary    ${QOS_MBR_DL}    ${5qi}
            ${service_name}=    Get From Dictionary    ${QOS_5QI_NAMES}    ${5qi}

            Log To Console    \n┌──────────────────────────────────────────────────────────┐
            Log To Console    │ TEST ${total_tests}: Port ${port} | 5QI=${5qi} | ${service_name}      
            Log To Console    │ Expected GBR: ${expected_gbr} Mbps (min: ${expected_gbr}*0.8)    
            Log To Console    │ Expected MBR: ${expected_mbr} Mbps (max allowed *1.2)                
            Log To Console    └──────────────────────────────────────────────────────────┘

            ${result}=    Run Single QoS Iperf Test    
            ...    ue_container=${ue_container}    
            ...    ue_ip=${ue_ip}    
            ...    port=${port}    
            ...    5qi=${5qi}    
            ...    expected_gbr=${expected_gbr}    
            ...    expected_mbr=${expected_mbr}

            # Check GBR / MBR
            ${min_expected}=    Evaluate    ${expected_gbr} * 0.8
            ${max_expected}=    Evaluate    ${expected_mbr} * 1.2
            ${test_passed}=    Evaluate    ${result} >= ${min_expected} and ${result} <= ${max_expected}

            ${result_str}=    Evaluate    f"{${result}:0.2f}"
            ${min_str}=       Evaluate    f"{${min_expected}:0.2f}"
            ${max_str}=       Evaluate    f"{${max_expected}:0.2f}"

            IF    ${test_passed}
                Log To Console    ✅ PASS: ${result_str} Mbps (within GBR/MBR: ${min_str}-${max_str})
                ${passed_tests}=    Evaluate    ${passed_tests} + 1
            ELSE IF    ${result} > 0
                IF    ${result} < ${min_expected}
                    Log To Console    ⚠️ WARN: ${result_str} Mbps (< min GBR ${min_str}, traffic flows)
                END
                IF    ${result} > ${max_expected}
                    Log To Console    ⚠️ WARN: ${result_str} Mbps (> max MBR ${max_str}, traffic flows)
                END
            END

            ${test_info}=    Create Dictionary    
            ...    port=${port}    
            ...    5qi=${5qi}    
            ...    service=${service_name}
            ...    throughput=${result}    
            ...    expected=${expected_gbr}
            ...    expected_mbr=${expected_mbr}
            ...    passed=${test_passed}
            Append To List    ${test_results}    ${test_info}
        END
    ELSE
        # Open5GS / Free5GC: run simple throughput test (no port/GBR/MBR check)
        ${total_tests}=    Evaluate    ${total_tests} + 1
        Log To Console    Running generic throughput test for ${PROVIDER} UE${UE_ID}

        # Use defaults for arguments
        ${dummy_port}=    Set Variable    5200
        ${dummy_5qi}=     Set Variable    9
        ${dummy_gbr}=     Set Variable    0
        ${dummy_mbr}=     Set Variable    0
        
        ${result}=    Run Single QoS Iperf Test    
        ...    ue_container=${ue_container}    
        ...    ue_ip=${ue_ip}
        ...    port=${dummy_port}    
        ...    5qi=${dummy_5qi}    
        ...    expected_gbr=${dummy_gbr}    
        ...    expected_mbr=${dummy_mbr}

        ${test_passed}=    Evaluate    ${result} > 0
        ${result_str}=    Evaluate    f"{${result}:0.2f}"

        IF    ${test_passed}
            Log To Console    ✅ PASS: ${result_str} Mbps measured
            ${passed_tests}=    Evaluate    ${passed_tests} + 1
        ELSE
            Log To Console    ❌ FAIL: No throughput measured
        END

        ${test_info}=    Create Dictionary
        ...    port=NA
        ...    5qi=NA
        ...    service=Generic
        ...    throughput=${result}
        ...    expected=NA
        ...    expected_mbr=NA
        ...    passed=${test_passed}
        Append To List    ${test_results}    ${test_info}
    END

    # Final summary
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console    TEST SUMMARY FOR UE${UE_ID}
    Log To Console    Provider: ${PROVIDER}
    Log To Console    Total tests: ${total_tests}
    Log To Console    Passed: ${passed_tests}
    Log To Console    Failed: ${{ ${total_tests} - ${passed_tests} }}
    ${pass_rate}=    Evaluate    round(${passed_tests} / ${total_tests} * 100, 1) if ${total_tests} > 0 else 0
    Log To Console    Pass rate: ${pass_rate}%
    Log To Console    ────────────────────────────────────────────────────────────

    FOR    ${r}    IN    @{test_results}
        ${status}=    Set Variable If    ${r}[passed]    ✅    ❌
        ${throughput_str}=    Evaluate    f"{${r}[throughput]:0.2f}"
        Log To Console    ${status} Port ${r}[port] (5QI=${r}[5qi] ${r}[service]): ${throughput_str}/${r}[expected] Mbps (GBR) / ${r}[expected_mbr] Mbps (MBR)
    END

    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    # At least one test should pass
    Should Be True    ${passed_tests} > 0    msg=All QoS tests failed for UE${UE_ID}


ICMP Latency Test From DN To UE
    [Documentation]    Measure ICMP latency per PCC rule 5QI=5
    ...                Filter: permit out icmp from any to assigned
    [Tags]    ${PROVIDER}    icmp    latency    qos
    Skip If    '${FEAT_ETH}' == 'yes'
    ...    msg=UPF is in Ethernet (L2) mode (ETH selected) - IP data-plane latency is not applicable
    Log Test Start    ICMP Latency Test UE${UE_ID}
    
    ${ue_ip}=    Get UE IP Address
    Should Not Be Empty    ${ue_ip}    msg=UE${UE_ID} has no IP address
    
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     LATENCY TEST: 20 pings from DN → UE${UE_ID} (${ue_ip})
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    
    # Extended ping for latency measurement
    ${result}=    Run Process    docker exec ${CLIENT_CONTAINER} ping -c 20 -i 0.5 ${ue_ip}
    ...    shell=True    stderr=STDOUT    timeout=60s
    
    # Show ping output for demo
    Log To Console    \n${result.stdout}\n
    
    Should Contain    ${result.stdout}    bytes from    msg=ICMP test failed
    
    # Extract latency stats
    ${latency_line}=    Get Lines Containing String    ${result.stdout}    rtt min/avg/max
    Log To Console    ✅ Latency stats: ${latency_line}
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    
    # Parse avg latency: rtt min/avg/max/mdev = X/Y/Z/W ms
    ${matches}=    Get Regexp Matches    ${latency_line}    =(.*?)/(.*?)/(.*?)/(.*?) ms    2
    ${avg_latency}=    Set Variable If    len($matches) > 0    ${matches}[0]    N/A
    Log Test Result    ICMP Latency Test UE${UE_ID}    PASS - Average latency: ${avg_latency} ms

*** Keywords ***
Get UE QoS Ports
    [Documentation]    Get list of QoS ports to test for this UE based on provider
    ...                Returns list of port numbers configured in PCC rules for this UE
    [Arguments]    ${provider}    ${ue_id}
    
    # Select the right policy dictionary based on provider
    ${ue_key}=    Set Variable    ${ue_id}
    
    IF    '${provider.lower()}' == 'oai'
        ${has_ue}=    Run Keyword And Return Status    
        ...    Dictionary Should Contain Key    ${OAI_UE_POLICIES}    ${ue_key}
        IF    ${has_ue}
            ${ports_str}=    Get From Dictionary    ${OAI_UE_POLICIES}    ${ue_key}
        ELSE
            ${ports_str}=    Get From Dictionary    ${OAI_UE_POLICIES}    default
            Log To Console    ⚠️ No specific policy for UE${ue_id}, using default
        END
    ELSE IF    '${provider.lower()}' == 'open5gs'
        ${has_ue}=    Run Keyword And Return Status    
        ...    Dictionary Should Contain Key    ${OPEN5GS_UE_POLICIES}    ${ue_key}
        IF    ${has_ue}
            ${ports_str}=    Get From Dictionary    ${OPEN5GS_UE_POLICIES}    ${ue_key}
        ELSE
            ${ports_str}=    Get From Dictionary    ${OPEN5GS_UE_POLICIES}    default
        END
    ELSE IF    '${provider.lower()}' == 'free5gc'
        ${has_ue}=    Run Keyword And Return Status    
        ...    Dictionary Should Contain Key    ${FREE5GC_UE_POLICIES}    ${ue_key}
        IF    ${has_ue}
            ${ports_str}=    Get From Dictionary    ${FREE5GC_UE_POLICIES}    ${ue_key}
        ELSE
            ${ports_str}=    Get From Dictionary    ${FREE5GC_UE_POLICIES}    default
        END
    ELSE
        # Unknown provider, use basic test
        Log To Console    ⚠️ Unknown provider '${provider}', using basic test (port 5200)
        ${ports_str}=    Set Variable    5200
    END
    
    # Convert comma-separated string to list
    @{ports_list}=    Split String    ${ports_str}    ,
    # Trim whitespace from each port
    @{clean_ports}=    Create List
    FOR    ${p}    IN    @{ports_list}
        ${trimmed}=    Strip String    ${p}
        Append To List    ${clean_ports}    ${trimmed}
    END
    
    RETURN    ${clean_ports}

Get UE IP Address
    [Documentation]    Get the UE's IP address from uesimtun0 interface
    ${ue_container}=    Get UE Container Name
    ${result}=    Run Process    docker exec ${ue_container} ip -4 addr show dev ${UE_INTERFACE}
    ...    shell=True    stderr=STDOUT    timeout=10s
    
    IF    ${result.rc} != 0
        RETURN    ${EMPTY}
    END
    
    ${ip_match}=    Get Regexp Matches    ${result.stdout}    inet (\\d+\\.\\d+\\.\\d+\\.\\d+)    1
    IF    len($ip_match) == 0
        RETURN    ${EMPTY}
    END
    RETURN    ${ip_match}[0]

Get UE Container Name
    [Documentation]    Get the UE container name based on UE_ID
    ${container}=    Set Variable    ue${UE_ID}
    
    # Verify container exists
    ${result}=    Run Process    docker ps --filter name\=${container} --format \{\{.Names\}\}
    ...    shell=True    stderr=STDOUT    timeout=10s
    
    IF    '${result.stdout.strip()}' != ''
        RETURN    ${container}
    END
    
    # Fallback: try ue1 if specified UE doesn't exist
    ${result}=    Run Process    docker ps --filter name\=ue1 --format \{\{.Names\}\}
    ...    shell=True    stderr=STDOUT    timeout=10s
    IF    '${result.stdout.strip()}' != ''
        Log To Console    ⚠️ UE${UE_ID} not found, falling back to ue1
        RETURN    ue1
    END
    
    # Last fallback: oai-nr-ue
    RETURN    oai-nr-ue

Run Single QoS Iperf Test
    [Documentation]    Run a single iperf3 test for one QoS flow
    ...                Returns throughput in Mbps (0 if failed)
    [Arguments]    ${ue_container}    ${ue_ip}    ${port}    ${5qi}    ${expected_gbr}    ${expected_mbr}=None    
    
    # Step 0: Kill any existing iperf3 server on this port
    Run Process    docker exec ${ue_container} pkill -f "iperf3.*-p.*${port}" || true
    ...    shell=True    stderr=STDOUT    timeout=5s
    Sleep    0.5s
    
    # Step 1: Start iperf3 server on UE (binding to UE IP)
    Log To Console      Starting iperf3 server on ${ue_container}:${port}...
    ${server_start}=    Run Process    docker exec -d ${ue_container} iperf3 -s -p ${port} -B ${ue_ip}
    ...    shell=True    stderr=STDOUT    timeout=10s
    Sleep    1s    Allow server to start
    
    # Verify server started
    ${server_check}=    Run Process    docker exec ${ue_container} pgrep -f "iperf3.*${port}" || echo ""
    ...    shell=True    stderr=STDOUT    timeout=5s
    IF    '${server_check.stdout.strip()}' == ''
        Log To Console    ⚠️ Server may not have started on port ${port}
    END
    
    # Step 2: Run iperf3 client from DN to UE
    Log To Console     Running iperf3 client: ${CLIENT_CONTAINER} → ${ue_ip}:${port} (${DEFAULT_DURATION}s)...
    ${result}=    Run Process    docker exec ${CLIENT_CONTAINER} iperf3 -c ${ue_ip} -p ${port} -t ${DEFAULT_DURATION} -B ${DN_BIND_IP} --json
    ...    shell=True    stderr=STDOUT    timeout=120s
    
    # Step 3: Stop iperf3 server (cleanup)
    Run Process    docker exec ${ue_container} pkill -f "iperf3.*${port}" || true
    ...    shell=True    stderr=STDOUT    timeout=10s
    
    # Step 4: Parse results
    ${throughput}=    Parse Iperf Throughput    ${result.stdout}
    
    RETURN    ${throughput}

Parse Iperf Throughput
    [Documentation]    Parse throughput from iperf3 JSON output
    [Arguments]    ${json_output}
    
    # Try to parse JSON
    ${status}=    Run Keyword And Return Status    
    ...    Evaluate    json.loads('''${json_output}''')    json
    
    IF    not ${status}
        RETURN    0
    END
    
    ${data}=    Evaluate    json.loads('''${json_output}''')    json
    
    # Check for error in iperf3 output
    ${has_error}=    Run Keyword And Return Status    Dictionary Should Contain Key    ${data}    error
    IF    ${has_error}
        ${error_msg}=    Get From Dictionary    ${data}    error
        Log To Console    ⚠️ iperf3 error: ${error_msg}
        RETURN    0
    END
    
    # Get throughput from end.sum_received or end.sum
    ${has_end}=    Run Keyword And Return Status    Dictionary Should Contain Key    ${data}    end
    IF    not ${has_end}
        RETURN    0
    END
    
    ${end}=    Get From Dictionary    ${data}    end
    
    # Try sum_received first (receiver side = downlink to UE)
    ${has_sum_recv}=    Run Keyword And Return Status    Dictionary Should Contain Key    ${end}    sum_received
    IF    ${has_sum_recv}
        ${sum}=    Get From Dictionary    ${end}    sum_received
    ELSE
        ${has_sum}=    Run Keyword And Return Status    Dictionary Should Contain Key    ${end}    sum
        IF    not ${has_sum}
            RETURN    0
        END
        ${sum}=    Get From Dictionary    ${end}    sum
    END
    
    ${bps}=    Get From Dictionary    ${sum}    bits_per_second
    ${mbps}=    Evaluate    ${bps} / 1000000
    RETURN    ${mbps}

Log Test Start
    [Documentation]    Log test start with timestamp
    [Arguments]    ${test_name}
    ${timestamp}=    Get Time    result_format=%Y-%m-%d %H:%M:%S
    Log    ========== ${test_name} started at ${timestamp} ==========    console=True

Log Test Result
    [Documentation]    Log test result with timestamp
    [Arguments]    ${test_name}    ${result}
    ${timestamp}=    Get Time    result_format=%Y-%m-%d %H:%M:%S
    Log    [${timestamp}] ${test_name}: ${result}    console=True
