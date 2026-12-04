*** Settings ***
Documentation     NWDAF + usage-reporting tests for the OAI eBPF-UPF core.
...
...               Validates the NWDAF deployment described in
...               oai-cn5g-nwdaf/docs/TUTORIAL.md, but against the **eBPF UPF** core
...               (deployed via docker-compose-basic-nrf-ebpf-nwdaf.yaml, which merges
...               the eBPF CN + the NWDAF http2 stack) instead of the tutorial's VPP CN.
...
...               The runner deploys CN+NWDAF + an rfsim UE before this suite runs, so by
...               the time we get here the NWDAF SBI should have subscribed to AMF/SMF and
...               started collecting data into mongo (the usage-reporting payoff: the
...               `smf` collection is fed by oai-smf:usage-report).
...
...               Tests (per the tutorial §4):
...                 1. NWDAF containers are running
...                 2. NWDAF NBI gateway (Kong) is reachable
...                 3. Analytics Info API  — every examples/analytics/*.json -> HTTP 200 + JSON
...                 4. Events Subscription API — every examples/subscriptions/*.json -> 200/201
...                 5/6. SBI collected AMF / SMF data (mongo testing.amf / testing.smf non-empty)
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          ../resources/common.resource

*** Variables ***
${PROVIDER}            oai
# NWDAF NBI gateway (Kong proxy published on host :80). Overridden by the runner.
${GATEWAY_URL}         http://127.0.0.1
# kong.yml routes match on this Host only: any other Host gets 404 "no Route matched"
${GATEWAY_HOST}         oai-nwdaf-nbi-gateway
${DB_CONTAINER}        oai-nwdaf-database
# Tutorial example payloads (oai-cn5g-nwdaf/cli/examples). Overridden by the runner.
${NWDAF_EXAMPLES}      %{NWDAF_DIR=../oai-cn5g-nwdaf}/cli/examples
${ANALYTICS_PATH}      /nnwdaf-analyticsinfo/v1/analytics
${SUBSCRIPTION_PATH}   /nnwdaf-eventssubscription/v1/subscriptions
@{NWDAF_CONTAINERS}    oai-nwdaf-nbi-gateway    oai-nwdaf-sbi    oai-nwdaf-engine    oai-nwdaf-engine-ads
...                    oai-nwdaf-nbi-analytics    oai-nwdaf-nbi-events    oai-nwdaf-nbi-ml    oai-nwdaf-database

*** Test Cases ***
Verify NWDAF Containers Running
    [Documentation]    All NWDAF micro-services must be up.
    [Tags]    nwdaf    deploy    critical
    Log Test Start    NWDAF Containers
    FOR    ${c}    IN    @{NWDAF_CONTAINERS}
        Check Container Is Running    ${c}
    END
    Log Test Result    NWDAF Containers    PASSED - ${{ len($NWDAF_CONTAINERS) }} services up

Verify NWDAF Gateway Reachable
    [Documentation]    The Kong NBI gateway must answer on the analytics route.
    [Tags]    nwdaf    gateway    critical
    Log Test Start    NWDAF Gateway
    ${code}=    Http Code    ${GATEWAY_URL}${ANALYTICS_PATH}
    Should Not Be Equal    ${code}    000    msg=NWDAF gateway ${GATEWAY_URL} not reachable
    Log Test Result    NWDAF Gateway    PASSED - HTTP ${code}

Test Analytics Info API
    [Documentation]    GET each examples/analytics/*.json -> HTTP 200 + valid JSON.
    [Tags]    nwdaf    analytics    critical
    Log Test Start    NWDAF Analytics Info
    @{files}=    List Files In Directory    ${NWDAF_EXAMPLES}/analytics    *.json    absolute=True
    Should Not Be Empty    ${files}    msg=no analytics example payloads found
    ${ok}=    Set Variable    ${0}
    FOR    ${f}    IN    @{files}
        ${qs}=    Build Analytics Query    ${f}
        ${out}=    Set Variable    /tmp/nwdaf_analytics.out
        ${res}=    Run Process    curl -s -H "Host: ${GATEWAY_HOST}" -o ${out} -w "\%{http_code}" "${GATEWAY_URL}${ANALYTICS_PATH}?${qs}"
        ...    shell=True    timeout=30s
        ${valid}=    Run Keyword And Return Status    Should Be Valid Json    ${out}
        IF    '${res.stdout}' == '200' and ${valid}
            ${ok}=    Evaluate    ${ok} + 1
            Log To Console    \n${SPACE * 2}analytics ${{ os.path.basename($f) }}: HTTP 200 OK
        ELSE
            Log    analytics ${f}: HTTP ${res.stdout} (json_ok=${valid})    WARN
        END
    END
    Should Be True    ${ok} == len($files)
    ...    msg=${ok}/${{ len($files) }} analytics requests returned HTTP 200 + valid JSON
    Log Test Result    NWDAF Analytics Info    PASSED - ${ok}/${{ len($files) }} OK

Test Events Subscription API
    [Documentation]    POST each examples/subscriptions/*.json -> HTTP 200/201 (subscription created).
    [Tags]    nwdaf    events    subscription    critical
    Log Test Start    NWDAF Events Subscription
    @{files}=    List Files In Directory    ${NWDAF_EXAMPLES}/subscriptions    *.json    absolute=True
    Should Not Be Empty    ${files}    msg=no subscription example payloads found
    ${ok}=    Set Variable    ${0}
    FOR    ${f}    IN    @{files}
        ${res}=    Run Process
        ...    curl -s -H "Host: ${GATEWAY_HOST}" -o /tmp/nwdaf_sub.out -w "\%{http_code}" -X POST -H "Content-Type: application/json" --data @${f} "${GATEWAY_URL}${SUBSCRIPTION_PATH}"
        ...    shell=True    timeout=30s
        IF    '${res.stdout}' == '201' or '${res.stdout}' == '200'
            ${ok}=    Evaluate    ${ok} + 1
            Log To Console    \n${SPACE * 2}subscribe ${{ os.path.basename($f) }}: HTTP ${res.stdout}
        ELSE
            Log    subscribe ${f}: HTTP ${res.stdout}    WARN
        END
    END
    Should Be True    ${ok} == len($files)
    ...    msg=${ok}/${{ len($files) }} subscriptions accepted (HTTP 200/201)
    Log Test Result    NWDAF Events Subscription    PASSED - ${ok}/${{ len($files) }} accepted

Verify SBI Collected AMF Data
    [Documentation]    The NWDAF SBI must have collected AMF events into mongo testing.amf.
    [Tags]    nwdaf    sbi    database    amf
    Log Test Start    NWDAF AMF Collection
    ${n}=    Mongo Count    amf
    Should Be True    ${n} > 0
    ...    msg=mongo testing.amf is empty - SBI not collecting AMF data (check HTTP2/subscription to AMF 192.168.70.132)
    Log Test Result    NWDAF AMF Collection    PASSED - ${n} docs

Verify SBI Collected SMF Data
    [Documentation]    The NWDAF SBI must have collected SMF events into mongo testing.smf.
    ...                This is the usage-reporting tie-in: oai-smf:usage-report feeds this.
    [Tags]    nwdaf    sbi    database    smf    usage-report
    Log Test Start    NWDAF SMF Collection
    ${n}=    Mongo Count    smf
    Should Be True    ${n} > 0
    ...    msg=mongo testing.smf is empty - SBI not collecting SMF usage data (check SMF 192.168.70.133 / usage-report image)
    Log Test Result    NWDAF SMF Collection    PASSED - ${n} docs

*** Keywords ***
Http Code
    [Documentation]    Returns the HTTP status code for a GET (000 if unreachable).
    [Arguments]    ${url}
    ${r}=    Run Process    curl -s -H "Host: ${GATEWAY_HOST}" -o /dev/null -w "\%{http_code}" "${url}"    shell=True    timeout=20s
    RETURN    ${r.stdout.strip()}

Build Analytics Query
    [Documentation]    Turns an analytics example JSON into a URL query string
    ...                (same param packing as cli/nwdaf.py).
    [Arguments]    ${json_file}
    ${py}=    Set Variable    python3 -c 'import json,urllib.parse,sys; d=json.load(open(sys.argv[1])); print(urllib.parse.urlencode({k:(v if isinstance(v,str) else json.dumps(v)) for k,v in d.items()}))'
    ${r}=    Run Process    ${py} "${json_file}"    shell=True
    Should Be Equal As Integers    ${r.rc}    0    msg=could not build query from ${json_file}: ${r.stderr}
    RETURN    ${r.stdout.strip()}

Should Be Valid Json
    [Documentation]    Passes iff the file contains parseable JSON.
    [Arguments]    ${path}
    ${r}=    Run Process    python3 -c "import json,sys; json.load(open(sys.argv[1]))" ${path}    shell=True
    Should Be Equal As Integers    ${r.rc}    0

Mongo Count
    [Documentation]    countDocuments({}) for a collection in the 'testing' database.
    [Arguments]    ${collection}
    ${r}=    Run Process
    ...    docker exec -i ${DB_CONTAINER} mongosh testing --quiet --eval "db.${collection}.countDocuments({})"
    ...    shell=True    timeout=30s
    ${m}=    Get Regexp Matches    ${r.stdout}    (\\d+)
    ${n}=    Set Variable If    ${m}    ${m}[0]    0
    RETURN    ${{ int($n) }}
