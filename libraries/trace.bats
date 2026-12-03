#!/usr/bin/env bats
# shellcheck disable=SC1091 disable=SC2154 disable=SC2317 disable=SC2329 disable=SC2034 disable=SC2030 disable=SC2031 disable=SC2314
# shellcheck shell=bats
#
# Tests for trace.sh (ARGSH_TRACE, the process trace) and for the trace
# hooks of args.sh.
#
# A test sources "${TRACE_LIB}/trace.sh" and "${TRACE_LIB}/args.sh". With
# BATS_LOAD unset, TRACE_LIB is this folder. With BATS_LOAD (argsh.min.sh,
# which holds all libraries), each of the two files in TRACE_LIB sources
# the bundle in pure bash, so the same tests run against the bundle. CI
# runs this file and args.bats against the committed argsh.min.sh before
# the Minify step builds a new one.

load ../test/helper

# Ensure ARGSH_BUILTIN is defined for tests (default: not loaded)
declare -gi ARGSH_BUILTIN="${ARGSH_BUILTIN:-0}"

setup_file() {
  if [[ -z "${BATS_LOAD:-}" ]]; then
    export TRACE_LIB="${BATS_TEST_DIRNAME}"
    return 0
  fi
  local _bundle _f
  _bundle="$(realpath "${BATS_LOAD}")"
  export TRACE_LIB="${BATS_FILE_TMPDIR}/lib"
  mkdir -p "${TRACE_LIB}"
  for _f in trace.sh args.sh; do
    # shellcheck disable=SC2016
    printf ': "${ARGSH_BUILTIN:=0}"\nsource %q\n' "${_bundle}" >"${TRACE_LIB}/${_f}"
  done
}

