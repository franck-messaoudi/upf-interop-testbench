*** Settings ***
Documentation     QER enforcement in the eBPF datapath: the TC-BPF program (QERProgram) builds an
...               HTB qdisc on the GTP interface, one class per QoS flow, a BPF
...               classifier, and the QoS maps.
...
...               eBPF datapath only (./testbench up <core> --datapath ebpf); the
...               datapath-independent cases are in tests/features/qos_tests.robot.
Resource          ../../features/qos.resource
Suite Setup       Require Datapath    ebpf

*** Test Cases ***
Verify HTB Qdisc Installed On GTP Interface
    [Documentation]    QERProgram must have installed a root HTB qdisc on the GTP
    ...                interface. No qdisc means no class and no shaping is possible.
    [Tags]    qer    qos    upf    tc    critical
    Require Feature    QER
    Log Test Start    QER HTB Qdisc
    ${iface}=    Get GTP Interface Name
    ${qdisc}=    Show Tc    qdisc show dev ${iface}
    Should Match Regexp    ${qdisc}    (?i)qdisc\\s+htb
    ...    msg=No HTB qdisc on ${iface}. QER is enabled but the UPF never built the shaping root. tc said: ${qdisc}
    Log    HTB qdisc on ${iface}:\n${qdisc}
    Log Test Result    QER HTB Qdisc    PASSED - HTB root qdisc present on ${iface}

Verify HTB Classes Created For QoS Flows
    [Documentation]    At least one HTB class must exist, i.e. the UPF turned a QER
    ...                into real kernel shaping state. Requires a Session
    ...                Modification to have happened - asserted, not assumed.
    [Tags]    qer    qos    upf    tc    critical
    Require Feature    QER
    Log Test Start    QER HTB Classes
    Assert Session Was Modified
    ${iface}=    Get GTP Interface Name
    ${classes}=    Show Tc    class show dev ${iface}
    Should Match Regexp    ${classes}    (?i)class\\s+htb\\s+1:
    ...    msg=No HTB class on ${iface} after a session modification. The UPF accepted the QER but installed no shaping. tc said: ${classes}
    Log    HTB classes on ${iface}:\n${classes}
    Log Test Result    QER HTB Classes    PASSED - HTB class(es) installed

Verify BPF Classifier Attached For QoS Steering
    [Documentation]    A tc filter of type bpf must be attached, otherwise packets
    ...                are never steered into the HTB classes and the classes shape
    ...                nothing.
    [Tags]    qer    qos    upf    tc    bpf
    Require Feature    QER
    Log Test Start    QER BPF Filter
    ${iface}=    Get GTP Interface Name
    ${filters}=    Show Tc    filter show dev ${iface}
    Should Match Regexp    ${filters}    (?i)filter.*bpf
    ...    msg=No BPF tc filter on ${iface}. HTB classes may exist but nothing classifies traffic into them. tc said: ${filters}
    Log Test Result    QER BPF Filter    PASSED - BPF classifier attached on ${iface}

Verify QoS BPF Maps Loaded
    [Documentation]    session_qos_enabled_map and sdf_filters_map must be present in
    ...                the loaded BPF object.
    [Tags]    qer    qos    upf    bpf
    Require Feature    QER
    Log Test Start    QER Maps Present
    ${maps}=    List UPF BPF Maps
    UPF BPF Map Should Be Loaded    ${maps}    session_qos_enabled_map
    UPF BPF Map Should Be Loaded    ${maps}    sdf_filters_map
    Log Test Result    QER Maps Present    PASSED - QoS maps loaded

Verify No Failed Tc Operations In UPF
    [Documentation]    The UPF must report no failed tc operation. A silent tc
    ...                failure leaves the PFCP response an accept while no
    ...                enforcement exists.
    [Tags]    qer    qos    upf    logs    critical
    Require Feature    QER
    Log Test Start    QER No Tc Failures
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    Should Not Match Regexp    ${logs}    (?i)(tc\\s+(qdisc|class|filter).*(fail|error)|failed to (add|create|delete).*(qdisc|class|filter)|RTNETLINK answers)
    ...    msg=UPF reported a failed tc operation while applying QoS - enforcement is probably absent despite an accepted PFCP response
    Log Test Result    QER No Tc Failures    PASSED
