#!/usr/bin/env bats
# shellcheck disable=SC1091 disable=SC2154 disable=SC2317 disable=SC2329 disable=SC2034 disable=SC2030 disable=SC2031 disable=SC2314
# shellcheck shell=bats
#
# Tests for argsh::builtin, argsh::status, argsh::main dispatcher,
# and subcommand handlers (test/lint/minify/coverage/docs).

load ../test/helper

# Each test gets its own data dir, so a --global test installs into the
# test's temp dir and not into the global lib dir of the user. main.sh reads
# XDG_DATA_HOME once, when it loads, so this block must come before
# load_source. bats sets BATS_TEST_TMPDIR before it sources this file for a
# test.
if [[ -n "${BATS_TEST_TMPDIR:-}" ]]; then
  export XDG_DATA_HOME="${BATS_TEST_TMPDIR}/data"
fi

ARGSH_SOURCE=argsh
load_source

# Ensure ARGSH_BUILTIN is defined for tests (default: not loaded)
declare -gi ARGSH_BUILTIN="${ARGSH_BUILTIN:-0}"

# Guard for writes through $HOME, for the tests of this file only.
# setup_file gives these tests a new, empty HOME, and removes XDG_DATA_HOME,
# so that the fallback data dir is in that HOME too. teardown_file fails
# when an entry is in that HOME after the tests. The guard does not see a
# write to an absolute path, or to a home dir that comes from the passwd
# database (for example ~user). It never reads the HOME of the user.
setup_file() {
  export ARGSH_TEST_HOME="${BATS_FILE_TMPDIR}/home"
  mkdir "${ARGSH_TEST_HOME}"
  export HOME="${ARGSH_TEST_HOME}"
  unset XDG_DATA_HOME
}

