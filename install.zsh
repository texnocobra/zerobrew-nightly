#!/usr/bin/env zsh
# Install or update zerobrew from the nightly builds published by this repo.
#
# Usage:
#   install.zsh                 # newest build of upstream main
#   install.zsh <full-sha>      # build of a specific upstream commit
#
# Remote:
#   curl -fsSL https://raw.githubusercontent.com/texnocobra/zerobrew-nightly/master/install.zsh | zsh -s -- [<full-sha>]
#
# Layout (values already exported in the environment win):
#   binaries     ${ZEROBREW_BIN:-~/.local/bin}/{zb,zbx,zb-brew}
#   zb data dir  ${ZEROBREW_DIR:-${XDG_DATA_HOME}/zerobrew}   (upstream default ~/.zerobrew is not XDG)
#   root/prefix  ${ZEROBREW_ROOT:-/opt/zerobrew}
# Shell rc files are never modified.

setopt ERR_EXIT NO_UNSET PIPE_FAIL

readonly NIGHTLY_REPO="texnocobra/zerobrew-nightly"
readonly -a BINARIES=(zb zbx zb-brew)

export ZEROBREW_ROOT="${ZEROBREW_ROOT:-/opt/zerobrew}"
export ZEROBREW_PREFIX="${ZEROBREW_PREFIX:-${ZEROBREW_ROOT}}"
# Exported, not just used locally: zb init falls back to ~/.zerobrew and ~/.zerobrew/bin otherwise
export ZEROBREW_DIR="${ZEROBREW_DIR:-${XDG_DATA_HOME:-${HOME}/.local/share}/zerobrew}"
export ZEROBREW_BIN="${ZEROBREW_BIN:-${HOME}/.local/bin}"
readonly BIN_DIR="${ZEROBREW_BIN}"

# Global on purpose: a function-scoped EXIT trap in zsh runs after the function's locals are gone
typeset -g _tmp_dir=""

cleanup() {
  if [[ -n "${_tmp_dir}" ]]; then
    rm -rf "${_tmp_dir}"
  fi
}

usage() {
  print -r -- "Usage: install.zsh [<full-40-char-upstream-sha>]"
}

check_platform() {
  # Only darwin-arm64 is built; under Rosetta uname -m reports x86_64 and is rejected too
  if [[ "$(uname -s)" != "Darwin" || "$(uname -m)" != "arm64" ]]; then
    print -u2 "Only macOS arm64 builds are published"
    return 1
  fi
}

release_url() {
  local sha="$1"
  if [[ -z "${sha}" ]]; then
    # Works because the workflow publishes regular releases and marks only tip builds as Latest
    print -r -- "https://github.com/${NIGHTLY_REPO}/releases/latest/download"
  else
    print -r -- "https://github.com/${NIGHTLY_REPO}/releases/download/main-${sha}"
  fi
}

download_and_install() {
  local url="$1"
  local tmp_dir="$2"
  local bin

  for bin in "${BINARIES[@]}"; do
    curl -fsSL -o "${tmp_dir}/${bin}-darwin-arm64" "${url}/${bin}-darwin-arm64"
  done
  curl -fsSL -o "${tmp_dir}/SHA256SUMS" "${url}/SHA256SUMS"

  # Guards against a corrupted or partial download before anything is replaced
  ( cd "${tmp_dir}" && shasum -a 256 -c SHA256SUMS )

  mkdir -p "${BIN_DIR}"
  for bin in "${BINARIES[@]}"; do
    install -m 755 "${tmp_dir}/${bin}-darwin-arm64" "${BIN_DIR}/${bin}"
  done
}

prepare_prefix() {
  [[ -d "${ZEROBREW_PREFIX}" ]] && return 0
  # Owned by the user (group admin, like /opt/homebrew) so zb never needs sudo afterwards
  sudo install -d -o "${USER}" -g admin "${ZEROBREW_PREFIX}"
}

init_zerobrew() {
  # Root == prefix on macOS, so the dir exists already; db/ is what init creates
  [[ -d "${ZEROBREW_ROOT}/db" ]] && return 0
  "${BIN_DIR}/zb" init --no-modify-path
}

report() {
  "${BIN_DIR}/zb" --version
  local dir
  for dir in "${BIN_DIR}" "${ZEROBREW_PREFIX}/bin" "${ZEROBREW_PREFIX}/sbin"; do
    if (( ! ${path[(Ie)${dir}]} )); then
      print -u2 "Note: ${dir} is not in PATH"
    fi
  done
}

main() {
  local sha=""

  case $# in
    0) ;;
    1)
      if [[ "$1" == "-h" || "$1" == "--help" ]]; then
        usage
        return 0
      fi
      if [[ ! "$1" =~ '^[0-9a-f]{40}$' ]]; then
        print -u2 "Expected a full 40-char commit sha, got: $1"
        usage >&2
        return 1
      fi
      sha="$1"
      ;;
    *)
      usage >&2
      return 1
      ;;
  esac

  check_platform

  _tmp_dir="$(mktemp -d)"

  download_and_install "$(release_url "${sha}")" "${_tmp_dir}"
  prepare_prefix
  init_zerobrew
  report
}

# Top-level traps: cleanup on any exit (incl[118;1:3u. ERR_EXIT); signals are turned into an exit
trap cleanup EXIT
trap 'exit 130' INT TERM

main "$@"
