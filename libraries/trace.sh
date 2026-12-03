#!/usr/bin/env bash
# @file trace
# @brief Process trace via ARGSH_TRACE env var
# @description
#   When ARGSH_TRACE is set to a file path, writes a structured markdown
#   trace of the script's execution. Tracks function entry/exit with timing,
#   variable state after :args calls, and command dispatch via :usage.
#
#   Activation: export ARGSH_TRACE=/tmp/trace.md
#   The trace file is written incrementally during execution.
set -euo pipefail

# Guard: define the trace functions only when ARGSH_TRACE is set to a
# non-empty file path. When tracing is off, define no-op stubs, so call
# sites need no conditionals.
#
# The file is one if/else with no top-level return or exit: argsh.min.sh
# joins this file with the other libraries into one script, and a
# top-level return there ends the script before its command dispatch.
if [[ -z "${ARGSH_TRACE:-}" ]]; then
  # A source with ARGSH_TRACE unset stops a trace that __argsh_trace_init
  # started. Turn the trace off: with an empty trace file, the hooks return
  # at once. The hooks stay defined, so a trap that stays can call them,
  # and a wrapper that the script defined around a hook keeps working.
  # Without functrace, a sourced file cannot see or remove the DEBUG trap,
  # so this also covers that trap.
  __ARGSH_TRACE_FILE=""
  # Remove a DEBUG or EXIT trap only if its action is exactly the action
  # that __argsh_trace_init set and its hook is still the hook of this
  # file. The check compares text, so it keeps a trap whose action or hook
  # differs. A trap that the script set again with the same action, while
  # the hook is unchanged, is removed like the trap of the init.
  # Each check runs only if its hook exists, so a normal source with
  # tracing off does not start a subshell here.
  if declare -F __argsh_trace_debug_hook >/dev/null &&
    [[ "$(trap -p DEBUG)" == "trap -- '__argsh_trace_debug_hook' DEBUG" ]] &&
    [[ "$(declare -f __argsh_trace_debug_hook)" == "${__ARGSH_TRACE_HOOK_DEBUG:-}" ]]; then
    trap - DEBUG
    # The stop turns functrace off only when __argsh_trace_init turned it
    # on and the DEBUG trap and its hook are still those of this file (the
    # check above). With a wrapped hook or another DEBUG action, functrace
    # stays on, and the line after this block forgets that the init turned
    # it on. The shell cannot tell a set -T (set -o functrace) of the
    # script after the start from the one of the init, so the stop also
    # turns off a set -T that the script ran after the start. A script
    # that needs functrace after the stop runs set -T again after it.
    (( ! ${__ARGSH_TRACE_FUNCTRACE:-0} )) || set +o functrace
  fi
  __ARGSH_TRACE_FUNCTRACE=0
  if declare -F __argsh_trace_exit_hook >/dev/null &&
    [[ "$(trap -p EXIT)" == "trap -- '__argsh_trace_exit_hook \$?' EXIT" ]] &&
    [[ "$(declare -f __argsh_trace_exit_hook)" == "${__ARGSH_TRACE_HOOK_EXIT:-}" ]]; then
    trap - EXIT
  fi
  # No-op stubs — zero overhead when tracing is disabled.
  __argsh_trace_init()  { :; }
  __argsh_trace_args()  { :; }
  __argsh_trace_usage() { :; }