teardown_file() {
  [[ -d "${ARGSH_TEST_HOME:-}" ]] || {
    echo "the HOME of the tests is missing: ${ARGSH_TEST_HOME:-}" >&2
    return 1
  }
  local -a _entries
  shopt -s nullglob dotglob
  _entries=("${ARGSH_TEST_HOME}"/*)
  shopt -u nullglob dotglob
  (( ${#_entries[@]} == 0 )) || {
    echo "a test wrote under HOME: ${_entries[*]#"${ARGSH_TEST_HOME}/"}" >&2
    return 1
  }
}

# ---------------------------------------------------------------------------
# argsh::builtin (no args) — shows status
# ---------------------------------------------------------------------------
@test "argsh::builtin: no args shows status" {
  ARGSH_BUILTIN=0 argsh::builtin >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  is_empty stderr
  contains "argsh builtin:" stdout
  contains "platform:" stdout
  contains "loaded:" stdout
  contains "Usage:" stdout
}

# ---------------------------------------------------------------------------
# argsh::builtin status — same output as no args
# ---------------------------------------------------------------------------
@test "argsh::builtin status: shows status" {
  ARGSH_BUILTIN=0 argsh::builtin status >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  is_empty stderr
  contains "argsh builtin:" stdout
  contains "platform:" stdout
  contains "loaded:" stdout
}

# ---------------------------------------------------------------------------
# argsh::builtin unknowncmd — returns error
# ---------------------------------------------------------------------------
@test "argsh::builtin: unknown subcommand returns error" {
  argsh::builtin unknowncmd >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 1
  is_empty stdout
  contains "unknown builtin subcommand: unknowncmd" stderr
  contains "Usage:" stderr
}

# ---------------------------------------------------------------------------
# argsh::builtins (plural alias) — delegates to singular
# ---------------------------------------------------------------------------
@test "argsh::builtins: plural alias delegates to argsh::builtin" {
  ARGSH_BUILTIN=0 argsh::builtins >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  is_empty stderr
  contains "argsh builtin:" stdout
}

# ---------------------------------------------------------------------------
# argsh::status — shows version, builtin section, shell section, features
# ---------------------------------------------------------------------------
@test "argsh::status: shows all sections" {
  ARGSH_BUILTIN=0 argsh::status >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  is_empty stderr
  contains "argsh " stdout
  contains "Builtin" stdout
  contains "status:" stdout
  contains "Shell:" stdout
  contains "bash:" stdout
  contains "Features:" stdout
}

# ---------------------------------------------------------------------------
# argsh::status with ARGSH_BUILTIN=1 shows "available"
# ---------------------------------------------------------------------------
@test "argsh::status: ARGSH_BUILTIN=1 shows available features" {
  ARGSH_BUILTIN=1 argsh::status >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  is_empty stderr
  contains "loaded" stdout
  contains "available \\(builtin\\)" stdout
}

# ---------------------------------------------------------------------------
# argsh::status with ARGSH_BUILTIN=0 shows "requires builtin"
# ---------------------------------------------------------------------------
@test "argsh::status: ARGSH_BUILTIN=0 shows requires builtin" {
  ARGSH_BUILTIN=0 argsh::status >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  is_empty stderr
  contains "not loaded" stdout
  contains "requires builtin" stdout
}

# ---------------------------------------------------------------------------
# argsh::main — registers all subcommands and shows them in help
# ---------------------------------------------------------------------------
@test "argsh::main --help lists all subcommands" {
  (argsh::main --help) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "minify" stdout
  contains "lint" stdout
  contains "test" stdout
  contains "coverage" stdout
  contains "docs" stdout
  contains "add" stdout
  contains "remove" stdout
  contains "list" stdout
  contains "install" stdout
  contains "update" stdout
  contains "publish" stdout
  contains "builtin" stdout
  contains "status" stdout
}

@test "argsh::main unknown command suggests closest match" {
  (argsh::main tests) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  # :usage suggests the closest known command
  contains "test" stderr
}

# ---------------------------------------------------------------------------
# argsh::shebang dispatch tests
# ---------------------------------------------------------------------------
@test "shebang: no args shows help" {
  argsh::shebang >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "minify" stdout
  contains "test" stdout
}

@test "shebang: --help shows help" {
  argsh::shebang --help >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "builtin" stdout
  contains "status" stdout
  contains "test" stdout
}

@test "shebang: -h shows help" {
  argsh::shebang -h >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "minify" stdout
}

@test "shebang: builtin command dispatches" {
  ARGSH_BUILTIN=0 argsh::shebang builtin >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "argsh builtin:" stdout
}

@test "shebang: status command dispatches" {
  ARGSH_BUILTIN=0 argsh::shebang status >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "Shell:" stdout
  contains "Features:" stdout
}

# -----------------------------------------------------------------------------
# Discovery tests

@test "status: discovers bats files" {
  ARGSH_BUILTIN=0 argsh::shebang status >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "\.bats file" stdout
}

@test "status: PATH_TESTS adds custom directory" {
  local _tmp
  _tmp="$(mktemp -d)"
  touch "${_tmp}/custom.bats"
  (
    PATH_TESTS="${_tmp}" ARGSH_BUILTIN=0 argsh::shebang status
  ) >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  contains "custom.bats" stdout
}

@test "status: deduplicates overlapping dirs" {
  (
    # PATH_BASE/libraries is already in defaults, adding it via PATH_TESTS shouldn't double-count
    export PATH_TESTS="${PATH_BASE:-${BATS_TEST_DIRNAME}/..}/libraries"
    ARGSH_BUILTIN=0 argsh::status
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "\.bats file" stdout
  # Count .bats occurrences — each file should appear only once
  local _count
  _count=$(command grep -c "\.bats$" "${stdout}" || echo 0)
  # libraries has 4 .bats files, shouldn't be doubled
  assert "${_count}" -le 6
}

@test "status: discovers coverage.json" {
  ARGSH_BUILTIN=0 argsh::shebang status >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "coverage.json" stdout
}

@test "shebang: --version shows version" {
  ARGSH_VERSION="test-ver" argsh::shebang --version >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "test-ver" stdout
}

@test "shebang: --version derives from git when ARGSH_VERSION unset" {
  # Unset ARGSH_VERSION so the git-describe fallback triggers
  (
    unset ARGSH_VERSION
    # Re-source main.sh to trigger the fallback logic
    source "${BATS_TEST_DIRNAME}/main.sh"
    argsh::shebang --version
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  # Must not say "unknown" — git describe should have produced a tag/hash
  ! command grep -q "unknown" "${stdout}"
  contains "argsh " stdout
}

@test "argsh::status outputs version from git when ARGSH_VERSION unset" {
  (
    unset ARGSH_VERSION
    source "${BATS_TEST_DIRNAME}/main.sh"
    ARGSH_BUILTIN=0 argsh::status
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  ! command grep -q "argsh unknown" "${stdout}"
  contains "argsh " stdout
}

# ---------------------------------------------------------------------------
# Subcommand handler tests — verify dispatch reaches the handler and that
# discover_files is available (regression: https://... was
# "argsh::discover_files: command not found" from docker-entrypoint.sh)
# ---------------------------------------------------------------------------

@test "argsh::test: no args discovers .bats files via PATH_TESTS" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  touch "${_tmp}/sample.bats"
  # Stub bats so the handler does not actually execute bats — just echo the args.
  bats() { echo "bats called with: $*"; }
  export -f bats
  # Stub binary::exists so argsh::test takes the local path (not docker forward).
  binary::exists() { [[ "${1}" == "bats" ]] || command -v "${1}" &>/dev/null; }

  # shellcheck disable=SC2119
  (PATH_TESTS="${_tmp}" argsh::test) >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  contains "sample.bats" stdout
}

@test "argsh::test: errors cleanly when no files discovered" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  bats() { echo "bats called"; }
  export -f bats
  binary::exists() { [[ "${1}" == "bats" ]] || command -v "${1}" &>/dev/null; }
  # Stub discover_files to return nothing, simulating an empty project.
  argsh::discover_files() { :; }

  # shellcheck disable=SC2119
  (argsh::test) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "No test files found" stderr
}

# ---------------------------------------------------------------------------
# argsh::minify — a failed template render must not truncate the output (#178)
#
# Fake minifier + envsubst executables go on PATH so argsh::minify takes its
# local path (no docker forward) with a controlled render. Executables, not
# function stubs, so the tests also hold against the minified argsh.
# ---------------------------------------------------------------------------
minify_fixture() {
  local dir="${1}"
  mkdir -p "${dir}/bin"
  cat >"${dir}/bin/minifier" <<'EOF'
#!/usr/bin/env bash
in="" out=""
while (( ${#} )); do
  case "${1}" in
    -i) in="${2}"; shift 2 ;;
    -o) out="${2}"; shift 2 ;;
    *) shift ;;
  esac
done
cat "${in}" >"${out}"
EOF
  chmod +x "${dir}/bin/minifier"
  echo 'echo minified' >"${dir}/in.sh"
  # shellcheck disable=SC2016
  printf '#!/bin/sh\n${data}\n' >"${dir}/template"
}

@test "argsh::minify: template render writes the output on success" {
  local _tmp; _tmp="$(mktemp -d)"
  minify_fixture "${_tmp}"
  cat >"${_tmp}/bin/envsubst" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "envsubst (GNU gettext-runtime) 0.22"
  exit 0
fi
content="$(cat)"
printf '%s\n' "${content//'${data}'/${data}}"
EOF
  chmod +x "${_tmp}/bin/envsubst"

  (
    PATH="${_tmp}/bin:${PATH}" \
      argsh::minify -t "${_tmp}/template" -o "${_tmp}/out" "${_tmp}/in.sh"
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  is_empty stderr
  grep -q "#!/bin/sh" "${_tmp}/out"
  grep -q "echo minified" "${_tmp}/out"
  # The temp-file+mv path must not leak mktemp's 0600 onto the artifact —
  # the pre-fix redirect produced a normally-readable file.
  local _mode; _mode="$(stat -c '%a' "${_tmp}/out")"
  [[ "${_mode}" != "600" ]] || { echo "out has mktemp perms 0600" >&2; return 1; }
  rm -rf "${_tmp}"
}

@test "argsh::minify: a re-render keeps the mode of the existing output" {
  local _tmp; _tmp="$(mktemp -d)"
  minify_fixture "${_tmp}"
  cat >"${_tmp}/bin/envsubst" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "envsubst (GNU gettext-runtime) 0.22"
  exit 0
fi
content="$(cat)"
printf '%s\n' "${content//'${data}'/${data}}"
EOF
  chmod +x "${_tmp}/bin/envsubst"
  echo "previous artifact" >"${_tmp}/out"
  chmod 640 "${_tmp}/out"

  (
    PATH="${_tmp}/bin:${PATH}" \
      argsh::minify -t "${_tmp}/template" -o "${_tmp}/out" "${_tmp}/in.sh"
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  is_empty stderr
  grep -q "echo minified" "${_tmp}/out"
  assert "$(stat -c '%a' "${_tmp}/out")" = "640"
  rm -rf "${_tmp}"
}

@test "argsh::minify: failed template render leaves existing output untouched" {
  local _tmp; _tmp="$(mktemp -d)"
  minify_fixture "${_tmp}"
  echo "previous good artifact" >"${_tmp}/out"
  cat >"${_tmp}/bin/envsubst" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "envsubst (GNU gettext-runtime) 0.22"
  exit 0
fi
echo "boom: render failed" >&2
exit 1
EOF
  chmod +x "${_tmp}/bin/envsubst"

  (
    PATH="${_tmp}/bin:${PATH}" \
      argsh::minify -t "${_tmp}/template" -o "${_tmp}/out" "${_tmp}/in.sh"
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "left untouched" stderr
  assert "$(cat "${_tmp}/out")" = "previous good artifact"
  rm -rf "${_tmp}"
}

@test "argsh::minify: empty template render leaves existing output untouched" {
  local _tmp; _tmp="$(mktemp -d)"
  minify_fixture "${_tmp}"
  echo "previous good artifact" >"${_tmp}/out"
  cat >"${_tmp}/bin/envsubst" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "envsubst (GNU gettext-runtime) 0.22"
  exit 0
fi
cat >/dev/null
exit 0
EOF
  chmod +x "${_tmp}/bin/envsubst"

  (
    PATH="${_tmp}/bin:${PATH}" \
      argsh::minify -t "${_tmp}/template" -o "${_tmp}/out" "${_tmp}/in.sh"
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "left untouched" stderr
  assert "$(cat "${_tmp}/out")" = "previous good artifact"
  rm -rf "${_tmp}"
}

@test "argsh::minify: non-GNU envsubst is rejected with a clear message" {
  local _tmp; _tmp="$(mktemp -d)"
  minify_fixture "${_tmp}"
  echo "previous good artifact" >"${_tmp}/out"
  cat >"${_tmp}/bin/envsubst" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "renvsubst 0.6.1"
  exit 0
fi
echo "ERROR: Unknown flag: ${1}" >&2
exit 1
EOF
  chmod +x "${_tmp}/bin/envsubst"

  (
    PATH="${_tmp}/bin:${PATH}" \
      argsh::minify -t "${_tmp}/template" -o "${_tmp}/out" "${_tmp}/in.sh"
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "not GNU envsubst" stderr
  assert "$(cat "${_tmp}/out")" = "previous good artifact"
  rm -rf "${_tmp}"
}

# ---------------------------------------------------------------------------
# argsh::builtin::download — atomic install via temp file
#
# Regression: `argsh builtin update` segfaulted when overwriting the .so file
# already loaded into the current bash process. Fix downloads to a temp path
# and atomically `mv`s into place.
# ---------------------------------------------------------------------------

@test "builtin::download: writes to temp path then atomically moves" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  # Stub the network and verification — we want to assert on filesystem behavior.
  github::latest() { echo "v0.0.0-test"; }
  curl() {
    local _out="" _url=""
    while [[ $# -gt 0 ]]; do
      case "${1}" in
        -o) _out="${2}"; shift 2 ;;
        -*) shift ;;
        *) _url="${1}"; shift ;;
      esac
    done
    # sha256sum.txt → return matching checksum on stdout
    if [[ "${_url}" == *"sha256sum.txt" ]]; then
      local _sha _arch
      _arch="$(uname -m)"; [[ "${_arch}" == "aarch64" ]] && _arch="arm64" || _arch="amd64"
      _sha="$(printf '%s\n' "fake-so-content" | sha256sum 2>/dev/null || shasum -a 256 2>/dev/null)"
      _sha="${_sha%% *}"
      echo "${_sha}  argsh-linux-${_arch}.so"
      return 0
    fi
    [[ -n "${_out}" ]] || return 1
    # Verify not writing directly to destination
    [[ "${_out}" != "${_tmp}/argsh.so" ]] || {
      echo "regression: curl wrote directly to destination, not temp" >&2
      return 1
    }
    echo "fake-so-content" > "${_out}"
  }
  enable() { :; }  # stub `enable -f` verification
  export -f github::latest curl enable

  PATH_BIN="${_tmp}" argsh::builtin::download 1 >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  # Final destination exists with the downloaded content
  assert -f "${_tmp}/argsh.so"
  assert "$(cat "${_tmp}/argsh.so")" = "fake-so-content"
  # No leftover temp files
  local _leftover
  _leftover=$(command ls "${_tmp}"/*.download.* 2>/dev/null || true)
  assert "${_leftover}" = ""

  rm -rf "${_tmp}"
}

@test "builtin::download: cleans up temp file on download failure" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  github::latest() { echo "v0.0.0-test"; }
  curl() { return 1; }  # simulate download failure
  export -f github::latest curl

  PATH_BIN="${_tmp}" argsh::builtin::download 1 >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "download failed" stderr
  # No leftover files at all
  assert ! -f "${_tmp}/argsh.so"
  local _leftover
  _leftover=$(command ls "${_tmp}"/*.download.* 2>/dev/null || true)
  assert "${_leftover}" = ""

  rm -rf "${_tmp}"
}

@test "builtin::download: cleans up temp file on verify failure" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  github::latest() { echo "v0.0.0-test"; }
  curl() {
    local _out=""
    while [[ $# -gt 0 ]]; do
      [[ "${1}" == "-o" ]] && { _out="${2}"; shift 2; continue; }
      shift
    done
    echo "bad" > "${_out}"
  }
  enable() { return 1; }  # simulate failed load at `enable -f`
  export -f github::latest curl enable

  PATH_BIN="${_tmp}" argsh::builtin::download 1 >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "failed to load as builtin" stderr
  # No final file written, no temp leftovers
  assert ! -f "${_tmp}/argsh.so"
  local _leftover
  _leftover=$(command ls "${_tmp}"/*.download.* 2>/dev/null || true)
  assert "${_leftover}" = ""

  rm -rf "${_tmp}"
}

@test "builtin::download: surfaces enable -f stderr on failure" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  github::latest() { echo "v0.0.0-test"; }
  curl() {
    local _out=""
    while [[ $# -gt 0 ]]; do
      [[ "${1}" == "-o" ]] && { _out="${2}"; shift 2; continue; }
      shift
    done
    echo "bad" > "${_out}"
  }
  # Stub `enable` itself — this is the real code path now, so loader
  # diagnostics must propagate end-to-end without being swallowed.
  enable() {
    echo "cannot open shared object: wrong ELF class" >&2
    return 1
  }
  export -f github::latest curl enable

  PATH_BIN="${_tmp}" argsh::builtin::download 1 >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "failed to load as builtin" stderr
  # The underlying loader diagnostic must reach the user, not get swallowed.
  contains "wrong ELF class" stderr

  rm -rf "${_tmp}"
}

@test "builtin::download: overwriting existing .so does not crash and replaces content" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  # Pre-existing .so with old content (simulates already-installed builtin).
  echo "old-content" > "${_tmp}/argsh.so"
  github::latest() { echo "v0.0.0-test"; }
  curl() {
    local _out=""
    while [[ $# -gt 0 ]]; do
      [[ "${1}" == "-o" ]] && { _out="${2}"; shift 2; continue; }
      shift
    done
    echo "new-content" > "${_out}"
  }
  enable() { :; }
  export -f github::latest curl enable

  PATH_BIN="${_tmp}" argsh::builtin::download 1 >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert "$(cat "${_tmp}/argsh.so")" = "new-content"

  rm -rf "${_tmp}"
}

@test "builtin::download: fresh install uses 0444 mode (read-only)" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  github::latest() { echo "v0.0.0-test"; }
  curl() {
    local _out=""
    while [[ $# -gt 0 ]]; do
      [[ "${1}" == "-o" ]] && { _out="${2}"; shift 2; continue; }
      shift
    done
    echo "new-content" > "${_out}"
  }
  enable() { :; }
  export -f github::latest curl enable

  PATH_BIN="${_tmp}" argsh::builtin::download 1 >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  # Must be read-only (0444) — prevents accidental in-place overwrite of loaded .so.
  local _mode
  _mode="$(stat -c '%a' "${_tmp}/argsh.so")"
  assert "${_mode}" = "444"

  rm -rf "${_tmp}"
}

@test "builtin::download: update replaces read-only .so via mv" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  # Pre-existing read-only .so
  echo "old-content" > "${_tmp}/argsh.so"
  chmod 0444 "${_tmp}/argsh.so"
  github::latest() { echo "v0.0.0-test"; }
  curl() {
    local _out=""
    while [[ $# -gt 0 ]]; do
      [[ "${1}" == "-o" ]] && { _out="${2}"; shift 2; continue; }
      shift
    done
    echo "new-content" > "${_out}"
  }
  enable() { :; }
  export -f github::latest curl enable

  PATH_BIN="${_tmp}" argsh::builtin::download 1 >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  # Updated .so should also be read-only
  assert "$(cat "${_tmp}/argsh.so")" = "new-content"
  local _mode
  _mode="$(stat -c '%a' "${_tmp}/argsh.so")"
  assert "${_mode}" = "444"

  rm -rf "${_tmp}"
}

@test "argsh::lint: errors cleanly when no files discovered" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  shellcheck() { echo "shellcheck called"; }
  export -f shellcheck
  binary::exists() { [[ "${1}" == "shellcheck" ]] || command -v "${1}" &>/dev/null; }
  argsh::discover_files() { :; }
  argsh::discover_dirs() { _search_dirs=(); }

  # shellcheck disable=SC2119
  (argsh::lint) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "No files to lint" stderr
}

@test "argsh::lint: --only-argsh skips shellcheck" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  echo '#!/usr/bin/env argsh' >"${_tmp}/a.sh"

  shellcheck() { echo "SHELLCHECK: $*"; }
  argsh-lint() { echo "ARGSH_LINT: $*"; }
  export -f shellcheck argsh-lint
  binary::exists() { case "${1}" in shellcheck|argsh-lint) return 0 ;; *) command -v "${1}" &>/dev/null ;; esac; }

  (argsh::lint --only-argsh "${_tmp}/a.sh") >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  # Must NOT contain shellcheck stub output (only argsh-lint should run).
  # Use `command grep` — bats overrides `grep` to print failure diagnostics
  # on non-zero exit, which would be noise here (we expect no match).
  ! command grep -q "SHELLCHECK:" "${stdout}"
  # MUST contain argsh-lint stub output.
  contains "ARGSH_LINT:" stdout
}

@test "argsh::lint: --only-shellcheck skips argsh-lint" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  echo '#!/usr/bin/env argsh' >"${_tmp}/a.sh"

  shellcheck() { echo "SHELLCHECK: $*"; }
  argsh-lint() { echo "ARGSH_LINT: $*"; }
  export -f shellcheck argsh-lint
  binary::exists() { case "${1}" in shellcheck|argsh-lint) return 0 ;; *) command -v "${1}" &>/dev/null ;; esac; }

  (argsh::lint --only-shellcheck "${_tmp}/a.sh") >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  contains "SHELLCHECK:" stdout
  # Use `command grep` for the negative case to silence bats' helper noise.
  ! command grep -q "ARGSH_LINT:" "${stdout}"
}

@test "argsh::lint: both --only-* flags together is a usage error" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  shellcheck() { :; }
  export -f shellcheck
  binary::exists() { [[ "${1}" == "shellcheck" ]] || command -v "${1}" &>/dev/null; }

  (argsh::lint --only-argsh --only-shellcheck foo) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 2
  contains "mutually exclusive" stderr
}

@test "argsh::lint: default runs both shellcheck and argsh-lint" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  echo '#!/usr/bin/env argsh' >"${_tmp}/a.sh"

  shellcheck() { echo "SHELLCHECK: $*"; }
  argsh-lint() { echo "ARGSH_LINT: $*"; }
  export -f shellcheck argsh-lint
  binary::exists() { case "${1}" in shellcheck|argsh-lint) return 0 ;; *) command -v "${1}" &>/dev/null ;; esac; }

  (argsh::lint "${_tmp}/a.sh") >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  contains "SHELLCHECK:" stdout
  contains "ARGSH_LINT:" stdout
}

@test "argsh::lint: --only-argsh does not require shellcheck locally" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  echo '#!/usr/bin/env argsh' >"${_tmp}/a.sh"

  argsh-lint() { echo "ARGSH_LINT: $*"; }
  export -f argsh-lint
  # Simulate shellcheck *missing* but argsh-lint available — docker-forward
  # must NOT be invoked because the user explicitly said --only-argsh.
  binary::exists() { [[ "${1}" == "argsh-lint" ]]; }
  argsh::_docker_forward() { echo "DOCKER_FORWARD: $*"; return 0; }

  (argsh::lint --only-argsh "${_tmp}/a.sh") >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  contains "ARGSH_LINT:" stdout
  # Must NOT have fallen back to Docker just because shellcheck is missing.
  ! command grep -q "DOCKER_FORWARD:" "${stdout}"
}

@test "argsh::lint: missing argsh-lint with --only-argsh falls back to docker" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  echo '#!/usr/bin/env argsh' >"${_tmp}/a.sh"

  shellcheck() { :; }
  export -f shellcheck
  # Simulate shellcheck installed, argsh-lint not present.
  binary::exists() { [[ "${1}" == "shellcheck" ]] || [[ "${1}" == "docker" ]]; }
  argsh::_docker_forward() { echo "DOCKER_FORWARD: $*"; return 0; }

  (argsh::lint --only-argsh "${_tmp}/a.sh") >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  contains "DOCKER_FORWARD: lint --only-argsh" stdout
}

@test "argsh::lint: missing argsh-lint without flags falls back to docker" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  echo '#!/usr/bin/env argsh' >"${_tmp}/a.sh"

  shellcheck() { echo "SHELLCHECK: $*"; }
  export -f shellcheck
  binary::exists() { [[ "${1}" == "shellcheck" ]] || [[ "${1}" == "docker" ]]; }
  argsh::_docker_forward() { echo "DOCKER_FORWARD: $*"; return 0; }

  (argsh::lint "${_tmp}/a.sh") >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  contains "DOCKER_FORWARD: lint" stdout
}

@test "argsh::lint: shellcheck failure propagates non-zero exit" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  echo '#!/usr/bin/env argsh' >"${_tmp}/a.sh"

  shellcheck() { return 1; }
  argsh-lint() { :; }
  export -f shellcheck argsh-lint
  binary::exists() { case "${1}" in shellcheck|argsh-lint) return 0 ;; *) command -v "${1}" &>/dev/null ;; esac; }

  (argsh::lint "${_tmp}/a.sh") >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 1
}

@test "argsh::lint: argsh-lint failure propagates non-zero exit" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  echo '#!/usr/bin/env argsh' >"${_tmp}/a.sh"

  shellcheck() { :; }
  argsh-lint() { return 1; }
  export -f shellcheck argsh-lint
  binary::exists() { case "${1}" in shellcheck|argsh-lint) return 0 ;; *) command -v "${1}" &>/dev/null ;; esac; }

  (argsh::lint "${_tmp}/a.sh") >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 1
}

@test "argsh::lint: detects extensionless scripts with #!/usr/bin/env sh shebang" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  # Extensionless script with env-style sh shebang — previously missed by
  # the `*"/sh"*` substring pattern.
  cat >"${_tmp}/envsh-script" <<'EOF'
#!/usr/bin/env sh
echo hi
EOF
  chmod +x "${_tmp}/envsh-script"

  # Stub shellcheck so we just echo the files passed to it.
  shellcheck() { echo "LINT: $*"; }
  export -f shellcheck
  binary::exists() { [[ "${1}" == "shellcheck" ]] || command -v "${1}" &>/dev/null; }
  argsh::discover_files() { :; }
  argsh::discover_dirs() { _search_dirs=("${_tmp}"); }

  # shellcheck disable=SC2119
  (argsh::lint) >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  contains "envsh-script" stdout
}

@test "argsh::_docker_forward: errors without docker" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  binary::exists() { [[ "${1}" != "docker" ]]; }

  argsh::_docker_forward test >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "Docker" stderr
}

@test "argsh::_docker_forward: forwards exported ARGSH_ENV_* vars" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  # Stub docker to capture the args it receives.
  docker() { echo "DOCKER_ARGS: $*"; }
  export -f docker
  binary::exists() { true; }
  docker::user() { echo ""; }
  export ARGSH_ENV_MY_TOKEN=secret123
  export ARGSH_ENV_DEBUG=1

  argsh::_docker_forward test >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  # Values are passed via process env (not argv) for security,
  # so docker args contain only the name: -e MY_TOKEN, -e DEBUG.
  contains "-e MY_TOKEN" stdout
  contains "-e DEBUG" stdout
  # Verify the value isn't in the argv (security: no secret leaks in ps).
  ! grep -q "secret123" "${stdout}"
  unset ARGSH_ENV_MY_TOKEN ARGSH_ENV_DEBUG MY_TOKEN DEBUG
}

@test "argsh::_docker_forward: skips invalid ARGSH_ENV_ names" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  docker() { echo "DOCKER_ARGS: $*"; }
  export -f docker
  binary::exists() { true; }
  docker::user() { echo ""; }
  # ARGSH_ENV_ alone (empty name) and ARGSH_ENV_1BAD (starts with digit)
  export ARGSH_ENV_=empty
  export ARGSH_ENV_1BAD=nope
  export ARGSH_ENV_GOOD=yes

  argsh::_docker_forward test >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "-e GOOD" stdout
  # Must not contain the invalid ones
  ! grep -q "1BAD" "${stdout}"
  ! grep -q -- "-e =" "${stdout}"
  unset ARGSH_ENV_ ARGSH_ENV_1BAD ARGSH_ENV_GOOD GOOD
}

@test "argsh::main: dispatches test subcommand to argsh::test" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  # Override argsh::test to prove dispatch reached the handler
  # shellcheck disable=SC2120
  argsh::test() { echo "dispatched-to-test: $*"; }

  (argsh::main test foo bar) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "dispatched-to-test: foo bar" stdout
}

@test "argsh::main: dispatches lint subcommand to argsh::lint" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  # shellcheck disable=SC2120
  argsh::lint() { echo "dispatched-to-lint: $*"; }

  (argsh::main lint a b) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "dispatched-to-lint: a b" stdout
}

@test "shebang: unknown command dispatches via argsh::main and suggests" {
  (argsh::shebang tests) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "test" stderr
}

@test "shebang: path-like missing file errors with 'file not found'" {
  # Mistyped or missing script path should fail with a clear error,
  # NOT "Invalid command: ./missing.sh. Did you mean ...?"
  argsh::shebang ./does-not-exist.sh >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "file not found" stderr
}

@test "shebang: slashed path without extension also treated as file" {
  argsh::shebang /tmp/no/such/script >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -ne 0
  contains "file not found" stderr
}

@test "shebang: builtins alias still works" {
  ARGSH_BUILTIN=0 argsh::shebang builtins >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  # Both the pure-bash shim and the native .so version print a line
  # starting with "argsh builtin" (with or without trailing 's').
  contains "argsh builtin" stdout
}

# ── argsh lib::* (top-level) ───────────────────────────

@test "argsh::main dispatches top-level lib commands" {
  local _tmp
  _tmp="$(mktemp -d)"

  PATH_BASE="${_tmp}" argsh::main list >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  contains "No libraries installed" stdout
}

@test "argsh::lib::list: shows empty when no libs installed" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"

  PATH_BASE="${_tmp}" argsh::lib::list >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "No libraries installed" stdout
  rm -rf "${_tmp}"
}

@test "argsh::lib::add installs to .argsh/libs/" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  mkdir -p "${_tmp}/.argsh/libs"

  # Stub lib::pull to force curl fallback path
  lib::pull() { return 1; }
  export -f lib::pull

  # Stub curl to simulate both API call (latest tag) and tarball download
  curl() {
    local _out="" _url=""
    while [[ $# -gt 0 ]]; do
      case "${1}" in
        -o) _out="${2}"; shift 2 ;;
        -*) shift ;;
        *) _url="${1}"; shift ;;
      esac
    done
    # GitHub API call for latest release tag
    if [[ "${_url}" == *"api.github.com"* ]]; then
      echo '[{"tag_name": "data/v0.1.0"}]'
      return 0
    fi
    # Create a fake tarball
    local _td; _td="$(mktemp -d)"
    mkdir -p "${_td}/data"
    echo 'data::get() { echo "mock"; }' > "${_td}/data/data.sh"
    echo 'name: data' > "${_td}/data/argsh-plugin.yml"
    echo 'version: 0.1.0' >> "${_td}/data/argsh-plugin.yml"
    if [[ -n "${_out}" ]]; then
      tar czf "${_out}" -C "${_td}" data
    else
      tar czf - -C "${_td}" data
    fi
    rm -rf "${_td}"
  }
  export -f curl

  PATH_BASE="${_tmp}" argsh::lib::add data >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert -f "${_tmp}/.argsh/libs/data/data.sh"
  contains "installed" stderr
  rm -rf "${_tmp}"
}

@test "argsh::lib::remove deletes lib directory" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  mkdir -p "${_tmp}/.argsh/libs/data"
  echo "placeholder" > "${_tmp}/.argsh/libs/data/data.sh"

  PATH_BASE="${_tmp}" argsh::lib::remove data >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert ! -d "${_tmp}/.argsh/libs/data"
  contains "removed" stdout
  rm -rf "${_tmp}"
}

@test "argsh::lib::list shows installed libs" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  mkdir -p "${_tmp}/.argsh/libs/data"
  cat > "${_tmp}/.argsh/libs/data/argsh-plugin.yml" << 'YAML'
name: data
version: 0.1.0
YAML

  PATH_BASE="${_tmp}" argsh::lib::list >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "data" stdout
  contains "0.1.0" stdout
  rm -rf "${_tmp}"
}

@test "import: resolves from .argsh/libs/ fallback" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  mkdir -p "${_tmp}/.argsh/libs/mylib"
  echo 'mylib_func() { echo "from-libs"; }' > "${_tmp}/.argsh/libs/mylib/mylib.sh"

  (
    export PATH_BASE="${_tmp}"
    # Clear import cache so it resolves fresh
    import_cache=()
    import mylib  # argsh disable=AG013
    mylib_func
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "from-libs" stdout
  rm -rf "${_tmp}"
}

# ---------------------------------------------------------------------------
# E2E plugin tests — require network access (curl to GitHub releases).
# ---------------------------------------------------------------------------

@test "e2e: argsh lib add jaml (from GitHub releases)" {
  local _tmp; _tmp="$(mktemp -d)"

  PATH_BASE="${_tmp}" argsh::lib::add jaml >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert -f "${_tmp}/.argsh/libs/jaml/jaml"
  assert -f "${_tmp}/.argsh/libs/jaml/argsh-plugin.yml"
  contains "installed" stderr
  # Verify plugin metadata has a valid semver version
  local _ver; _ver="$(grep '^version:' "${_tmp}/.argsh/libs/jaml/argsh-plugin.yml" | sed "s/^version:[[:space:]]*//; s/[\"']//g; s/\r$//")"
  [[ "${_ver}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  rm -rf "${_tmp}"
}

@test "e2e: argsh lib add jaml@0.1.1 (pinned version)" {
  local _tmp; _tmp="$(mktemp -d)"

  PATH_BASE="${_tmp}" argsh::lib::add jaml@0.1.1 >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert -f "${_tmp}/.argsh/libs/jaml/jaml"
  rm -rf "${_tmp}"
}

@test "e2e: argsh lib add creates .argsh.lock" {
  local _tmp; _tmp="$(mktemp -d)"

  PATH_BASE="${_tmp}" argsh::lib::add jaml >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert -f "${_tmp}/.argsh.lock"
  # Lock should contain ref and digest
  grep -q "ref:" "${_tmp}/.argsh.lock"
  grep -q "digest:" "${_tmp}/.argsh.lock"
  rm -rf "${_tmp}"
}

@test "e2e: argsh lib install from .argsh.yaml" {
  local _tmp; _tmp="$(mktemp -d)"
  cat > "${_tmp}/.argsh.yaml" << 'YAML'
libs:
  argsh@jaml: "0.1.1"
YAML

  PATH_BASE="${_tmp}" argsh::lib::install >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert -f "${_tmp}/.argsh/libs/jaml/jaml"
  rm -rf "${_tmp}"
}

@test "e2e: argsh lib install from .argsh.lock" {
  local _tmp; _tmp="$(mktemp -d)"

  # First add to create lockfile
  PATH_BASE="${_tmp}" argsh::lib::add jaml >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  assert -f "${_tmp}/.argsh.lock"

  # Remove the installed lib
  rm -rf "${_tmp}/.argsh/libs/jaml"
  assert ! -d "${_tmp}/.argsh/libs/jaml"

  # Reinstall from lockfile
  PATH_BASE="${_tmp}" argsh::lib::install >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert -f "${_tmp}/.argsh/libs/jaml/jaml"
  rm -rf "${_tmp}"
}

@test "e2e: import jaml after lib add" {
  local _tmp; _tmp="$(mktemp -d)"

  # Install jaml
  PATH_BASE="${_tmp}" argsh::lib::add jaml >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0

  # Import and use it
  (
    export PATH_BASE="${_tmp}"
    import_cache=()
    import jaml  # argsh disable=AG013
    # jaml::get should be defined
    declare -F jaml::get
  ) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  rm -rf "${_tmp}"
}

@test "e2e: argsh lib remove + lockfile cleanup" {
  local _tmp; _tmp="$(mktemp -d)"

  # Add then remove
  PATH_BASE="${_tmp}" argsh::lib::add jaml >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  assert -f "${_tmp}/.argsh.lock"

  PATH_BASE="${_tmp}" argsh::lib::remove jaml >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  assert ! -d "${_tmp}/.argsh/libs/jaml"

  # Lockfile should not have jaml entry anymore
  if [[ -f "${_tmp}/.argsh.lock" ]]; then
    ! grep -q 'argsh@jaml' "${_tmp}/.argsh.lock"
  fi
  rm -rf "${_tmp}"
}

@test "e2e: argsh lib add --global installs to global dir" {
  # The global dir is in the temp dir of this test (see the top of the file).
  assert "${__ARGSH_GLOBAL_LIBS}" = "${BATS_TEST_TMPDIR}/data/argsh/libs"
  local _global_jaml="${__ARGSH_GLOBAL_LIBS}/jaml"

  argsh::lib::add --global jaml >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert -f "${_global_jaml}/jaml"
  contains "installed" stderr
}

@test "argsh::lib lockfile helpers support LOCK_FILE override" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp
  _tmp="$(mktemp -d)"
  local _lock="${_tmp}/.argsh-global.lock"

  LOCK_FILE="${_lock}" argsh::lib::_write_lock_entry "argsh@mocklib" "ghcr.io/arg-sh/libs/mocklib:0.1.0" "sha256:abc123"

  assert -f "${_lock}"
  local _content
  _content="$(cat "${_lock}")"
  [[ "${_content}" == *"argsh@mocklib"* ]] || {
    echo "lockfile missing argsh@mocklib entry" >&2; false
  }
  [[ "${_content}" == *"ref: ghcr.io/arg-sh/libs/mocklib:0.1.0"* ]] || {
    echo "lockfile missing ref field" >&2; false
  }
  [[ "${_content}" == *"digest: sha256:abc123"* ]] || {
    echo "lockfile missing digest field" >&2; false
  }

  LOCK_FILE="${_lock}" argsh::lib::_remove_lock_entry "argsh@mocklib"
  _content="$(cat "${_lock}")"
  [[ "${_content}" != *"argsh@mocklib"* ]] || {
    echo "lockfile still contains argsh@mocklib after remove" >&2; false
  }

  assert ! -f ".argsh.lock"
  rm -rf "${_tmp}"
}

@test "e2e: argsh lib add --global writes to global lockfile" {
  # The global dir is in the temp dir of this test (see the top of the file).
  assert "${__ARGSH_GLOBAL_LIBS}" = "${BATS_TEST_TMPDIR}/data/argsh/libs"
  local _global_lock="${__ARGSH_GLOBAL_LIBS}/.argsh-global.lock"

  # Add globally
  local _add_stderr="${BATS_TEST_TMPDIR}/add.stderr"
  argsh::lib::add --global jaml >"${stdout}" 2>"${_add_stderr}" || status=$?

  # Check results
  local _ok=0 _has_entry=0 _has_ref=0 _has_digest=0
  if [[ "${status:-0}" -eq 0 && -f "${_global_lock}" ]]; then
    _ok=1
    local _lc; _lc="$(cat "${_global_lock}")"
    [[ "${_lc}" == *"argsh@jaml"* ]] && _has_entry=1
    [[ "${_lc}" == *"ref:"* ]] && _has_ref=1
    [[ "${_lc}" == *"digest:"* ]] && _has_digest=1
  fi

  # Test remove updates the lockfile
  local _removed_ok=0
  if (( _ok )); then
    argsh::lib::remove --global jaml >"${stdout}" 2>"${stderr}" || true
    local _lc2; _lc2="$(cat "${_global_lock}" 2>/dev/null)"
    [[ "${_lc2}" != *"argsh@jaml"* ]] && _removed_ok=1
  fi

  assert "${_ok}" -eq 1
  assert "${_has_entry}" -eq 1
  assert "${_has_ref}" -eq 1
  assert "${_has_digest}" -eq 1
  assert "${_removed_ok}" -eq 1
  grep -q "installed" "${_add_stderr}" || {
    echo "add stderr missing 'installed': $(cat "${_add_stderr}")" >&2; false
  }
}

@test "e2e: argsh lib add --expect-digest rejects mismatch" {
  local _tmp; _tmp="$(mktemp -d)"

  # Install jaml first to get the real digest, then try with a wrong one
  PATH_BASE="${_tmp}" argsh::lib::add jaml >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0

  # Remove and reinstall with wrong expected digest
  rm -rf "${_tmp}/.argsh/libs/jaml"
  PATH_BASE="${_tmp}" argsh::lib::add --expect-digest "sha256:0000000000000000" jaml >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -ne 0
  contains "digest mismatch" stderr
}

@test "argsh::lib::publish rejects invalid semver" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp; _tmp="$(mktemp -d)"
  cat > "${_tmp}/argsh-plugin.yml" << 'YAML'
name: testlib
version: bad-version
YAML
  lib::push() { :; }
  (cd "${_tmp}" && argsh::lib::publish) >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -ne 0
  contains "not valid semver" stderr
}

@test "argsh::lib::publish rejects missing manifest" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp; _tmp="$(mktemp -d)"
  (cd "${_tmp}" && argsh::lib::publish) >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -ne 0
  contains "no argsh-plugin.yml" stderr
}

