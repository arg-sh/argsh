#!/usr/bin/env bash
# @file args
# @brief Functions for working with arguments
# @description
#   This file contains functions for working with arguments
set -euo pipefail

: "${ARGSH_VERSION:=unknown}"
: "${ARGSH_COMMIT_SHA:=unknown}"
: "${ARGSH_FIELD_WIDTH:=24}"
# obfus ignore variable
COMMANDNAME=("$(s="${ARGSH_SOURCE:-"${0}"}"; echo "${s##*/}")")

# @internal
# shellcheck disable=SC1090
import() { declare -A _i; (( ${_i[${1}]:-} )) || { _i[${1}]=1; . "${BASH_SOURCE[0]%/*}/${1}.sh"; } }

# ── Try loading native builtins (.so) for 100-1000x performance ────
# Falls back to pure bash if unavailable.
# Shared builtins list — also used by argsh::builtin::try() in main.sh.
# obfus ignore variable
declare -ga __ARGSH_BUILTINS=(:usage :usage::help :usage::completion :usage::docgen :usage::mcp :args
  is::array is::uninitialized is::set is::tty
  args::field_name to::int to::float to::boolean to::file to::string
  lib::pull lib::push
  # argsh disable=AG013
  import import::clear)
# Library directory for builtin import resolution (plain names like `import string`)
# obfus ignore variable
declare -g __ARGSH_LIB_DIR="${BASH_SOURCE[0]%/*}"

# shellcheck disable=SC2120
__argsh_try_builtin() {
  local _so _d
  local -r _n="argsh.so"
  # Search order: ARGSH_BUILTIN_PATH, PATH_LIB, PATH_BIN, LD_LIBRARY_PATH, BASH_LOADABLES_PATH
  for _so in \
    "${ARGSH_BUILTIN_PATH:-}" \
    "${PATH_LIB:+${PATH_LIB}/${_n}}" \
    "${PATH_BIN:+${PATH_BIN}/${_n}}" \
  ; do
    [[ -n "${_so}" && -f "${_so}" ]] || continue
    # shellcheck disable=SC2229
    enable -f "${_so}" "${__ARGSH_BUILTINS[@]}" 2>/dev/null || continue
    return 0
  done
  # Search colon-separated path variables: LD_LIBRARY_PATH, BASH_LOADABLES_PATH
  for _d in "${LD_LIBRARY_PATH:-}" "${BASH_LOADABLES_PATH:-}"; do
    [[ -n "${_d}" ]] || continue
    local IFS=:
    for _so in ${_d}; do
      [[ -n "${_so}" && -f "${_so}/${_n}" ]] || continue
      # shellcheck disable=SC2229
      enable -f "${_so}/${_n}" "${__ARGSH_BUILTINS[@]}" 2>/dev/null || continue
      return 0
    done
  done
  return 1
}
# ARGSH_BUILTIN: 0 = pure bash, 1 = builtins loaded.
# Pre-set to 0 to skip builtin loading (pure bash mode).
# Pre-set to 1 by argsh-so (builtins already loaded via appended binary).
# Left unset: auto-detect by trying to load the .so.
# obfus ignore variable
if [[ -z "${ARGSH_BUILTIN+x}" ]]; then
  # Not set — auto-detect
  declare -gi ARGSH_BUILTIN=0
  if __argsh_try_builtin; then
    ARGSH_BUILTIN=1
  fi
else
  declare -gi ARGSH_BUILTIN="${ARGSH_BUILTIN}"
fi
if (( ARGSH_BUILTIN )); then
  ARGSH_BUILTIN=1
  unset -f import 2>/dev/null || true
  # Rail guard: stale .so without import symbol → /usr/bin/import (hangs).
  # Restore the bash function if the builtin didn't actually load.
  # shellcheck disable=SC1090
  # shellcheck disable=SC2218
  [[ "$(type -t import 2>/dev/null)" == "builtin" ]] || import() { declare -A _i; (( ${_i[${1}]:-} )) || { _i[${1}]=1; . "${BASH_SOURCE[0]%/*}/${1}.sh"; } }
fi

# Import remaining libraries (lines starting with `import` are stripped by obfus)
import string
import fmt
import is
import to
import error
import array

# When native builtins are loaded, all functions below are provided by the .so.
# Remove function versions of is::/to:: so builtin versions take precedence.
# shellcheck disable=SC2317
if (( ARGSH_BUILTIN )); then
  unset -f is::array is::uninitialized is::set is::tty args::field_name \
          to::int to::float to::boolean to::file to::string 2>/dev/null || true
fi

# Deferred help — called via "${usage[@]}" so callers can run setup code
# (env vars, defaults, etc.) between :usage and "${usage[@]}".
# Reads `args` from caller scope (dynamic scoping) for flags/defaults.
# When builtins are loaded, :usage::help is provided by the .so.
# @arg $1 string Title
# @arg $2+ string Original usage pairs
# @internal
if ! (( ARGSH_BUILTIN )); then
:usage::help() {
  local title="${1}"; shift
  local -a usage=("${@}")
  :usage::text "${title}"
  exit 0
}
fi

# When builtins are loaded, :usage/:args are provided by the .so.
# Skip the pure-bash function definitions below.
if ! (( ARGSH_BUILTIN )); then

# @description Print usage information and dispatch to subcommands.
#
# Commands are defined as pairs in the `usage` array:
#   'name|alias'             -> auto-resolved via namespace fallback
#   'name|alias:-func::name' -> explicit function mapping
#
# Namespace resolution (when no ":-" mapping is given):
#   1) <caller>::<cmd>       -- full caller prefix (e.g. main::status::foo)
#   2) <last_segment>::<cmd> -- last :: segment of caller (e.g. status::foo)
#   3) argsh::<cmd>          -- framework namespace
#   4) <cmd>                 -- bare function name
#   If none match, an error is raised.
#
# When an explicit ":-" mapping is given, the function must exist exactly.
#
# @arg $1 string The title of the usage
# @arg $@ array User arguments
# @set usage array Usage information for the command
# @exitcode 0 If user arguments are correct
# @exitcode 2 If user arguments are incorrect
# @example
#   main() {
#     local -a usage=(
#       'up|u'              "Start cluster"     # resolves to main::up
#       'down:-other::down' "Stop cluster"      # resolves to other::down
#     )
#     :usage "Title" "${@}"
#     "${usage[@]}"
#   }
#   main::up() { echo "up"; }
# Suggest closest command from usage array (Levenshtein distance ≤ 2).
# @arg $1 string User input
# @arg $2+ string Usage array entries (pairs: name desc name desc ...)
# @stdout Suggested command name, or empty
# @internal
:usage::suggest() {
  local input="${1}"; shift
  local -a entries=("${@}")
  local best="" best_dist=999

  local i alias_str a dist
  local -a _sug_aliases=()
  for (( i=0; i < ${#entries[@]}; i+=2 )); do
    alias_str="${entries[i]/:*}"
    alias_str="${alias_str/@*/}"
    alias_str="${alias_str#\#}"
    IFS='|' read -ra _sug_aliases <<< "${alias_str}"
    for a in "${_sug_aliases[@]}"; do
      dist="$(:usage::levenshtein "${input}" "${a}")"
      if (( dist < best_dist )); then
        best_dist="${dist}"
        best="${a}"
      fi
    done
  done

  # Threshold: distance ≤ 2 AND ≤ 40% of the longer string
  if (( best_dist > 0 && best_dist <= 2 )); then
    local max_len=${#input}
    (( ${#best} > max_len )) && max_len=${#best}
    if (( best_dist * 100 <= max_len * 40 )); then
      echo "${best}"
    fi
  fi
}

# Levenshtein edit distance between two strings.
# @arg $1 string First string
# @arg $2 string Second string
# @stdout The edit distance
# @internal
:usage::levenshtein() {
  local a="${1}" b="${2}"
  local a_len=${#a} b_len=${#b}

  if (( a_len == 0 )); then echo "${b_len}"; return; fi
  if (( b_len == 0 )); then echo "${a_len}"; return; fi

  # Single-row DP
  local -a prev
  local j
  for (( j=0; j <= b_len; j++ )); do prev[j]="${j}"; done

  local i corner cost new_val
  for (( i=1; i <= a_len; i++ )); do
    corner="${prev[0]}"
    prev[0]="${i}"
    for (( j=1; j <= b_len; j++ )); do
      if [[ "${a:i-1:1}" == "${b:j-1:1}" ]]; then
        cost=0
      else
        cost=1
      fi
      new_val=$(( corner + cost ))
      (( prev[j] + 1 < new_val )) && new_val=$(( prev[j] + 1 ))
      (( prev[j-1] + 1 < new_val )) && new_val=$(( prev[j-1] + 1 ))
      corner="${prev[j]}"
      prev[j]="${new_val}"
    done
  done
  echo "${prev[b_len]}"
}

:usage() {
  local title="${1}"; shift
  declare -p usage &>/dev/null || local -a usage=()
  declare -p args &>/dev/null || local -a args=()
  :args::_dedup_inherited
  [[ $(( ${#usage[@]} % 2 )) -eq 0 ]] ||
    :args::_error "usage must be an associative array"

  if [[ -z ${1:-} || ${1} == "-h" || ${1} == "--help" ]]; then
    usage=(":usage::help" "${title}" "${usage[@]}")
    return 0
  fi
  if ! (( ${#COMMANDNAME[@]} )) && [[ ${1:-} == "--argsh" ]]; then
    echo "https://arg.sh ${ARGSH_COMMIT_SHA:-} ${ARGSH_VERSION:-}"
    exit 0
  fi

  local -A match=()
  local -a cli=("${@}")
  # cmd starts empty: with flags only and no command, the lookup below
  # reads it, and set -u stops the script on an unset variable.
  local cmd="" field=""
  
  while (( ${#cli[@]} )); do
    # command
    if [[ ${cli[0]:0:1} != "-" ]]; then
      [[ -z "${cmd:-}" ]] || break
      cmd="${cli[0]}"
      cli=("${cli[@]:1}")
      continue
    fi

    :args::parse_flag || break
    match["${field}"]=1
  done
  :args::check_required_flags

  local func
  for (( i=0; i < ${#usage[@]}; i+=2 )); do
    local _entry_cmd="${usage[i]/:*}"
    _entry_cmd="${_entry_cmd/@*/}"
    IFS='|' read -ra _aliases <<< "${_entry_cmd}"
    for alias in "${_aliases[@]}"; do
      alias="${alias#\#}"
      [[ "${cmd}" == "${alias}" ]] || continue
      field="${usage[i]#\#}"

      func="${usage[i]/*:-}"
      func="${func#\#}"
      [[ "${func}" == "${usage[i]}" ]] || break 2
      
      func="${func/|*}"
      func="${func/@*/}"
      break 2
    done
  done

  if [[ -z "${func:-}" ]]; then
    if [[ -z "${cmd:-}" ]]; then
      # No command given (e.g. flags only, or flags + --help) → defer to help
      usage=(":usage::help" "${title}" "${usage[@]}")
      return 0
    fi
    local _sug
    _sug="$(:usage::suggest "${cmd}" "${usage[@]}")"
    if [[ -n "${_sug}" ]]; then
      :args::error_usage "Invalid command: ${cmd}. Did you mean '${_sug}'?"
    else
      :args::error_usage "Invalid command: ${cmd}"
    fi
  fi

  # Enforce function-only execution and apply namespace fallbacks.
  # When an explicit mapping is given via ":-", func is already fully qualified.
  # Otherwise (no ":-"), resolution order:
  # 1) <caller>::${func} where <caller> is the function that invoked :usage
  # 2) <last_segment>::${func} where <last_segment> is the part after the last :: in <caller>
  # 3) argsh::${func}
  # 4) ${func} as bare function name
  # else -> error
  local explicit=0
  [[ "${field}" != *":-"* ]] || explicit=1

  if (( explicit )); then
    declare -F -- "${func}" >/dev/null 2>&1 || {
      local _sug
      _sug="$(:usage::suggest "${cmd}" "${usage[@]}")"
      if [[ -n "${_sug}" ]]; then
        :args::error_usage "Invalid command: ${cmd}. Did you mean '${_sug}'?"
      else
        :args::error_usage "Invalid command: ${cmd}"
      fi
    }
  else
    local caller="${FUNCNAME[1]:-}"
    if [[ -n "${caller}" ]] && declare -F -- "${caller}::${func}" >/dev/null 2>&1; then
      func="${caller}::${func}"
    elif [[ "${caller}" == *"::"* ]] && declare -F -- "${caller##*::}::${func}" >/dev/null 2>&1; then
      func="${caller##*::}::${func}"
    elif declare -F -- "argsh::${func}" >/dev/null 2>&1; then
      func="argsh::${func}"
    elif declare -F -- "${func}" >/dev/null 2>&1; then
      :
    else
      local _sug
      _sug="$(:usage::suggest "${cmd}" "${usage[@]}")"
      if [[ -n "${_sug}" ]]; then
        :args::error_usage "Invalid command: ${cmd}. Did you mean '${_sug}'?"
      else
        :args::error_usage "Invalid command: ${cmd}"
      fi
    fi
  fi

  # obfus ignore variable
  local _cmd_name="${field/[|:]*}"
  COMMANDNAME+=("${_cmd_name/@*/}")

  # Process trace: record command dispatch.
  ! declare -F __argsh_trace_usage &>/dev/null || __argsh_trace_usage "${func}" "${cmd}"

  # obfus ignore variable
  usage=("${func}" "${cli[@]}")
}

# @description Print usage information
# @arg $1 string The title of the usage
# @set usage array Usage information for the command
# @internal
:usage::text() {
  local title="${1:-}"
  string::indent "${title}"
  echo
  echo "Usage: ${COMMANDNAME[*]} <command> [args]"
  [[ ${usage[0]:-} == '-' ]] ||
    echo -e "\nAvailable Commands:"
  for (( i=0; i < ${#usage[@]}; i+=2 )); do
    [[ "${usage[i]:0:1}" != "#" ]] || continue
    [[ "${usage[i]}" != "-" ]] || {
      echo
      echo "${usage[i+1]}"
      continue
    }
    local _disp_name="${usage[i]/[:|]*}"
    printf "  %-${ARGSH_FIELD_WIDTH}s %s\n" "${_disp_name/@*/}" "${usage[i+1]}"
  done
  :args::text_flags
  echo
  echo "Use \"${COMMANDNAME[*]} <command> --help\" for more information about a command."
}

# @brief
#   Parse command line arguments.
# @description
#   This function will parse the command line arguments and set the variables
#   for the user to use. It will also print the usage information if the user
#   passes the `-h` or `--help` flag.
# @arg $1 string The title of the usage
# @arg $@ array User arguments
# @set args array [get] The arguments to parse
# @exitcode 0 If user arguments are correct
# @exitcode 2 If user arguments are incorrect
# @example
#   local arg flag flag1 flag2 flag3 flag4 flag5 flag6="default"
#   local -a args
#   args=(
#     'arg'             "positional argument"       # required
#     'flag|'           "flag with value"
#     'flag1|f'         "flag with value and short"
#     'flag2|l:+'       "flag without value"
#     'flag3|a:!'       "required flag"             # required
#     'flag4|b:~float'  "flag with type"
#     'flag5|c:~int!'   "required flag with type"   # required
#     'flag6|d'         "flag with default"
#   )
#   :args "Title" "${@}"
#
#  echo "arg: ${arg}"
#  echo "flags: ${flag} ${flag1} ${flag2} ${flag3} ${flag4} ${flag5} ${flag6}"

# @description Dedup args array: strip trailing empty strings and resolve :^ inherited fields.
# Last non-:^ entry wins for each field name; if all are :^, last one wins.
# Modifies the `args` array in the caller's scope.
# @internal
:args::_dedup_inherited() {
  # Strip trailing empty strings only if they make the count odd
  # (from "${args[@]:-}" expansion when no parent args exist)
  while (( ${#args[@]} % 2 )) && (( ${#args[@]} )) && [[ -z "${args[-1]}" ]]; do
    unset 'args[-1]'
  done
  # Leave malformed odd-length arrays untouched for the existing validation/error path
  (( ${#args[@]} % 2 == 0 )) || return 0
  (( ${#args[@]} > 2 )) || return 0

  local -A _seen=() _non_inherited=()
  local _name _i

  # First pass: find which field names have non-:^ entries
  for (( _i=0; _i < ${#args[@]}; _i+=2 )); do
    [[ "${args[_i]}" != "-" && -n "${args[_i]}" ]] || continue
    _name="$(args::field_name "${args[_i]}")"
    [[ -n "${_name}" ]] || continue
    _seen["${_name}"]=1
    [[ "${args[_i]}" == *":^"* ]] || _non_inherited["${_name}"]=1
  done

  # Second pass (reverse): append kept entries, then reverse for O(n)
  local -A _kept=()
  local -a _rev=()
  for (( _i=${#args[@]}-2; _i >= 0; _i-=2 )); do
    [[ "${args[_i]}" != "-" && -n "${args[_i]}" ]] || {
      _rev+=("${args[_i+1]}" "${args[_i]}")
      continue
    }
    _name="$(args::field_name "${args[_i]}")"
    [[ -n "${_name}" ]] || { _rev+=("${args[_i+1]}" "${args[_i]}"); continue; }

    # Already kept one for this field name?
    [[ -z "${_kept[${_name}]:-}" ]] || continue

    # If non-:^ entries exist for this name, skip :^ entries
    [[ -z "${_non_inherited[${_name}]:-}" || "${args[_i]}" != *":^"* ]] || continue

    _kept["${_name}"]=1
    _rev+=("${args[_i+1]}" "${args[_i]}")
  done

  # Reverse pairs back to original order
  local -a _result=()
  for (( _i=${#_rev[@]}-1; _i >= 0; _i-=2 )); do
    _result+=("${_rev[_i]}" "${_rev[_i-1]}")
  done
  args=("${_result[@]}")
}

:args() {
  local title="${1}"; shift
  declare -p args &>/dev/null || local -a args=()
  :args::_dedup_inherited
  [[ $(( ${#args[@]} % 2 )) -eq 0 ]] ||
    :args::_error "args must be an associative array"

  if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then
    :args::text
    exit 0
  fi

  local first=0 field="" i positional_index=1 _no_more_flags=0
  local -A match=()
  local -a cli=("${@}")

  while (( ${#cli[@]} )); do
    # `--` ends flag parsing (GNU convention) — everything after is positional
    if (( ! _no_more_flags )) && [[ ${cli[0]} == "--" ]]; then
      _no_more_flags=1
      cli=("${cli[@]:1}")
      continue
    fi

    # positional — a bare `-` is a positional by POSIX convention (the stdin
    # placeholder, consumed by the `stdin` field type), not a flag
    if (( _no_more_flags )) || [[ ${cli[0]:0:1} != "-" || ${cli[0]} == "-" ]]; then
      local _pos_name _pos_value
      i="$(:args::field_positional "${positional_index}")" ||
        :args::error_usage "too many arguments: ${cli[0]}"

      field="${args[i]}"
      _pos_name="$(args::field_name "${field}")"
      _pos_value="$(:args::field_value "${cli[0]}")" || exit "${?}"

      # shellcheck disable=SC2155
      local -n ref="${_pos_name}"
      if is::array "${_pos_name}"; then
        (( first )) || {
          ref=()
          first=1
        }
        ref+=("${_pos_value}")
      else
        # shellcheck disable=SC2178
        ref="${_pos_value}"
      fi
      cli=("${cli[@]:1}")
      (( ++positional_index ))
      continue
    fi

    # Handle -h/--help at any position (but only as a standalone flag,
    # not when consumed as a value by a preceding flag)
    if [[ "${cli[0]}" == "-h" || "${cli[0]}" == "--help" ]]; then
      :args::text
      exit 0
    fi

    :args::parse_flag ||
      :args::error_usage "unknown flag: ${cli[0]}"
    match["${field}"]=1
  done
  
  if i="$(:args::field_positional "${positional_index}")"; then
    field="$(args::field_name "${args[i]}")"
    if is::uninitialized "${field}" && ! is::array "${field}"; then
      :args::error_usage "missing required argument: ${field}"
    fi
  fi

  :args::check_required_flags
  [[ ${#cli[@]} -eq 0 ]] ||
    :args::error_usage "too many arguments: ${cli[*]}"

  # Process trace: record variable state after parsing.
  # This is the last command of :args, so it sets the return status. Without
  # trace.sh (for example, args.sh sourced directly), it must return 0.
  ! declare -F __argsh_trace_args &>/dev/null || __argsh_trace_args "${title}"
}

# @description
#   Print arguments usage information
# @set title string [get] The title of the usage
# @set positional array The positional arguments
# @set flags array The flags
# @internal
:args::text() {
  declare -p args &>/dev/null || return 0
  local -a positional=() params=()
  :args::positional

  string::indent "${title}"
  echo
  echo "Usage:"
  echo "  ${COMMANDNAME[*]} ${params[*]}"

  (( ${#positional[@]} == 0 )) || {
    echo
    echo "Arguments:"
    for i in "${positional[@]}"; do
      [[ ${args[i]} != "-" ]] || continue
      desc="$(
        printf "   %-${ARGSH_FIELD_WIDTH}s%s" " " "${args[i+1]}" | fmt::tty
      )"
      printf "   %-${ARGSH_FIELD_WIDTH}s%s\n" \
        "$(:args::fieldf "${args[i]}")" \
        "$(string::trim-left "${desc}")"
    done
  }
  :args::text_flags
  echo
}

:args::text_flags() {
  # we make a copy here as we add --help to the flags
  # obfus ignore variable
  local -a args=("${args[@]}")
  local -a flags=()
  array::contains 'help|h:+' "${args[@]}" || args+=('help|h:+' "Show this help message")
  :args::flags
  (( ${#flags[@]} )) || return 0

  [[ "${args[${flags[0]}]}" == "-" ]] ||
    echo -e "\nOptions:"
  for i in "${flags[@]}"; do
    [[ "${args[i]:0:1}" != "#" && "${args[i]}" != *":#"* ]] || continue
    [[ "${args[i]}" != "-" ]] || {
      echo
      echo "${args[i+1]}"
      continue
    }

    :args::fieldf "${args[i]}"
    {
      echo -n "           "
      echo -e "${args[i+1]}\n"
    } | fmt::tty
  done
}

# @description
#   Set the flags
# @set args array [get] The arguments to parse
# @set flags array The flags
# @internal
:args::flags() {
  declare -p args &>/dev/null || local -a args
  declare -p flags &>/dev/null || local -a flags

  for (( i=0; i < "${#args[@]}"; i+=2 )); do
    if [[ ${args[i]} == *"|"* || ${args[i]} == '-' ]]; then
      flags+=("${i}")
    fi
  done
}

# @description
#   Set the positional arguments
# @set args array [get] The arguments to parse
# @set positional array The positional arguments
# @set params array The parameters
# @internal
:args::positional() {
  declare -p args &>/dev/null || local -a args
  declare -p positional &>/dev/null || local -a positional
  declare -p params &>/dev/null || local -a params
  local ref

  for (( i=0; i < "${#args[@]}"; i+=2 )); do
    [[ ${args[i]} != *"|"* && ${args[i]} != '-' ]] || continue
    ref="$(args::field_name "${args[i]}")"
    
    positional+=("${i}")
    if is::array "${ref}"; then
      params+=("...${ref}")
      continue
    fi
    if ! is::uninitialized "${ref}"; then
      params+=("[${ref}]")
      continue
    fi
    params+=("<${ref}>")
  done
}

:args::parse_flag() {
  declare -p cli field &>/dev/null || return 1
  local flag="${cli[0]/=*}"
  # -- long flag
  if [[ ${flag:0:2} == "--" ]]; then
    field="$(:args::field_lookup "${flag:2}")" || return "${?}"
  # - short flag
  elif [[ ${flag:0:1} == "-" ]]; then
    flag="${flag:0:2}"
    field="$(:args::field_lookup "${flag:1}")" || return "${?}"
  fi

  :args::field_set_flag "${field}"
}

# @description
#   Check for required flags
#   Set boolean flags to false if not set
# @set match array [get] The matched flags
# @set args array [get] The arguments to parse
# @internal
:args::check_required_flags() {
  declare -p match args &>/dev/null || return 1
  local field
  local -a attrs

  for (( i=0; i < ${#args[@]}; i+=2 )); do
    field="${args[i]}"
    :args::field_attrs "${field}"

    # set boolean to false if not set
    if (( attrs[2] )) && ! (( attrs[4] )); then
      local -n ref="${attrs[0]}"
      ref=0
    fi

    # is it required? was it matched?
    # skip positionals (no '|' means no flag aliases) — they are validated
    # by position, not by flag lookup
    if (( attrs[6] )) && [[ ${args[i]} == *"|"* ]] && [[ -z ${match[${args[i]}]:-} ]]; then
      :args::error_usage "missing required flag: ${args[i]/|*}"
    fi
  done
}

# @description
#   Set the flag value
# @arg $1 string The field to set
# @set cli array [get] The command line arguments
# @set flag string The flag value (cli)
# @internal
# shellcheck disable=SC2034
:args::field_set_flag() {
  local field="${1}"
  declare -p cli flag &>/dev/null || return 1

  local -a attrs
  :args::field_attrs "${field}"

  local -n ref="${attrs[0]}"
  local set_value cli_value

  # is it no-value?
  if (( attrs[2] )); then
    set_value=1

    if [[ ${flag:0:2} == "--" ]]; then
      cli=("${cli[@]:1}")
    else
      cli[0]="-${cli[0]:2}"
      [[ ${cli[0]} != "-" ]] || cli=("${cli[@]:1}")
    fi
  fi

  # is it a type?
  [[ -n ${set_value:-} ]] || {
    cli_value="${cli[0]/${flag}}"
    if [[ ${cli_value} == "" ]]; then
      (( ${#cli[@]} > 1 )) ||
        :args::error "missing value for flag: ${attrs[0]}"

      set_value="${cli[1]}"
      cli=("${cli[@]:1}")
    else
      [[ "${cli_value:0:1}" != "=" ]] ||
        cli_value="${cli_value:1}"
      set_value="${cli_value}"
    fi
    set_value="$(:args::field_value "${set_value}")" || exit "${?}"
    cli=("${cli[@]:1}")
  }

  if (( attrs[5] )); then
    ref+=("${set_value}")
  else
    # shellcheck disable=SC2178
    ref="${set_value}"
  fi
}

# @description
#   Transform the value to the correct type
# @arg $1 string The value to transform
# @set field string [get] The field to transform
# @set attrs array [get] The field attributes
# @stdout The transformed value
# @exitcode 0 If the value is transformed
# @exitcode 1 If the type is unknown
# @internal
:args::field_value() {
  local value="${1}"
  declare -p field &>/dev/null || return 1
  declare -p attrs &>/dev/null || {
    local -a attrs
    :args::field_attrs "${field}"
  }
  declare -f "to::${attrs[3]}" &>/dev/null ||
    :args::_error "unknown type: ${attrs[3]}"

  "to::${attrs[3]}" "${value}" "${attrs[0]}" ||
    :args::error_usage "invalid type (${attrs[3]}): ${value}"
}

# @description
#   Lookup a field in the args array
# @arg $1 string The field to lookup
# @arg $2 int The start index
# @set args array [get] The arguments to parse
# @stdout The field value
# @exitcode 0 If the field is found
# @exitcode 1 If the field is not found
# @internal
:args::field_lookup() {
  local field="${1}"
  declare -p args &>/dev/null || return 1

  for (( i=0; i < ${#args[@]}; i+=2 )); do
    if [[ ${args[i]} =~ (^${field}\||\|${field}:|\|${field}$) ]]; then
      echo "${args[i]}"
      return 0
    fi
  done
  return 1
}

# @description
#   Lookup nth positional field.
#   If a field is an array, it will end and return the index.
# @arg $1 int The position
# @set args array [get] The arguments to parse
# @stdout The field position
# @exitcode 0 If the field is found
# @exitcode 1 If the field is not found
# @internal
:args::field_positional() {
  local position="${1:-1}"
  declare -p args &>/dev/null || return 1

  for (( i=0; i < ${#args[@]}; i+=2 )); do
    if [[ ${args[i]} != *"|"* && ${args[i]} != '-' ]]; then
      if is::array "$(args::field_name "${args[i]}")" || (( --position == 0 )); then
        echo "${i}"
        return 0
      fi
    fi
  done 
  return 1
}

# @description
#   Get the field variable reference name
# @arg $1 string The field to parse
# @stdout The field variable reference name
# @internal
args::field_name() {
  local field="${1}"
  local asref="${2:-1}"
  field="${field/[|:]*}"
  field="${field#\#}"
  if (( asref )); then
    field="${field//-/_}"
  fi
  echo "${field}"
}

# @description
#   Get/Parse the attributes of a field
# @arg $1 string The field to parse
# @set attrs array [get] The field attributes
# @internal
:args::field_attrs() {
  local field="${1}"
  declare -p attrs &>/dev/null || local -a attrs
  attrs=(
    ""  # 0 name
    ""  # 1 short
    0   # 2 boolean
    ""  # 3 type
    0   # 4 has value
    0   # 5 multiple
    0   # 6 required
    0   # 7 hidden
    ""  # 8 display name
  )

  local seps="+~!^:#@"
  local mods="${field#*[:]}"
  [ "${mods}" != "${field}" ] || mods=""
  # set name
  attrs[0]="$(args::field_name "${field}")"
  # display name
  attrs[8]="$(args::field_name "${field}" 0)"
  # hidden
  [[ ${attrs[0]:0:1} != "#" ]] || {
    attrs[7]=1
  }
  # shellcheck disable=SC2178
  local -n ref="${attrs[0]}"
  local -a flags
  IFS='|' read -ra flags <<< "${field/[:]*}"
  [[ ${#flags[@]} -eq 1 ]] || {
    attrs[1]="${flags[1]}"
  }
  # multiple
  if is::array "${attrs[0]}"; then
    attrs[5]=1
    ! is::uninitialized "${attrs[0]}" ||
      ref=()

    # default
    ! (( ${#ref[@]} )) || 
      attrs[4]=1
  elif ! is::uninitialized "${attrs[0]}"; then
      attrs[4]=1
  fi
  
  # loop through modifiers
  while (( ${#mods} > 0 )); do
    # is boolean - no value
    if [[ ${mods:0:1} == "+" ]]; then
      [[ -z ${attrs[3]} ]] ||
        :args::_error "cannot have multiple types: ${attrs[3]} and boolean"

      attrs[2]=1
      mods="${mods:1}"
      continue
    fi
    # type
    if [[ ${mods:0:1} == "~" ]]; then
      ! (( attrs[2] )) ||
        :args::_error "already flagged as boolean"

      mods="${mods:1}"
      attrs[3]="${mods/[$seps]*}"
      mods="${mods:${#attrs[3]}}"
      continue
    fi
    # required
    if [[ ${mods:0:1} == "!" ]]; then
      ! (( attrs[6] )) ||
        :args::_error "field already flagged as required"

      attrs[6]=1
      mods="${mods:1}"
      continue
    fi
    # inherited (yields to non-:^ duplicates)
    if [[ ${mods:0:1} == "^" ]]; then
      mods="${mods:1}"
      continue
    fi
    # hidden modifier (via :# syntax, in addition to # prefix)
    if [[ ${mods:0:1} == "#" ]]; then
      attrs[7]=1
      mods="${mods:1}"
      continue
    fi
    # not for agents (:@): only the MCP server of the builtin reads it. The
    # bash path has no MCP server, so the modifier has no effect here.
    if [[ ${mods:0:1} == "@" ]]; then
      mods="${mods:1}"
      continue
    fi
    # : separator between chained modifiers (e.g. :^:~int:!)
    if [[ ${mods:0:1} == ":" ]]; then
      mods="${mods:1}"
      continue
    fi
    echo ":args error: unknown modifier: ${mods:0:1}" >&2
    exit 2
  done
  if [[ -z ${attrs[3]} && ${attrs[2]} -eq 0 ]]; then 
    attrs[3]="string"
  fi
}

# @description
#   Print the field formated
# @arg $1 string The field to format
# @set attrs array [get] The field attributes
# @stdout The field formated
# @internal
:args::fieldf() {
  local field="${1}"
  declare -p attrs &>/dev/null || {
    local -a attrs
    :args::field_attrs "${field}"
  }

  [[ ${field} == *"|"* ]] || {
    echo "${attrs[8]} ${attrs[3]}"
    return 0
  }

  # shellcheck disable=SC2178
  local -n ref="${attrs[0]}"

  format="   "
  # required
  ! (( attrs[6] )) ||
    format=" ! "

  if [[ -n ${attrs[1]} ]]; then
    format+="-${attrs[1]}, --${attrs[8]}"
  else
    format+="    --${attrs[8]}"
  fi
  
  format+=" "
  # multiple
  ! (( attrs[5] )) ||
    format+="..."
  # type
  format+="${attrs[3]}"
  # default value
  if (( attrs[4] )) && ! (( attrs[2] )); then
    format+=" (default: ${ref[*]})"
  fi
  
  echo "${format}"
}

fi # ! ARGSH_BUILTIN