@test "ARGSH_TRACE: with BATS_LOAD, the tests source the bundle" {
  # The bundle defines argsh::main, and trace.sh alone does not. With
  # BATS_LOAD, a test that sources "${TRACE_LIB}/trace.sh" must get the
  # bundle, in pure bash. A bundle with argsh::main but without a working
  # trace passes that check, so a function that runs after the start of
  # a trace must also write its enter line to the trace file. The trace
  # file is in BATS_TEST_TMPDIR: bats removes that folder after the test,
  # also when an assertion fails.
  local _trace
  _trace="${BATS_TEST_TMPDIR:?}/trace.md"
  (
    unset ARGSH_TRACE
    source "${TRACE_LIB}/trace.sh"
    if declare -F argsh::main >/dev/null; then
      echo "bundle ARGSH_BUILTIN=${ARGSH_BUILTIN:-unset}"
    else
      echo "library"
    fi
    export ARGSH_TRACE="${_trace}"
    source "${TRACE_LIB}/trace.sh"
    __argsh_trace_init
    _sentinel_fn() { :; }
    _sentinel_fn
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  if [[ -n "${BATS_LOAD:-}" ]]; then
    grep -qxF "bundle ARGSH_BUILTIN=0" "${stdout}"
  else
    grep -qxF "library" "${stdout}"
  fi
  # The backticks are part of the trace line, not a command substitution.
  # shellcheck disable=SC2016
  grep -qF '`_sentinel_fn` enter' "${_trace}" || {
    echo "the trace has no enter line of _sentinel_fn"; cat "${_trace}"; false
  }
}

# ---------------------------------------------------------------------------
# ARGSH_TRACE — process trace
# ---------------------------------------------------------------------------

@test "ARGSH_TRACE: produces markdown with expected sections" {
  local _tmp _trace
  _tmp="$(mktemp -d)"
  _trace="${_tmp}/trace.md"

  (
    export ARGSH_BUILTIN=0
    export ARGSH_TRACE="${_trace}"
    export ARGSH_SOURCE="test-script.sh"
    source "${TRACE_LIB}/args.sh"
    source "${TRACE_LIB}/trace.sh"
    __argsh_trace_init "Alice"

    _test_main() {
      local name="world"
      local -a args=(
        'name' "Who to greet"
      )
      :args "Greeter" "${@}"
      echo "Hello, ${name}!"
    }
    _test_main Alice
  ) >"${stdout}" 2>"${stderr}" || status=$?

  # Script should have succeeded
  assert "${status}" -eq 0
  contains "Hello, Alice!" stdout

  # Trace file must exist
  assert -f "${_trace}"

  # Check expected sections in the markdown trace
  local _content
  _content="$(cat "${_trace}")"

  # Header section
  [[ "${_content}" == *"# Process Trace"* ]] || {
    echo "missing '# Process Trace' header"; cat "${_trace}"; false
  }
  [[ "${_content}" == *"**Date**:"* ]] || {
    echo "missing Date field"; cat "${_trace}"; false
  }
  [[ "${_content}" == *"**Args**: \`Alice\`"* ]] || {
    echo "missing Args field"; cat "${_trace}"; false
  }

  # Execution section
  [[ "${_content}" == *"## Execution"* ]] || {
    echo "missing '## Execution' section"; cat "${_trace}"; false
  }

  # Variables after :args
  [[ "${_content}" == *"Variables after"* ]] || {
    echo "missing 'Variables after' section"; cat "${_trace}"; false
  }
  [[ "${_content}" == *"Greeter"* ]] || {
    echo "missing :args title in trace"; cat "${_trace}"; false
  }
  [[ "${_content}" == *'name='* ]] || {
    echo "missing variable dump"; cat "${_trace}"; false
  }

  # Summary section
  [[ "${_content}" == *"## Summary"* ]] || {
    echo "missing '## Summary' section"; cat "${_trace}"; false
  }
  [[ "${_content}" == *"**Steps**:"* ]] || {
    echo "missing Steps in summary"; cat "${_trace}"; false
  }
  [[ "${_content}" == *"**Duration**:"* ]] || {
    echo "missing Duration in summary"; cat "${_trace}"; false
  }
  [[ "${_content}" == *"**Exit code**:"* ]] || {
    echo "missing Exit code in summary"; cat "${_trace}"; false
  }

  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: unset produces no trace file" {
  local _tmp _trace
  _tmp="$(mktemp -d)"
  _trace="${_tmp}/trace.md"

  (
    unset ARGSH_TRACE
    source "${TRACE_LIB}/args.sh"
    source "${TRACE_LIB}/trace.sh"
    __argsh_trace_init
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert ! -f "${_trace}"
  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: :usage dispatch is recorded" {
  local _tmp _trace
  _tmp="$(mktemp -d)"
  _trace="${_tmp}/trace.md"

  (
    export ARGSH_BUILTIN=0
    export ARGSH_TRACE="${_trace}"
    export ARGSH_SOURCE="dispatch-test.sh"
    source "${TRACE_LIB}/args.sh"
    source "${TRACE_LIB}/trace.sh"
    __argsh_trace_init "deploy"

    _test_app::deploy() {
      echo "deployed"
    }
    _test_app() {
      local -a usage=(
        'deploy|d' "Deploy the app"
      )
      :usage "App" "${@}"
      "${usage[@]}"
    }
    _test_app deploy
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "deployed" stdout
  assert -f "${_trace}"

  local _content
  _content="$(cat "${_trace}")"
  [[ "${_content}" == *"dispatch:"* ]] || {
    echo "missing dispatch entry in trace"; cat "${_trace}"; false
  }
  [[ "${_content}" == *"deploy"* ]] || {
    echo "missing deploy command in trace"; cat "${_trace}"; false
  }

  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: unset does not end a script that contains trace.sh" {
  # argsh.min.sh joins trace.sh with the other libraries into one script.
  # A top-level return or exit in trace.sh ends that script early. With
  # BATS_LOAD, the joined part is a source of the bundle, and an early
  # return of the bundle still reaches the next line. So the script also
  # checks for the stub that trace.sh defines last (trace.sh is the end of
  # the bundle): only a full read defines it. A return after that stub
  # still escapes both forms, so with BATS_LOAD the bundle also runs as a
  # script, as the CI image runs it: with --version (the version line),
  # and with a script file, which goes through the normal dispatch of
  # argsh::shebang (the line of the file). A return after the loop of the
  # flags of argsh::shebang passes the first run, but not the second.
  local _tmp _script
  _tmp="$(mktemp -d)"
  _script="${_tmp}/joined.sh"
  {
    cat "${TRACE_LIB}/trace.sh"
    echo 'echo "after trace.sh"'
    echo 'if declare -F __argsh_trace_usage >/dev/null; then echo "trace.sh ran to its end"; fi'
  } >"${_script}"

  # Run as a script, as `bash argsh.min.sh` does.
  (
    unset ARGSH_TRACE
    bash "${_script}"
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  contains "after trace.sh" stdout
  contains "trace.sh ran to its end" stdout

  # Sourced, as BATS_LOAD=argsh.min.sh does.
  status=0
  (
    unset ARGSH_TRACE
    # shellcheck disable=SC1090
    source "${_script}"
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  contains "after trace.sh" stdout
  contains "trace.sh ran to its end" stdout

  # The bundle as a script: its last line runs argsh::shebang with the
  # words of the script. A return or an exit before that line ends it
  # with no version line.
  if [[ -n "${BATS_LOAD:-}" ]]; then
    status=0
    env -u ARGSH_TRACE ARGSH_NO_AUTO_DOWNLOAD=1 ARGSH_BUILTIN=0 \
      bash "$(realpath "${BATS_LOAD}")" --version >"${stdout}" 2>"${stderr}" || status=$?
    assert "${status}" -eq 0
    grep -qE '^argsh [^ ]+ [(][^ ]+[)]$' "${stdout}" || {
      echo "the bundle as a script gave no version line"; cat "${stdout}" "${stderr}"; false
    }
    # The bundle sources the script file, so the script has the argsh
    # functions: string::trim gives the line. A script run in a new
    # bash has no string::trim.
    # The script text expands when the script runs, not here.
    # shellcheck disable=SC2016
    printf '%s\n' 'echo "dispatched: $(string::trim "  $*  ")"' >"${_tmp}/hello.sh"
    status=0
    env -u ARGSH_TRACE ARGSH_NO_AUTO_DOWNLOAD=1 ARGSH_BUILTIN=0 \
      bash "$(realpath "${BATS_LOAD}")" --no-builtin "${_tmp}/hello.sh" one two >"${stdout}" 2>"${stderr}" || status=$?
    assert "${status}" -eq 0
    grep -qx 'dispatched: one two' "${stdout}" || {
      echo "the bundle as a script gave no line for a script file"; cat "${stdout}" "${stderr}"; false
    }
  fi

  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: a second source of trace.sh follows the current ARGSH_TRACE" {
  local _tmp _trace
  _tmp="$(mktemp -d)"
  _trace="${_tmp}/trace.md"

  # Unset: only the no-op stubs.
  (
    unset ARGSH_TRACE
    source "${TRACE_LIB}/trace.sh"
    source "${TRACE_LIB}/trace.sh"
    declare -F __argsh_trace_init __argsh_trace_args __argsh_trace_usage >/dev/null || {
      echo "a no-op stub is missing"; exit 1
    }
    if declare -F __argsh_trace_debug_hook >/dev/null; then
      echo "a trace function is defined with ARGSH_TRACE unset"; exit 1
    fi
    __argsh_trace_init
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  is_empty stdout

  # Set: the trace functions, and the second source resets the state.
  status=0
  (
    export ARGSH_TRACE="${_trace}"
    source "${TRACE_LIB}/trace.sh"
    __ARGSH_TRACE_STEP=5
    source "${TRACE_LIB}/trace.sh"
    declare -F __argsh_trace_debug_hook __argsh_trace_exit_hook >/dev/null || {
      echo "a trace function is missing"; exit 1
    }
    [[ "${__ARGSH_TRACE_FILE}" == "${_trace}" ]] || { echo "wrong trace file"; exit 1; }
    (( __ARGSH_TRACE_STEP == 0 )) || { echo "state not reset"; exit 1; }
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  is_empty stdout

  # Set, then unset: the second source puts the no-op stubs back.
  status=0
  (
    export ARGSH_TRACE="${_trace}"
    source "${TRACE_LIB}/trace.sh"
    unset ARGSH_TRACE
    source "${TRACE_LIB}/trace.sh"
    __argsh_trace_init
    __argsh_trace_args "Title"
    __argsh_trace_usage "func" "cmd"
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  is_empty stdout
  assert ! -f "${_trace}"

  # Unset, then set: the second source replaces the stubs.
  status=0
  (
    unset ARGSH_TRACE
    source "${TRACE_LIB}/trace.sh"
    export ARGSH_TRACE="${_trace}"
    source "${TRACE_LIB}/trace.sh"
    __argsh_trace_init "Alice"
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  assert -f "${_trace}"
  [[ "$(cat "${_trace}")" == *"# Process Trace"* ]] || {
    echo "missing '# Process Trace' header"; cat "${_trace}"; false
  }

  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: a source with ARGSH_TRACE unset after the init stops the trace" {
  local _tmp _trace
  _tmp="$(mktemp -d)"
  _trace="${_tmp}/trace.md"

  # The second source removes the DEBUG and EXIT traps of __argsh_trace_init.
  # A later function call and the end of the shell add no lines to the trace.
  (
    export ARGSH_TRACE="${_trace}"
    source "${TRACE_LIB}/trace.sh"
    __argsh_trace_init "Alice"
    unset ARGSH_TRACE
    source "${TRACE_LIB}/trace.sh"
    trap -p DEBUG >"${_tmp}/traps"
    trap -p EXIT >>"${_tmp}/traps"
    wc -l <"${_trace}" >"${_tmp}/lines"
    traced() { :; }
    traced
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  [[ ! -s "${_tmp}/traps" ]] || {
    echo "a trap of the trace is still set:"; cat "${_tmp}/traps"; false
  }
  assert "$(wc -l <"${_trace}")" -eq "$(cat "${_tmp}/lines")"
  if grep -q '## Summary' "${_trace}"; then
    echo "the EXIT trap of the trace is still set"; cat "${_trace}"; false
  fi

  # Traps that the script set are not removed.
  status=0
  (
    export ARGSH_TRACE="${_trace}"
    source "${TRACE_LIB}/trace.sh"
    trap 'echo "own exit trap"' EXIT
    trap ': own debug trap' DEBUG
    unset ARGSH_TRACE
    source "${TRACE_LIB}/trace.sh"
    trap -p DEBUG
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  contains "own exit trap" stdout
  grep -qxF "trap -- ': own debug trap' DEBUG" "${stdout}"

  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: a re-source keeps a chained trap and the DEBUG trap of the script" {
  local _tmp _script
  _tmp="$(mktemp -d)"
  _script="${_tmp}/script.sh"

  # After the init, the script chains its own commands into the DEBUG and
  # EXIT traps of the trace. A source with ARGSH_TRACE unset keeps both
  # traps, the cleanup runs, and the chained hooks write nothing.
  cat >"${_script}" <<'EOF'
cleanup() { echo "cleanup ran"; }
export ARGSH_TRACE="${2}"
source "${1}/trace.sh"
__argsh_trace_init "Alice"
trap 'cleanup; __argsh_trace_exit_hook $?' EXIT
trap ': own debug trap; __argsh_trace_debug_hook' DEBUG
unset ARGSH_TRACE
source "${1}/trace.sh"
trap -p DEBUG
trap -p EXIT
wc -l <"${2}" >"${2}.lines"
traced() { :; }
traced
EOF
  env -u ARGSH_TRACE bash -euo pipefail "${_script}" "${TRACE_LIB}" "${_tmp}/chained.md" \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  is_empty stderr
  grep -qxF "trap -- ': own debug trap; __argsh_trace_debug_hook' DEBUG" "${stdout}"
  grep -qxF "trap -- 'cleanup; __argsh_trace_exit_hook \$?' EXIT" "${stdout}"
  grep -qxF "cleanup ran" "${stdout}"
  assert "$(wc -l <"${_tmp}/chained.md")" -eq "$(cat "${_tmp}/chained.md.lines")"
  if grep -q '## Summary' "${_tmp}/chained.md"; then
    echo "the chained exit hook still writes to the trace"; cat "${_tmp}/chained.md"; false
  fi

  # functrace: the init turned it on, so the source with ARGSH_TRACE unset
  # turns it off again, also after a second source with ARGSH_TRACE set. If
  # the script turned it on before the init, it stays on. In mode "again",
  # the trace starts and stops twice, and the script turns functrace on
  # between the two: the second stop does not turn it off. In mode
  # "after-init", the script turns functrace on after the init: the stop
  # turns it off, because the shell cannot tell the two apart (the rule in
  # docs/environment-variables.mdx).
  cat >"${_script}" <<'EOF'
[[ "${3:-}" != "on" ]] || set -o functrace
export ARGSH_TRACE="${2}"
source "${1}/trace.sh"
__argsh_trace_init "Alice"
[[ "${3:-}" != "twice" ]] || source "${1}/trace.sh"
[[ "${3:-}" != "after-init" ]] || set -o functrace
unset ARGSH_TRACE
source "${1}/trace.sh"
if [[ "${3:-}" == "again" ]]; then
  set -o functrace
  export ARGSH_TRACE="${2}"
  source "${1}/trace.sh"
  __argsh_trace_init "Bob"
  unset ARGSH_TRACE
  source "${1}/trace.sh"
fi
if [[ -o functrace ]]; then echo "functrace on"; else echo "functrace off"; fi
EOF
  local _mode _want
  for _mode in "off:" "off:twice" "off:after-init" "on:on" "on:again"; do
    _want="${_mode%%:*}"
    status=0
    env -u ARGSH_TRACE bash -euo pipefail "${_script}" "${TRACE_LIB}" "${_tmp}/ft.md" "${_mode#*:}" \
      >"${stdout}" 2>"${stderr}" || status=$?
    assert "${status}" -eq 0
    grep -qxF "functrace ${_want}" "${stdout}" || {
      echo "mode '${_mode#*:}': want functrace ${_want}"; false
    }
  done

  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: a stop keeps the wrappers that the script defined around the hooks" {
  local _tmp _script _own _t
  _tmp="$(mktemp -d)"
  _script="${_tmp}/script.sh"

  # After the init, the script saves the EXIT and DEBUG hooks under other
  # names and defines wrappers around them. The EXIT wrapper runs a cleanup,
  # the DEBUG wrapper counts its calls. After a source with ARGSH_TRACE
  # unset, the wrappers still run and nothing writes to the trace. Without
  # an argument, the traps of the init stay as they are. With "own", the
  # script sets its own EXIT trap that calls the wrapper. With "exit-only",
  # the script wraps only the EXIT hook: the stop removes the DEBUG trap of
  # the init and keeps its EXIT trap. With "debug-only", the script wraps
  # only the DEBUG hook: the stop removes the EXIT trap of the init and
  # keeps its DEBUG trap. With "resource", the script sources trace.sh again
  # with ARGSH_TRACE still set before the stop: that source keeps both
  # wrappers, so the stop keeps both traps of the init.
  # In each mode the init sets the EXIT trap of the trace, and functrace is
  # on before the stop. After the stop, functrace is off only in mode
  # exit-only: there the stop removes the DEBUG trap of the init. In each
  # other mode the stop keeps the DEBUG trap, and functrace stays on.
  cat >"${_script}" <<'EOF'
export ARGSH_TRACE="${2}"
source "${1}/trace.sh"
__argsh_trace_init "Alice"
trap -p EXIT >"${2}.exit-start"
if [[ "${3:-}" != "debug-only" ]]; then
  eval "saved_exit_hook() $(declare -f __argsh_trace_exit_hook | tail -n +2)"
  __argsh_trace_exit_hook() { echo "cleanup ran"; saved_exit_hook "$@"; }
fi
if [[ "${3:-}" != "exit-only" ]]; then
  eval "saved_debug_hook() $(declare -f __argsh_trace_debug_hook | tail -n +2)"
  __argsh_trace_debug_hook() { debug_calls=$(( ${debug_calls:-0} + 1 )); saved_debug_hook; }
fi
[[ "${3:-}" != "own" ]] || trap '__argsh_trace_exit_hook "$?"' EXIT
[[ "${3:-}" != "resource" ]] || source "${1}/trace.sh"
if [[ $- == *T* ]]; then echo "functrace before the stop: on"; else echo "functrace before the stop: off"; fi
unset ARGSH_TRACE
source "${1}/trace.sh"
if [[ $- == *T* ]]; then echo "functrace after the stop: on"; else echo "functrace after the stop: off"; fi
trap -p DEBUG >"${2}.debug"
trap -p EXIT >"${2}.exit"
wc -l <"${2}" >"${2}.lines"
debug_calls=0
traced() { :; }
traced
echo "debug calls after the stop: ${debug_calls}"
EOF
  for _own in "" "own" "exit-only" "debug-only" "resource"; do
    _t="${_tmp}/trace${_own}.md"
    status=0
    env -u ARGSH_TRACE bash -euo pipefail "${_script}" "${TRACE_LIB}" "${_t}" "${_own}" \
      >"${stdout}" 2>"${stderr}" || status=$?
    assert "${status}" -eq 0
    is_empty stderr
    grep -qxF "trap -- '__argsh_trace_exit_hook \$?' EXIT" "${_t}.exit-start" || {
      echo "mode '${_own}': the init did not set its EXIT trap:"; cat "${_t}.exit-start"; false
    }
    grep -qxF "functrace before the stop: on" "${stdout}" || {
      echo "mode '${_own}': functrace is off before the stop"; false
    }
    if [[ "${_own}" == "exit-only" ]]; then
      grep -qxF "functrace after the stop: off" "${stdout}" || {
        echo "mode '${_own}': the stop removed the DEBUG trap, and functrace is still on"; false
      }
    else
      grep -qxF "functrace after the stop: on" "${stdout}" || {
        echo "mode '${_own}': the stop kept the DEBUG trap, and functrace is off"; false
      }
    fi
    if [[ "${_own}" == "debug-only" ]]; then
      [[ ! -s "${_t}.exit" ]] || {
        echo "mode '${_own}': the EXIT trap of the init is still set:"; cat "${_t}.exit"; false
      }
      grep -qxF "trap -- '__argsh_trace_debug_hook' DEBUG" "${_t}.debug"
    else
      grep -qxF "cleanup ran" "${stdout}"
    fi
    if [[ "${_own}" == "resource" ]]; then
      grep -qxF "trap -- '__argsh_trace_debug_hook' DEBUG" "${_t}.debug"
      grep -qxF "trap -- '__argsh_trace_exit_hook \$?' EXIT" "${_t}.exit"
    fi
    if [[ "${_own}" == "exit-only" ]]; then
      [[ ! -s "${_t}.debug" ]] || {
        echo "mode '${_own}': the DEBUG trap of the init is still set"; false
      }
      grep -qxF "trap -- '__argsh_trace_exit_hook \$?' EXIT" "${_t}.exit"
    elif grep -qxF "debug calls after the stop: 0" "${stdout}"; then
      echo "mode '${_own}': the DEBUG wrapper does not run after the stop"; false
    fi
    assert "$(wc -l <"${_t}")" -eq "$(cat "${_t}.lines")"
    if grep -q '## Summary' "${_t}"; then
      echo "mode '${_own}': the saved exit hook still writes to the trace"; false
    fi
  done

  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: a stop after the script removed the DEBUG hook turns the trace off" {
  local _tmp _script _mode _t
  _tmp="$(mktemp -d)"
  _script="${_tmp}/script.sh"

  # After the init, the script sets its own DEBUG trap and removes the DEBUG
  # hook. The EXIT trap still calls the EXIT hook: without an argument it is
  # the trap of the init, with "chained" the script chains a cleanup into
  # it. With "wrapped", it is the trap of the init, and the script wraps the
  # EXIT hook with a cleanup: the stop keeps that trap, because the hook
  # differs. A source with ARGSH_TRACE unset turns the trace off, so the
  # EXIT hook writes nothing. Mode "wrapped-live" is mode "wrapped" without
  # the stop: there the EXIT hook of the trace, in the wrapper, writes the
  # summary. So the missing summary of the other modes comes from the stop,
  # not from a hook that writes nothing.
  cat >"${_script}" <<'EOF'
export ARGSH_TRACE="${2}"
source "${1}/trace.sh"
__argsh_trace_init "Alice"
trap ': own debug trap' DEBUG
unset -f __argsh_trace_debug_hook
[[ "${3:-}" != "chained" ]] || trap 'echo "cleanup ran"; __argsh_trace_exit_hook $?' EXIT
if [[ "${3:-}" == wrapped* ]]; then
  eval "saved_exit_hook() $(declare -f __argsh_trace_exit_hook | tail -n +2)"
  __argsh_trace_exit_hook() { echo "cleanup ran"; saved_exit_hook "$@"; }
fi
if [[ "${3:-}" != "wrapped-live" ]]; then
  unset ARGSH_TRACE
  source "${1}/trace.sh"
fi
trap -p DEBUG
trap -p EXIT >"${2}.exit"
EOF
  for _mode in "" "chained" "wrapped" "wrapped-live"; do
    _t="${_tmp}/trace${_mode}.md"
    status=0
    env -u ARGSH_TRACE bash -euo pipefail "${_script}" "${TRACE_LIB}" "${_t}" "${_mode}" \
      >"${stdout}" 2>"${stderr}" || status=$?
    assert "${status}" -eq 0
    is_empty stderr
    grep -qxF "trap -- ': own debug trap' DEBUG" "${stdout}"
    if [[ "${_mode}" == "chained" ]]; then
      grep -qxF "trap -- 'echo \"cleanup ran\"; __argsh_trace_exit_hook \$?' EXIT" "${_t}.exit"
      grep -qxF "cleanup ran" "${stdout}"
    elif [[ "${_mode}" == wrapped* ]]; then
      grep -qxF "trap -- '__argsh_trace_exit_hook \$?' EXIT" "${_t}.exit"
      grep -qxF "cleanup ran" "${stdout}"
    else
      [[ ! -s "${_t}.exit" ]] || {
        echo "the EXIT trap of the init is still set:"; cat "${_t}.exit"; false
      }
    fi
    if [[ "${_mode}" == "wrapped-live" ]]; then
      if ! grep -qxF '## Summary' "${_t}" || ! grep -qxF -- '- **Exit code**: 0' "${_t}"; then
        echo "mode '${_mode}': the EXIT hook wrote no summary"; cat "${_t}"; false
      fi
    elif grep -q '## Summary' "${_t}"; then
      echo "mode '${_mode}': the EXIT hook still writes to the trace"; cat "${_t}"; false
    fi
  done

  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: a trace file that cannot be written does not stop a set -e script" {
  local _tmp _script
  _tmp="$(mktemp -d)"
  _script="${_tmp}/cli.sh"
  cat >"${_script}" <<'EOF'
source "${1}/trace.sh"
source "${1}/args.sh"
shift
__argsh_trace_init "${@}"
# The trace directory goes away after the init: no hook can write.
[[ -z "${REMOVE_DIR:-}" ]] || rm -r "${REMOVE_DIR}"
main::run() {
  local name=""
  local -a args=(
    'name|n' "A name"
  )
  :args "Run" "${@}"
  echo "name=${name}"
}
main() {
  local -a usage=(
    'run' "Run a command"
  )
  :usage "Test CLI" "${@}"
  "${usage[@]}"
}
main "${@}"
echo "end of script"
EOF

  # The directory of the trace file does not exist: the init cannot create
  # the file, and the trace stays off.
  ARGSH_TRACE="${_tmp}/missing/trace.md" ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${TRACE_LIB}" run --name Alice \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  contains "name=Alice" stdout
  contains "end of script" stdout

  status=0
  ARGSH_TRACE="${_tmp}/missing/trace.md" ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${TRACE_LIB}" run --bogus \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 2
  contains "unknown flag: --bogus" stderr

  # The trace file goes away after the init: the DEBUG, :usage, :args and
  # EXIT hooks cannot write. They print nothing and keep the exit status.
  status=0
  mkdir "${_tmp}/gone"
  ARGSH_TRACE="${_tmp}/gone/trace.md" REMOVE_DIR="${_tmp}/gone" ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${TRACE_LIB}" run --name Alice \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  is_empty stderr
  contains "name=Alice" stdout
  contains "end of script" stdout

  status=0
  mkdir "${_tmp}/gone"
  ARGSH_TRACE="${_tmp}/gone/trace.md" REMOVE_DIR="${_tmp}/gone" ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${TRACE_LIB}" run --bogus \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 2
  contains "unknown flag: --bogus" stderr

  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: the :args trace without an args array closes its block" {
  local _tmp _trace
  _tmp="$(mktemp -d)"
  _trace="${_tmp}/trace.md"

  (
    export ARGSH_TRACE="${_trace}"
    source "${TRACE_LIB}/trace.sh"
    unset args
    __argsh_trace_args "No args"
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  # The opening and the closing fence, then the end of the details block.
  assert "$(grep -c '^  ```$' "${_trace}")" -eq 2
  grep -q '^  </details>$' "${_trace}" || {
    echo "missing </details>"; cat "${_trace}"; false
  }

  rm -rf "${_tmp}"
}

# ---------------------------------------------------------------------------
# args.sh without trace.sh
# ---------------------------------------------------------------------------

@test "args.sh: :args without trace.sh does not stop a set -e script" {
  # A script can source args.sh without trace.sh (.bin/argsh does). Under
  # set -e, an :args that returns non-zero ends such a script. The script
  # also calls :usage, but this test does not guard it: the hook line is not
  # the last command of :usage, so a missing hook there cannot end a script.
  # It sources the library file args.sh also with BATS_LOAD: the bundle
  # always holds trace.sh.
  local _tmp _script
  _tmp="$(mktemp -d)"
  _script="${_tmp}/cli.sh"
  cat >"${_script}" <<'EOF'
source "${1}/args.sh"
shift
if declare -F __argsh_trace_args >/dev/null; then
  echo "trace.sh is loaded"
  exit 1
fi
main::run() {
  local name=""
  local -a args=(
    'name|n' "A name"
  )
  :args "Run" "${@}"
  echo "name=${name}"
}
main() {
  local -a usage=(
    'run' "Run a command"
  )
  :usage "Test CLI" "${@}"
  "${usage[@]}"
}
main "${@}"
echo "end of script"
EOF

  # Valid input: exit 0, and the script runs to its end.
  env -u ARGSH_TRACE ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" run --name Alice \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  is_empty stderr
  contains "name=Alice" stdout
  contains "end of script" stdout

  # An unknown flag: :args stops the script with the usage error status 2.
  status=0
  env -u ARGSH_TRACE ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" run --bogus \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 2
  contains "unknown flag: --bogus" stderr

  # A flag without its value: :args stops the script with status 2.
  status=0
  env -u ARGSH_TRACE ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" run --name \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 2
  contains "missing value for flag: name" stderr
  if grep -q 'end of script' "${stdout}"; then
    echo "the script ran to its end"; cat "${stdout}"; false
  fi

  # An unknown command: :usage stops the script with status 2.
  status=0
  env -u ARGSH_TRACE ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" bogus \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 2
  contains "Invalid command: bogus" stderr

  rm -rf "${_tmp}"
}

@test "args.sh: :usage with a flag and no command prints the help under set -u" {
  # The command table is not empty, and the only argument is a valid flag.
  # :usage finds no command and prints the help. It must not read an unset
  # command variable.
  local _tmp _script
  _tmp="$(mktemp -d)"
  _script="${_tmp}/cli.sh"
  cat >"${_script}" <<'EOF'
source "${1}/args.sh"
shift
main::run() { echo "run"; }
main() {
  local verbose=0 quiet=0
  local -a usage=(
    'run' "Run a command"
  )
  local -a args=(
    'verbose|v:+' "Verbose output"
    'quiet|q:+'   "Quiet output"
  )
  :usage "Test CLI" "${@}"
  echo "verbose=${verbose} quiet=${quiet}"
  "${usage[@]}"
  echo "after the help"
}
main "${@}"
EOF

  # :usage sets the flag, in the long and the short form, and each flag of
  # a cluster of short flags. The help exits with status 0 and ends the
  # run: the line after it does not print.
  local _case _flag _want
  for _case in "--verbose:verbose=1 quiet=0" "-v:verbose=1 quiet=0" "-vq:verbose=1 quiet=1"; do
    _flag="${_case%%:*}"
    _want="${_case#*:}"
    status=0
    env -u ARGSH_TRACE ARGSH_BUILTIN=0 \
      bash -euo pipefail "${_script}" "${TRACE_LIB}" "${_flag}" \
      >"${stdout}" 2>"${stderr}" || status=$?
    assert "${status}" -eq 0
    is_empty stderr
    grep -qxF "${_want}" "${stdout}" || {
      echo "${_flag}: want '${_want}'"; cat "${stdout}"; false
    }
    contains "Available Commands:" stdout
    if grep -qxF "after the help" "${stdout}"; then
      echo "${_flag}: the run went on after the help"; cat "${stdout}"; false
    fi
  done

  rm -rf "${_tmp}"
}