@test "argsh::lib::_install_deps installs missing dependencies" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp; _tmp="$(mktemp -d)"
  mkdir -p "${_tmp}/.argsh/libs/mylib"
  cat > "${_tmp}/.argsh/libs/mylib/argsh-plugin.yml" << 'YAML'
name: mylib
version: 1.0.0
depends:
  - depA
  - depB@0.2.0
YAML
  mkdir -p "${_tmp}/.argsh/libs/depA"

  local -a _added=()
  argsh::lib::add() { _added+=("$*"); mkdir -p "${_tmp}/.argsh/libs/${*##* }"; }

  PATH_BASE="${_tmp}" argsh::lib::_install_deps "${_tmp}/.argsh/libs/mylib" 0 >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
  [[ "${_added[*]}" != *"depA"* ]]
  [[ "${_added[*]}" == *"depB@0.2.0"* ]]
}

@test "argsh::lib::_install_deps skips when no depends section" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp; _tmp="$(mktemp -d)"
  mkdir -p "${_tmp}/.argsh/libs/mylib"
  cat > "${_tmp}/.argsh/libs/mylib/argsh-plugin.yml" << 'YAML'
name: mylib
version: 1.0.0
YAML

  PATH_BASE="${_tmp}" argsh::lib::_install_deps "${_tmp}/.argsh/libs/mylib" 0 >"${stdout}" 2>"${stderr}" || status=$?
  rm -rf "${_tmp}"

  assert "${status}" -eq 0
}

