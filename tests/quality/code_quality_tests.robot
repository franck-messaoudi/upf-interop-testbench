*** Settings ***
Documentation     CI code-quality checks — mirror the OAI GitLab CI gates:
...
...                 1. Source files (.c / .cpp / .h / .hpp ONLY) are clang-format-12 clean.
...                 2. Commits carry a DCO `Signed-off-by` trailer.
...
...               Targets the OAI-UPF source repo by default. `git ls-files` is used to
...               select files, so submodules (common-src, ci-scripts/common, ...) and
...               untracked build/ artifacts are excluded automatically.
...
...               Override the repo or the commit range:
...                 robot --variable REPO:/path/to/repo \
...                       --variable COMMIT_RANGE:origin/develop..HEAD \
...                       tests/code_quality_tests.robot
Library           Process
Library           String
Library           Collections
Resource          ../resources/common.resource

*** Variables ***
# UPF source tree to check. Defaults to the sibling checkout; override with
# --variable REPO:/path/to/oai-cn5g-upf
${REPO}            ${CURDIR}/../../../oai-cn5g-upf
${CLANG_FORMAT}    clang-format-12
# Commit range to check for sign-off. Empty -> auto: origin/develop..HEAD, else HEAD~30..HEAD.
${COMMIT_RANGE}    ${EMPTY}

*** Test Cases ***
Source Files Are clang-format-12 Compliant
    [Documentation]    Every tracked .c/.cpp/.h/.hpp must already match clang-format-12
    ...                (clang-format-12 --dry-run --Werror returns non-zero otherwise).
    [Tags]    ci    clang-format    style    critical
    Log Test Start    clang-format-12
    ${ver}=    Run Process    ${CLANG_FORMAT} --version    shell=True
    Should Contain    ${ver.stdout}    version 12
    ...    msg=clang-format-12 not available (got: ${ver.stdout}${ver.stderr})
    ${total}=    Run Process    git -C "${REPO}" ls-files '*.c' '*.cpp' '*.h' '*.hpp' | wc -l    shell=True
    Should Be True    ${total.stdout.strip()} > 0    msg=no .c/.cpp/.h/.hpp tracked files in ${REPO}
    ${r}=    Run Process
    ...    cd "${REPO}" && for f in $(git ls-files '*.c' '*.cpp' '*.h' '*.hpp'); do ${CLANG_FORMAT} --dry-run --Werror "$f" >/dev/null 2>&1 || echo "$f"; done
    ...    shell=True    timeout=300s
    ${bad}=    Set Variable    ${r.stdout.strip()}
    Should Be Empty    ${bad}
    ...    msg=${{ len($bad.splitlines()) }} file(s) NOT clang-format-12 clean:\n${bad}\n(fix: ${CLANG_FORMAT} -i <file>)
    Log Test Result    clang-format-12    PASSED - ${total.stdout.strip()} files clean

Commits Are Signed-off (DCO)
    [Documentation]    Every commit in the range must carry a `Signed-off-by:` trailer.
    [Tags]    ci    commits    dco    signed    critical
    Log Test Start    signed commits
    ${range}=    Resolve Commit Range
    # '=' inside a Run Process command cell is parsed as a named argument by
    # Robot, so every literal '=' here is escaped as \=
    ${total}=    Run Process    git -C "${REPO}" log --no-merges --format\=%H ${range} | wc -l    shell=True
    Should Be True    ${total.stdout.strip()} > 0    msg=no commits in range ${range}
    ${r}=    Run Process
    ...    cd "${REPO}" && for c in $(git log --no-merges --format\=%H ${range}); do test -z "$(git show -s --format\='%(trailers:key\=Signed-off-by)' $c)" && git log -1 --format\='%h %s' $c; done
    ...    shell=True    timeout=120s
    ${unsigned}=    Set Variable    ${r.stdout.strip()}
    Should Be Empty    ${unsigned}
    ...    msg=${{ len($unsigned.splitlines()) }} commit(s) missing Signed-off-by (range ${range}):\n${unsigned}\n(fix: git rebase --signoff ${range})
    Log Test Result    signed commits    PASSED - ${total.stdout.strip()} commits signed (range ${range})

*** Keywords ***
Resolve Commit Range
    [Documentation]    Use ${COMMIT_RANGE} if set; else origin/develop..HEAD; else HEAD~30..HEAD.
    IF    '${COMMIT_RANGE}' != ''
        RETURN    ${COMMIT_RANGE}
    END
    ${dev}=    Run Process    git -C "${REPO}" rev-parse --verify -q origin/develop    shell=True
    IF    ${dev.rc} == 0
        RETURN    origin/develop..HEAD
    END
    RETURN    HEAD~30..HEAD
