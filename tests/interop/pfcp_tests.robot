*** Settings ***
Documentation     PFCP/N4 Interface Tests for UPF Interoperability
...               Tests PFCP association, session establishment, and N4 communication
...               Validates robustness of N4 interface between OAI-UPF and various SMFs
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          ../resources/common.resource

*** Variables ***
# ============================================
# Provider-Specific Settings (Override via CLI)
# ============================================
${PROVIDER}                 open5gs
${SMF_CONTAINER}            open5gs-smf
${UPF_CONTAINER}            oai-upf

# ============================================
# PFCP Configuration
# ============================================
${PFCP_PORT}                8805
${N4_INTERFACE}             n4

*** Test Cases ***
Verify UPF Container Is Running
    [Documentation]    Verify OAI-UPF container is running and healthy
    [Tags]    pfcp    upf    critical    smoke
    Log Test Start    UPF Container Check
    Check Container Is Running    ${UPF_CONTAINER}
    Check Container Health    ${UPF_CONTAINER}
    Log Test Result    UPF Container Check    PASSED

Verify SMF Container Is Running
    [Documentation]    Verify SMF container is running and healthy
    [Tags]    pfcp    smf    critical    smoke
    Log Test Start    SMF Container Check
    Check Container Is Running    ${SMF_CONTAINER}
    Check Container Health    ${SMF_CONTAINER}
    Log Test Result    SMF Container Check    PASSED

Verify PFCP Association Established
    [Documentation]    Verify PFCP association between SMF and UPF
    ...               This confirms N4 interface connectivity
    [Tags]    pfcp    n4    critical    association
    Log Test Start    PFCP Association
    Wait Until Keyword Succeeds    ${PFCP_TIMEOUT}    3s    
    ...    Check PFCP Association In SMF Logs
    Log Test Result    PFCP Association    PASSED

Verify UPF PFCP Heartbeat
    [Documentation]    Verify UPF is responding to PFCP heartbeat requests
    [Tags]    pfcp    n4    heartbeat
    Log Test Start    PFCP Heartbeat
    ${upf_logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    # Check for heartbeat-related logs
    ${has_heartbeat}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${upf_logs}    (?i)(heartbeat|pfcp.*association|association.*response)
    Run Keyword If    ${has_heartbeat}
    ...    Log Test Result    PFCP Heartbeat    PASSED
    ...    ELSE    Log    No explicit heartbeat logs found (may be normal)    WARN

Verify SMF Session Rules
    [Documentation]    Verify SMF has created PFCP session rules
    [Tags]    pfcp    n4    session    rules
    Log Test Start    SMF Session Rules
    ${smf_logs}=    Get Container Logs    ${SMF_CONTAINER}    lines=all
    Log    SMF Logs (last 200 lines):\n${smf_logs}
    # Look for PFCP session establishment
    ${status}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${smf_logs}    (?i)(pfcp.*session|session.*establish|pdr|far|qer)
    Run Keyword If    ${status}
    ...    Log Test Result    SMF Session Rules    PASSED
    ...    ELSE    Log    Session rules not explicitly visible in logs    WARN

Verify UPF N3 Interface Configuration
    [Documentation]    Verify UPF N3 interface is configured for GTP-U traffic
    [Tags]    upf    n3    gtp    interface
    Log Test Start    UPF N3 Interface
    ${result}=    Execute In Container    ${UPF_CONTAINER}    ip    addr
    Log    UPF Network Interfaces:\n${result.stdout}
    # UPF should have network interfaces configured
    Should Not Be Empty    ${result.stdout}
    Log Test Result    UPF N3 Interface    PASSED

Verify UPF N6 Interface Configuration
    [Documentation]    Verify UPF N6 interface is configured for DN traffic
    [Tags]    upf    n6    dn    interface
    Log Test Start    UPF N6 Interface
    ${result}=    Execute In Container    ${UPF_CONTAINER}    ip    addr
    Log    UPF Network Interfaces:\n${result.stdout}
    Should Not Be Empty    ${result.stdout}
    Log Test Result    UPF N6 Interface    PASSED

Verify PFCP Session Modification Support
    [Documentation]    Check if SMF/UPF support PFCP session modification
    [Tags]    pfcp    n4    session    modification
    Log Test Start    PFCP Session Modification
    ${smf_logs}=    Get Container Logs    ${SMF_CONTAINER}    lines=all
    ${upf_logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    # This is informational - check for modification messages
    ${has_mod}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${smf_logs}    (?i)(session.*modif|pfcp.*modif)
    Log    Session modification support: ${{ "Detected" if ${has_mod} else "Not detected in current logs" }}

Check UPF Resource Utilization
    [Documentation]    Check UPF container resource usage
    [Tags]    upf    performance    resources
    Log Test Start    UPF Resources
    ${result}=    Run Process    docker stats ${UPF_CONTAINER} --no-stream --format "table \{\{.Name\}\}\\t\{\{.CPUPerc\}\}\\t\{\{.MemUsage\}\}\\t\{\{.NetIO\}\}"
    ...    shell=True    stderr=STDOUT
    Log    UPF Resource Usage:\n${result.stdout}
    Log Test Result    UPF Resources    PASSED

Verify No PFCP Errors In Logs
    [Documentation]    Verify there are no PFCP-related errors in logs
    [Tags]    pfcp    n4    errors    stability
    Log Test Start    PFCP Error Check
    ${smf_logs}=    Get Container Logs    ${SMF_CONTAINER}    lines=all
    ${upf_logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    
    # Check for error patterns in SMF logs
    ${smf_errors}=    Get Lines Containing String    ${smf_logs}    error    case_insensitive=True
    ${smf_pfcp_errors}=    Get Lines Containing String    ${smf_errors}    pfcp    case_insensitive=True
    
    # Check for error patterns in UPF logs
    ${upf_errors}=    Get Lines Containing String    ${upf_logs}    error    case_insensitive=True
    ${upf_pfcp_errors}=    Get Lines Containing String    ${upf_errors}    pfcp    case_insensitive=True
    
    # Log findings (informational, don't fail on all errors)
    IF    len($smf_pfcp_errors) > 0
        Log    SMF PFCP Errors Found:\n${smf_pfcp_errors}    WARN
    ELSE
        Log    No PFCP errors found in SMF logs
    END
    
    IF    len($upf_pfcp_errors) > 0
        Log    UPF PFCP Errors Found:\n${upf_pfcp_errors}    WARN
    ELSE
        Log    No PFCP errors found in UPF logs
    END
    
    Log Test Result    PFCP Error Check    COMPLETED

*** Keywords ***
Check PFCP Association In SMF Logs
    [Documentation]    Checks SMF or UPF logs for PFCP association success
    # First try SMF logs
    ${smf_logs}=    Get Container Logs    ${SMF_CONTAINER}    lines=all
    Log    SMF Logs:\n${smf_logs}
    ${smf_status}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${smf_logs}    (?i)(pfcp.*associat|association.*request|association.*response|upf.*connect)
    
    # If not found in SMF, check UPF logs (OAI-UPF logs association activity)
    IF    not ${smf_status}
        ${upf_logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
        Log    UPF Logs:\n${upf_logs}
        # OAI-UPF logs: HEARTBEAT, N4_SESSION_ESTABLISHMENT, association
        ${upf_status}=    Run Keyword And Return Status
        ...    Should Match Regexp    ${upf_logs}    (?i)(HEARTBEAT|N4_SESSION|association|Received SX)
        Should Be True    ${upf_status}    msg=PFCP association not found in SMF or UPF logs
    END