@test "argsh::lib::_semver_satisfies: basic constraints" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  argsh::lib::_semver_satisfies "1.2.3" ">=1.0.0"
  argsh::lib::_semver_satisfies "1.2.3" ">=1.2.3"
  ! argsh::lib::_semver_satisfies "0.9.0" ">=1.0.0"
  argsh::lib::_semver_satisfies "1.2.3" ">1.2.2"
  ! argsh::lib::_semver_satisfies "1.2.3" ">1.2.3"
  argsh::lib::_semver_satisfies "1.2.3" "<=1.2.3"
  argsh::lib::_semver_satisfies "1.2.3" "<1.3.0"
  argsh::lib::_semver_satisfies "1.2.3" "=1.2.3"
  ! argsh::lib::_semver_satisfies "1.2.3" "=1.2.4"
}

@test "argsh::lib::_semver_satisfies: caret and tilde" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  argsh::lib::_semver_satisfies "1.5.0" "^1.2.0"
  argsh::lib::_semver_satisfies "1.2.0" "^1.2.0"
  ! argsh::lib::_semver_satisfies "2.0.0" "^1.2.0"
  ! argsh::lib::_semver_satisfies "1.1.9" "^1.2.0"
  argsh::lib::_semver_satisfies "0.2.5" "^0.2.3"
  ! argsh::lib::_semver_satisfies "0.3.0" "^0.2.3"
  argsh::lib::_semver_satisfies "1.2.5" "~1.2.0"
  ! argsh::lib::_semver_satisfies "1.3.0" "~1.2.0"
}