else
  # ── Internal state ──────────────────────────────────────────────────────
  # obfus ignore variable
  declare -g  __ARGSH_TRACE_FILE="${ARGSH_TRACE}"
  # obfus ignore variable
  declare -gi __ARGSH_TRACE_START=0
  # obfus ignore variable
  declare -gi __ARGSH_TRACE_STEP=0
  # obfus ignore variable
  declare -gi __ARGSH_TRACE_DEPTH=0
  # obfus ignore variable
  declare -ga __ARGSH_TRACE_STACK=()
  # 1 if __argsh_trace_init turned functrace on. Keep the value of an
  # earlier source.
  # obfus ignore variable
  declare -gi __ARGSH_TRACE_FUNCTRACE="${__ARGSH_TRACE_FUNCTRACE:-0}"

  # ── Helpers ─────────────────────────────────────────────────────────────

  # Milliseconds since epoch (bash 5+ has EPOCHREALTIME; fall back to date).
  __argsh_trace_ms() {
    if [[ -n "${EPOCHREALTIME:-}" ]]; then
      local s="${EPOCHREALTIME%.*}"
      local f="${EPOCHREALTIME#*.}"
      # EPOCHREALTIME has 6 fractional digits; take first 3 for ms.
      echo $(( s * 1000 + 10#${f:0:3} ))
    else
      date +%s%3N 2>/dev/null || echo $(( $(date +%s) * 1000 ))
    fi
  }

  # Write a line to the trace file. A write that fails does not stop the
  # script. 2>/dev/null comes first, so a failed open prints no message.
  __argsh_trace_write() {
    echo "${*}" 2>/dev/null >> "${__ARGSH_TRACE_FILE}" || :
  }

  # ── Initialization ──────────────────────────────────────────────────────

  # @description Initialize the trace file with a header section.
  # Called once from main.sh after ARGSH_SOURCE is set.
  # @arg $@ string Original script arguments
  __argsh_trace_init() {
    __ARGSH_TRACE_START="$(__argsh_trace_ms)"
    __ARGSH_TRACE_STEP=0
    __ARGSH_TRACE_DEPTH=0
    __ARGSH_TRACE_STACK=()

    # Truncate and write header. If the file cannot be written, bash prints
    # the error once, the trace stays off and the script continues.
    {
      echo "# Process Trace"
      echo ""
      echo "- **Script**: ${ARGSH_SOURCE:-unknown}"
      echo "- **Date**: $(date -Iseconds 2>/dev/null || date)"
      echo "- **Args**: \`${*}\`"
      echo "- **PID**: $$"
      echo ""
      echo "## Execution"
      echo ""
    } > "${__ARGSH_TRACE_FILE}" || return 0

    # Enable functrace so DEBUG trap fires inside functions too. Remember
    # if it was off, so that a source with ARGSH_TRACE unset turns it off.
    [[ -o functrace ]] || __ARGSH_TRACE_FUNCTRACE=1
    set -o functrace

    # Set up the DEBUG trap for function entry/exit tracking.
    # The trap fires before every simple command; we filter to only
    # record function call/return boundaries.
    trap '__argsh_trace_debug_hook' DEBUG

    # Set up EXIT trap to write the summary section.
    trap '__argsh_trace_exit_hook $?' EXIT
  }

  # ── DEBUG trap ──────────────────────────────────────────────────────────

  # A source with ARGSH_TRACE set defines a hook only while it is the hook
  # of this file, or not defined yet. Each definition saves its text: the
  # stop removes a trap of __argsh_trace_init only while its hook is still
  # that text. A hook that the script replaced (for example a wrapper that
  # runs a cleanup and then calls the hook of this file) stays, also when
  # the script sources this file again with ARGSH_TRACE set.
  if ! declare -F __argsh_trace_debug_hook >/dev/null ||
    [[ "$(declare -f __argsh_trace_debug_hook)" == "${__ARGSH_TRACE_HOOK_DEBUG:-}" ]]; then
    __argsh_trace_debug_hook() {
      # The trace is off after a stop.
      [[ -n "${__ARGSH_TRACE_FILE:-}" ]] || return 0
      # Only trace at function boundaries: FUNCNAME[0] is this hook,
      # FUNCNAME[1] is the calling context. Track depth changes.
      local _depth=$(( ${#FUNCNAME[@]} - 2 ))  # subtract hook + main
      (( _depth >= 0 )) || _depth=0

      # Skip internal trace functions to avoid recursion.
      case "${FUNCNAME[1]:-}" in
        __argsh_trace_*) return 0 ;;
      esac

      local _func="${FUNCNAME[1]:-main}"
      local _now

      if (( _depth > __ARGSH_TRACE_DEPTH )); then
        # Function entry
        _now="$(__argsh_trace_ms)"
        __ARGSH_TRACE_STACK+=("${_func}:${_now}")
        __ARGSH_TRACE_DEPTH=${_depth}
        (( ++__ARGSH_TRACE_STEP ))
        local _indent=""
        local _i
        for (( _i=0; _i < _depth; _i++ )); do _indent+="  "; done
        __argsh_trace_write "${_indent}- **[${__ARGSH_TRACE_STEP}]** \`${_func}\` enter (+$(( _now - __ARGSH_TRACE_START ))ms)"
      elif (( _depth < __ARGSH_TRACE_DEPTH )); then
        # Function exit — pop stack entries until we match depth
        _now="$(__argsh_trace_ms)"
        while (( ${#__ARGSH_TRACE_STACK[@]} > _depth )); do
          local _top="${__ARGSH_TRACE_STACK[-1]}"
          unset '__ARGSH_TRACE_STACK[-1]'
          local _top_func="${_top%%:*}"
          local _top_start="${_top##*:}"
          local _elapsed=$(( _now - _top_start ))
          local _indent=""
          local _d=$(( ${#__ARGSH_TRACE_STACK[@]} + 1 ))
          local _i
          for (( _i=0; _i < _d; _i++ )); do _indent+="  "; done
          __argsh_trace_write "${_indent}- \`${_top_func}\` exit (${_elapsed}ms)"
        done
        __ARGSH_TRACE_DEPTH=${_depth}
      fi
    }
    __ARGSH_TRACE_HOOK_DEBUG="$(declare -f __argsh_trace_debug_hook)"
  fi

  # ── :args integration ───────────────────────────────────────────────────

  # @description Write variable state after a :args call to the trace file.
  # Called from :args (pure bash) after parsing completes.
  # @arg $1 string The title passed to :args
  # Reads `args` array from caller scope.
  __argsh_trace_args() {
    local _title="${1:-}"
    local _now
    _now="$(__argsh_trace_ms)"
    local _indent=""
    local _i
    for (( _i=0; _i <= __ARGSH_TRACE_DEPTH; _i++ )); do _indent+="  "; done

    __argsh_trace_write ""
    __argsh_trace_write "${_indent}<details><summary>Variables after <code>:args \"${_title}\"</code> (+$(( _now - __ARGSH_TRACE_START ))ms)</summary>"
    __argsh_trace_write ""
    __argsh_trace_write "${_indent}\`\`\`"

    # Dump each variable defined in the args array.
    # The args array has pairs: 'field_spec' 'description'.
    # We extract the field name and print its current value.
    # Without an args array the loop runs zero times, and the block closes.
    declare -p args &>/dev/null || local -a args=()
    local _fi _fname _fval
    for (( _fi=0; _fi < ${#args[@]}; _fi+=2 )); do
      [[ "${args[_fi]}" != "-" ]] || continue
      _fname="${args[_fi]}"
      _fname="${_fname/[|:]*}"
      _fname="${_fname#\#}"
      _fname="${_fname//-/_}"
      [[ -n "${_fname}" ]] || continue
      # Use declare -p to get the value representation safely.
      _fval="$(declare -p "${_fname}" 2>/dev/null)" || _fval="${_fname}=(unset)"
      # Strip the declare prefix to just show name=value.
      _fval="${_fval#declare -* }"
      __argsh_trace_write "${_indent}${_fval}"
    done

    __argsh_trace_write "${_indent}\`\`\`"
    __argsh_trace_write "${_indent}</details>"
    __argsh_trace_write ""
  }

  # ── :usage integration ──────────────────────────────────────────────────

  # @description Record the command path after :usage dispatches.
  # Called from :usage after resolving the subcommand.
  # @arg $1 string The resolved function name
  # @arg $2 string The command name the user typed
  __argsh_trace_usage() {
    local _func="${1:-}" _cmd="${2:-}"
    local _now
    _now="$(__argsh_trace_ms)"
    local _indent=""
    local _i
    for (( _i=0; _i <= __ARGSH_TRACE_DEPTH; _i++ )); do _indent+="  "; done
    __argsh_trace_write "${_indent}- dispatch: \`${_cmd}\` -> \`${_func}\` (+$(( _now - __ARGSH_TRACE_START ))ms)"
  }

  # ── EXIT trap ───────────────────────────────────────────────────────────

  # Defined once, as the DEBUG hook above.
  if ! declare -F __argsh_trace_exit_hook >/dev/null ||
    [[ "$(declare -f __argsh_trace_exit_hook)" == "${__ARGSH_TRACE_HOOK_EXIT:-}" ]]; then
    __argsh_trace_exit_hook() {
      local _exit_code="${1:-$?}"
      # The trace is off after a stop.
      [[ -n "${__ARGSH_TRACE_FILE:-}" ]] || return 0
      local _now
      _now="$(__argsh_trace_ms)"
      local _elapsed=$(( _now - __ARGSH_TRACE_START ))

      # A failed write must not change the exit status of the script.
      {
        echo ""
        echo "## Summary"
        echo ""
        echo "- **Steps**: ${__ARGSH_TRACE_STEP}"
        echo "- **Duration**: ${_elapsed}ms"
        echo "- **Exit code**: ${_exit_code}"
      } 2>/dev/null >> "${__ARGSH_TRACE_FILE}" || :
    }
    __ARGSH_TRACE_HOOK_EXIT="$(declare -f __argsh_trace_exit_hook)"
  fi
fi
