#!/usr/bin/env bash
# 意図的に `-e` を外す: bm sync の exit code を変数に捕捉して step output に渡すため
set -uo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=./_lib.sh
source "$(dirname "$0")/_lib.sh"

# --pin-version が @basemachina/cli に実装された最小バージョン
PIN_VERSION_MIN_CLI_VERSION="1.5.0"

case "${INPUT_DRY:-auto}" in
  auto|true|false) ;;
  *)
    echo "::error::dry input は 'auto' / 'true' / 'false' のいずれかを指定してください (指定値: ${INPUT_DRY})" >&2
    exit 1
    ;;
esac

case "${INPUT_WITH_DISABLE:-false}" in
  true|false) ;;
  *)
    echo "::error::with-disable input は 'true' / 'false' のいずれかを指定してください (指定値: ${INPUT_WITH_DISABLE})" >&2
    exit 1
    ;;
esac

case "${INPUT_PIN_VERSION:-false}" in
  true|false) ;;
  *)
    echo "::error::pin-version input は 'true' / 'false' のいずれかを指定してください (指定値: ${INPUT_PIN_VERSION})" >&2
    exit 1
    ;;
esac

if [ -n "${INPUT_FROM:-}" ] && [ -z "${INPUT_ENVIRONMENT_ID:-}" ]; then
  echo "::error::from input は environment-id 指定時のみ使用できます" >&2
  exit 1
fi

if [ "${INPUT_PIN_VERSION:-false}" = "true" ] && [ -z "${INPUT_ENVIRONMENT_ID:-}" ]; then
  echo "::error::pin-version input は environment-id 指定時のみ使用できます" >&2
  exit 1
fi

if [ -n "${INPUT_FROM:-}" ] && [ "${INPUT_FROM}" = "${INPUT_ENVIRONMENT_ID:-}" ]; then
  echo "::error::from input は environment-id と異なる環境 ID を指定してください" >&2
  exit 1
fi

# --pin-version は @basemachina/cli 1.5.0 未満では unknown flag エラーになり原因が分かりにくいため、
# bm sync を呼ぶ前に install 済みバージョンを検証する
if [ "${INPUT_PIN_VERSION:-false}" = "true" ]; then
  bm::require_cli_version "${PIN_VERSION_MIN_CLI_VERSION}" "pin-version input" || exit 1
fi

# CLI の現仕様で environment ID は positional 引数
args=("sync")
sync_mode="apply"

if [ -n "${INPUT_ENVIRONMENT_ID:-}" ]; then
  args+=("${INPUT_ENVIRONMENT_ID}")
fi

if [ -n "${INPUT_FROM:-}" ]; then
  args+=(--from "${INPUT_FROM}")
fi

if [ "${INPUT_WITH_DISABLE:-false}" = "true" ]; then
  args+=(--with-disable)
fi

if [ "${INPUT_PIN_VERSION:-false}" = "true" ]; then
  args+=(--pin-version)
fi

case "${INPUT_DRY:-auto}" in
  true)
    args+=(--dry)
    sync_mode="dry"
    ;;
  false)
    ;;
  auto)
    if [ "${GITHUB_EVENT_NAME:-}" = "pull_request" ]; then
      args+=(--dry)
      sync_mode="dry"
    fi
    ;;
esac

# 呼び出し側が事前に install した node_modules 配下の CLI を実行する。
# `--no-install` で npm registry への暗黙 fallback を禁止し、
# 利用するバージョンを呼び出し側の package.json に固定させる。
# BM_CLI_COMMAND はテストで mock CLI を差し込むためのフック。
cli_cmd="${BM_CLI_COMMAND:-npx --no-install @basemachina/cli}"

output_file="bm-sync-output.txt"
bm::log_group_start "bm ${args[*]}"
set +e
# cli_cmd は "npx --yes @basemachina/cli@latest" のように複数トークンを含む文字列として
# 保持するため、意図的に word-split させる
# shellcheck disable=SC2086
${cli_cmd} "${args[@]}" 2>&1 | tee "${output_file}"
exit_code=${PIPESTATUS[0]}
set -e
bm::log_group_end

comment_file="bm-sync-output.md"
bm::write_comment_and_summary "${output_file}" "${comment_file}"

# dry-run と apply、および同一 PR 内で複数 job が本 Action を呼ぶケースで
# sticky-comment が混線しないよう、実行モード + environment + working-directory から識別 tag を算出する
env_label="${INPUT_ENVIRONMENT_ID:-dev}"
tag=$(bm::default_comment_tag "${sync_mode}" "${env_label}" "${PWD}")

bm::set_output "exit_code" "${exit_code}"
bm::set_output "comment_tag" "${tag}"

# run.sh 自体は常に 0 で終了。失敗伝播は action.yml の最終 step が担当する
exit 0