@test "argsh::lib::_check_requires warns on version mismatch" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  local _tmp; _tmp="$(mktemp -d)"
  mkdir -p "${_tmp}/mylib"
  cat > "${_tmp}/mylib/argsh-plugin.yml" << 'YAML'
name: mylib
version: 1.0.0
requires:
  argsh: ">=99.0.0"
YAML
  ARGSH_VERSION="0.8.4" argsh::lib::_check_requires "${_tmp}/mylib" >"${stdout}" 2>"${stderr}" || true
  rm -rf "${_tmp}"

  contains "warning" stderr
  contains "requires argsh" stderr
}

@test "e2e: argsh lib update re-fetches" {
  local _tmp; _tmp="$(mktemp -d)"
  cat > "${_tmp}/.argsh.yaml" << 'YAML'
libs:
  argsh@jaml: "0.1.1"
YAML

  PATH_BASE="${_tmp}" argsh::lib::update >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  assert -f "${_tmp}/.argsh/libs/jaml/jaml"
  rm -rf "${_tmp}"
}

# ---------------------------------------------------------------------------
# argsh::lib::search tests
# ---------------------------------------------------------------------------

@test "argsh::lib::search: parses releases and lists libraries" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  curl() {
    echo '[{"tag_name":"jaml/v0.2.0"},{"tag_name":"jaml/v0.1.1"},{"tag_name":"data/v1.0.0"},{"tag_name":"utils/v0.3.0"}]'
  }
  export -f curl

  argsh::lib::search >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  is_empty stderr
  contains "Available libraries:" stdout
  contains "jaml \\(0\.2\.0\\)" stdout
  contains "data \\(1\.0\.0\\)" stdout
  contains "utils \\(0\.3\.0\\)" stdout
}

