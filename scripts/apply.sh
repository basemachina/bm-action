#!/usr/bin/env bash
# 意図的に `-e` を外す: bm beta apply の exit code を変数に捕捉して step output に渡すため
set -uo pipefail

# shellcheck source-path=SCRIPTDIR
# shellcheck source=./_lib.sh
source "$(dirname "$0")/_lib.sh"

# bm beta apply が実装された @basemachina/cli の最小バージョン
APPLY_MIN_CLI_VERSION="1.12.0"

# CLI が beta を外して `bm apply` に昇格したら、ここだけ ("apply") に変更する
apply_subcommand=("beta" "apply")

if [ -z "${INPUT_ENVIRONMENT_ID:-}" ]; then
  echo "::error::environment-id input は必須です" >&2
  exit 1
fi

case "${INPUT_DRY:-auto}" in
  auto|true|false) ;;
  *)
    echo "::error::dry input は 'auto' / 'true' / 'false' のいずれかを指定してください (指定値: ${INPUT_DRY})" >&2
    exit 1
    ;;
esac

case "${INPUT_WITH_SHARED:-false}" in
  true|false) ;;
  *)
    echo "::error::with-shared input は 'true' / 'false' のいずれかを指定してください (指定値: ${INPUT_WITH_SHARED})" >&2
    exit 1
    ;;
esac

# CLI は前後に空白を含む ref を拒否する。CLI のエラーより先に原因が分かるようここで検証する
if [ -n "${INPUT_REF:-}" ] && [[ "${INPUT_REF}" =~ ^[[:space:]]|[[:space:]]$ ]]; then
  echo "::error::ref input の前後に空白を含めないでください (指定値: '${INPUT_REF}')" >&2
  exit 1
fi

bm::require_cli_version "${APPLY_MIN_CLI_VERSION}" "apply action" || exit 1

args=("${apply_subcommand[@]}" "${INPUT_ENVIRONMENT_ID}")
apply_mode="apply"

if [ -n "${INPUT_CONFIG:-}" ]; then
  args+=(--config "${INPUT_CONFIG}")
fi

if [ -n "${INPUT_REF:-}" ]; then
  args+=(--ref "${INPUT_REF}")
fi

if [ "${INPUT_WITH_SHARED:-false}" = "true" ]; then
  args+=(--with-shared)
fi

case "${INPUT_DRY:-auto}" in
  true)
    args+=(--dry)
    apply_mode="dry"
    ;;
  false)
    ;;
  auto)
    if [ "${GITHUB_EVENT_NAME:-}" = "pull_request" ]; then
      args+=(--dry)
      apply_mode="dry"
    fi
    ;;
esac

# 呼び出し側が事前に install した node_modules 配下の CLI を実行する。
# `--no-install` で npm registry への暗黙 fallback を禁止し、
# 利用するバージョンを呼び出し側の package.json に固定させる。
# BM_CLI_COMMAND はテストで mock CLI を差し込むためのフック。
cli_cmd="${BM_CLI_COMMAND:-npx --no-install @basemachina/cli}"

output_file="bm-apply-output.txt"
bm::log_group_start "bm ${args[*]}"
set +e
# cli_cmd は "npx --yes @basemachina/cli@latest" のように複数トークンを含む文字列として
# 保持するため、意図的に word-split させる
# shellcheck disable=SC2086
${cli_cmd} "${args[@]}" 2>&1 | tee "${output_file}"
exit_code=${PIPESTATUS[0]}
set -e
bm::log_group_end

comment_file="bm-apply-output.md"
bm::write_comment_and_summary "${output_file}" "${comment_file}"

# dry-run と apply、および同一 PR 内で複数 job が本 Action を呼ぶケースで
# sticky-comment が混線しないよう、実行モード + environment + working-directory から識別 tag を算出する
tag=$(bm::default_comment_tag "${apply_mode}" "${INPUT_ENVIRONMENT_ID}" "${PWD}" "bm-apply")

bm::set_output "exit_code" "${exit_code}"
bm::set_output "comment_tag" "${tag}"

# apply.sh 自体は常に 0 で終了。失敗伝播は apply/action.yml の最終 step が担当する
exit 0