@test "argsh::lib::search: shows latest version only (first occurrence)" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  curl() {
    echo '[{"tag_name":"jaml/v0.2.0"},{"tag_name":"jaml/v0.1.1"},{"tag_name":"jaml/v0.1.0"}]'
  }
  export -f curl

  argsh::lib::search >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "jaml \\(0\.2\.0\\)" stdout
  # Older versions should not appear as separate entries
  ! command grep -q "0.1.1" "${stdout}"
  ! command grep -q "0.1.0" "${stdout}"
}

@test "argsh::lib::search: filters by name" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  curl() {
    echo '[{"tag_name":"jaml/v0.2.0"},{"tag_name":"data/v1.0.0"},{"tag_name":"utils/v0.3.0"}]'
  }
  export -f curl

  argsh::lib::search jaml >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "jaml \\(0\.2\.0\\)" stdout
  ! command grep -q "data" "${stdout}"
  ! command grep -q "utils" "${stdout}"
}

@test "argsh::lib::search: no match shows message" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  curl() {
    echo '[{"tag_name":"jaml/v0.2.0"}]'
  }
  export -f curl

  argsh::lib::search nonexistent >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "No libraries found matching" stdout
}

@test "argsh::lib::search: curl failure returns error" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  curl() { return 1; }
  export -f curl

  argsh::lib::search >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 1
  contains "failed to query GitHub API" stderr
}

@test "argsh::lib::search: uses GITHUB_TOKEN for auth" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  curl() {
    # Capture all args to verify auth header is passed
    echo "CURL_ARGS: $*" >&2
    echo '[{"tag_name":"jaml/v0.1.0"}]'
  }
  export -f curl

  GITHUB_TOKEN="test-token-123" argsh::lib::search >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "Authorization: token test-token-123" stderr
  contains "jaml \\(0\.1\.0\\)" stdout
}

@test "argsh::main --help lists search subcommand" {
  (argsh::main --help) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "search" stdout
}

@test "argsh::main dispatches search to argsh::lib::search" {
  if [[ -n "${BATS_LOAD:-}" ]]; then set +u; skip "function stubs do not survive minified argsh"; fi
  argsh::lib::search() { echo "dispatched-to-search: $*"; }

  (argsh::main search myfilter) >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "dispatched-to-search: myfilter" stdout
}

@test "e2e: argsh search lists real libraries from GitHub" {
  argsh::lib::search >"${stdout}" 2>"${stderr}" || status=$?

  assert "${status}" -eq 0
  contains "Available libraries:" stdout
  contains "jaml" stdout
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
    source "${BATS_TEST_DIRNAME}/args.sh"
    source "${BATS_TEST_DIRNAME}/trace.sh"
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
    source "${BATS_TEST_DIRNAME}/args.sh"
    source "${BATS_TEST_DIRNAME}/trace.sh"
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
    source "${BATS_TEST_DIRNAME}/args.sh"
    source "${BATS_TEST_DIRNAME}/trace.sh"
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
  # A top-level return or exit in trace.sh ends that script early.
  local _tmp _script
  _tmp="$(mktemp -d)"
  _script="${_tmp}/joined.sh"
  {
    cat "${BATS_TEST_DIRNAME}/trace.sh"
    echo 'echo "after trace.sh"'
  } >"${_script}"

  # Run as a script, as `bash argsh.min.sh` does.
  (
    unset ARGSH_TRACE
    bash "${_script}"
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  contains "after trace.sh" stdout

  # Sourced, as BATS_LOAD=argsh.min.sh does.
  status=0
  (
    unset ARGSH_TRACE
    # shellcheck disable=SC1090
    source "${_script}"
  ) >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  contains "after trace.sh" stdout

  rm -rf "${_tmp}"
}

@test "ARGSH_TRACE: a second source of trace.sh follows the current ARGSH_TRACE" {
  local _tmp _trace
  _tmp="$(mktemp -d)"
  _trace="${_tmp}/trace.md"

  # Unset: only the no-op stubs.
  (
    unset ARGSH_TRACE
    source "${BATS_TEST_DIRNAME}/trace.sh"
    source "${BATS_TEST_DIRNAME}/trace.sh"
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
    source "${BATS_TEST_DIRNAME}/trace.sh"
    __ARGSH_TRACE_STEP=5
    source "${BATS_TEST_DIRNAME}/trace.sh"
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
    source "${BATS_TEST_DIRNAME}/trace.sh"
    unset ARGSH_TRACE
    source "${BATS_TEST_DIRNAME}/trace.sh"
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
    source "${BATS_TEST_DIRNAME}/trace.sh"
    export ARGSH_TRACE="${_trace}"
    source "${BATS_TEST_DIRNAME}/trace.sh"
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
    source "${BATS_TEST_DIRNAME}/trace.sh"
    __argsh_trace_init "Alice"
    unset ARGSH_TRACE
    source "${BATS_TEST_DIRNAME}/trace.sh"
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
    source "${BATS_TEST_DIRNAME}/trace.sh"
    trap 'echo "own exit trap"' EXIT
    trap ': own debug trap' DEBUG
    unset ARGSH_TRACE
    source "${BATS_TEST_DIRNAME}/trace.sh"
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
  env -u ARGSH_TRACE bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" "${_tmp}/chained.md" \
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
  # between the two: the second stop does not turn it off.
  cat >"${_script}" <<'EOF'
[[ "${3:-}" != "on" ]] || set -o functrace
export ARGSH_TRACE="${2}"
source "${1}/trace.sh"
__argsh_trace_init "Alice"
[[ "${3:-}" != "twice" ]] || source "${1}/trace.sh"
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
  for _mode in "off:" "off:twice" "on:on" "on:again"; do
    _want="${_mode%%:*}"
    status=0
    env -u ARGSH_TRACE bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" "${_tmp}/ft.md" "${_mode#*:}" \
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
  # the init and keeps its EXIT trap.
  cat >"${_script}" <<'EOF'
export ARGSH_TRACE="${2}"
source "${1}/trace.sh"
__argsh_trace_init "Alice"
eval "saved_exit_hook() $(declare -f __argsh_trace_exit_hook | tail -n +2)"
__argsh_trace_exit_hook() { echo "cleanup ran"; saved_exit_hook "$@"; }
if [[ "${3:-}" != "exit-only" ]]; then
  eval "saved_debug_hook() $(declare -f __argsh_trace_debug_hook | tail -n +2)"
  __argsh_trace_debug_hook() { debug_calls=$(( ${debug_calls:-0} + 1 )); saved_debug_hook; }
fi
[[ "${3:-}" != "own" ]] || trap '__argsh_trace_exit_hook "$?"' EXIT
unset ARGSH_TRACE
source "${1}/trace.sh"
trap -p DEBUG >"${2}.debug"
trap -p EXIT >"${2}.exit"
wc -l <"${2}" >"${2}.lines"
debug_calls=0
traced() { :; }
traced
echo "debug calls after the stop: ${debug_calls}"
EOF
  for _own in "" "own" "exit-only"; do
    _t="${_tmp}/trace${_own}.md"
    status=0
    env -u ARGSH_TRACE bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" "${_t}" "${_own}" \
      >"${stdout}" 2>"${stderr}" || status=$?
    assert "${status}" -eq 0
    is_empty stderr
    grep -qxF "cleanup ran" "${stdout}"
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
  # it. A source with ARGSH_TRACE unset turns the trace off, so the EXIT
  # hook writes nothing.
  cat >"${_script}" <<'EOF'
export ARGSH_TRACE="${2}"
source "${1}/trace.sh"
__argsh_trace_init "Alice"
trap ': own debug trap' DEBUG
unset -f __argsh_trace_debug_hook
[[ "${3:-}" != "chained" ]] || trap 'echo "cleanup ran"; __argsh_trace_exit_hook $?' EXIT
unset ARGSH_TRACE
source "${1}/trace.sh"
trap -p DEBUG
trap -p EXIT >"${2}.exit"
EOF
  for _mode in "" "chained"; do
    _t="${_tmp}/trace${_mode}.md"
    status=0
    env -u ARGSH_TRACE bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" "${_t}" "${_mode}" \
      >"${stdout}" 2>"${stderr}" || status=$?
    assert "${status}" -eq 0
    is_empty stderr
    grep -qxF "trap -- ': own debug trap' DEBUG" "${stdout}"
    if [[ "${_mode}" == "chained" ]]; then
      grep -qxF "trap -- 'echo \"cleanup ran\"; __argsh_trace_exit_hook \$?' EXIT" "${_t}.exit"
      grep -qxF "cleanup ran" "${stdout}"
    else
      [[ ! -s "${_t}.exit" ]] || {
        echo "the EXIT trap of the init is still set:"; cat "${_t}.exit"; false
      }
    fi
    if grep -q '## Summary' "${_t}"; then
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
    bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" run --name Alice \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  contains "name=Alice" stdout
  contains "end of script" stdout

  status=0
  ARGSH_TRACE="${_tmp}/missing/trace.md" ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" run --bogus \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 2
  contains "unknown flag: --bogus" stderr

  # The trace file goes away after the init: the DEBUG, :usage, :args and
  # EXIT hooks cannot write. They print nothing and keep the exit status.
  status=0
  mkdir "${_tmp}/gone"
  ARGSH_TRACE="${_tmp}/gone/trace.md" REMOVE_DIR="${_tmp}/gone" ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" run --name Alice \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  is_empty stderr
  contains "name=Alice" stdout
  contains "end of script" stdout

  status=0
  mkdir "${_tmp}/gone"
  ARGSH_TRACE="${_tmp}/gone/trace.md" REMOVE_DIR="${_tmp}/gone" ARGSH_BUILTIN=0 \
    bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" run --bogus \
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
    source "${BATS_TEST_DIRNAME}/trace.sh"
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
  local verbose=0
  local -a usage=(
    'run' "Run a command"
  )
  local -a args=(
    'verbose|v:+' "Verbose output"
  )
  :usage "Test CLI" "${@}"
  echo "verbose=${verbose}"
  "${usage[@]}"
}
main "${@}"
EOF

  # :usage sets the flag, in the long and the short form. The help exits
  # with status 0.
  local _flag
  for _flag in --verbose -v; do
    status=0
    env -u ARGSH_TRACE ARGSH_BUILTIN=0 \
      bash -euo pipefail "${_script}" "${BATS_TEST_DIRNAME}" "${_flag}" \
      >"${stdout}" 2>"${stderr}" || status=$?
    assert "${status}" -eq 0
    is_empty stderr
    grep -qxF "verbose=1" "${stdout}" || {
      echo "${_flag}: verbose is not 1"; cat "${stdout}"; false
    }
    contains "Available Commands:" stdout
  done

  rm -rf "${_tmp}"
}

# ---------------------------------------------------------------------------
# argsh.min.sh — the minified CLI
# ---------------------------------------------------------------------------

@test "argsh.min.sh: -h prints the help" {
  # The CI image runs the committed argsh.min.sh as its CLI. If the file
  # ends before its command dispatch, each CI step exits 0 and does nothing.
  ARGSH_NO_AUTO_DOWNLOAD=1 bash "${BATS_TEST_DIRNAME}/../argsh.min.sh" -h \
    >"${stdout}" 2>"${stderr}" || status=$?
  assert "${status}" -eq 0
  contains "Usage:" stdout
  contains "Minify Bash files" stdout
}
