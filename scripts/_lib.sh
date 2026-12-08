#!/usr/bin/env bash
# 共通ユーティリティ。source 専用

bm::mask_secret() {
  local value="${1:-}"
  [ -z "${value}" ] && return 0
  printf '::add-mask::%s\n' "${value}"
}

# step output を書き込む。値に改行が含まれる場合は heredoc 形式で安全に出力
bm::set_output() {
  local name="${1:?output name required}"
  shift
  local value="${*:-}"
  if [[ "${value}" == *$'\n'* ]]; then
    local delim
    delim="BM_EOF_$(date +%s)_${RANDOM}"
    {
      printf '%s<<%s\n' "${name}" "${delim}"
      printf '%s\n' "${value}"
      printf '%s\n' "${delim}"
    } >> "${GITHUB_OUTPUT:?GITHUB_OUTPUT not set}"
  else
    printf '%s=%s\n' "${name}" "${value}" >> "${GITHUB_OUTPUT:?GITHUB_OUTPUT not set}"
  fi
}

bm::log_group_start() { printf '::group::%s\n' "${1:-}"; }
bm::log_group_end()   { printf '::endgroup::\n'; }

# install 済み @basemachina/cli のバージョンを stdout に返す。判定できなければ空文字。
# node の module 解決は cwd 基準のため、呼び出し側 (working-directory 配下) の node_modules を見る。
# BM_CLI_VERSION はテストや特殊な install 構成向けのオーバーライドフック（BM_CLI_COMMAND と同様の位置づけ）。
bm::installed_cli_version() {
  if [ -n "${BM_CLI_VERSION:-}" ]; then
    printf '%s' "${BM_CLI_VERSION}"
    return 0
  fi
  if ! command -v node >/dev/null 2>&1; then
    return 0
  fi
  node -e "try { process.stdout.write(require('@basemachina/cli/package.json').version) } catch (e) { process.exit(0) }" 2>/dev/null
}

# major.minor.patch を数値として比較し、第 1 引数が第 2 引数より小さければ真を返す。
# prerelease サフィックスの除去は呼び出し側の責務
bm::version_lt() {
  local v1="${1:?version required}"
  local v2="${2:?version required}"
  local -a a b
  IFS='.' read -ra a <<< "${v1}"
  IFS='.' read -ra b <<< "${v2}"
  local i n1 n2
  for i in 0 1 2; do
    n1="${a[i]:-0}"
    n2="${b[i]:-0}"
    if (( 10#${n1} < 10#${n2} )); then
      return 0
    elif (( 10#${n1} > 10#${n2} )); then
      return 1
    fi
  done
  return 1
}

# install 済み @basemachina/cli が min_version 以上かを検証する。古ければエラーを出して 1 を返す。
# label は機能名で、メッセージ中に埋め込む (例: "pin-version input")。
# prerelease は比較できないため notice を出して通し、バージョンを判定できない場合も warning を出して通す
bm::require_cli_version() {
  local min_version="${1:?min version required}"
  local label="${2:?label required}"
  local installed
  installed="$(bm::installed_cli_version)"
  case "${installed}" in
    "")
      echo "::warning::install 済み @basemachina/cli のバージョンを判定できなかったため、${label} の事前検証をスキップします" >&2
      ;;
    *-*)
      echo "::notice::install 済み @basemachina/cli は prerelease バージョン (${installed}) のため、${label} の事前検証をスキップします" >&2
      ;;
    *)
      if bm::version_lt "${installed}" "${min_version}"; then
        echo "::error::${label} には @basemachina/cli ${min_version} 以降が必要です (install 済みバージョン: ${installed})" >&2
        return 1
      fi
      ;;
  esac
  return 0
}

# CLI 出力から PR コメント body を生成し、Step Summary に全文を追記する。
# CLI は <details> やコードフェンスを含む形で出力を整形済みのため、Action 側で装飾を被せるとネストが壊れる。
# そのまま貼り付け、65535 文字制限を避けるため 60000 バイトで truncate する
bm::write_comment_and_summary() {
  local output_file="${1:?output file required}"
  local comment_file="${2:?comment file required}"
  {
    head -c 60000 "${output_file}"
    if [ "$(wc -c < "${output_file}")" -gt 60000 ]; then
      printf '\n\n... (truncated, see Step Summary for full output)\n'
    fi
  } > "${comment_file}"

  # Step Summary には全文を出力。AI エージェントによる調査を容易にする
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    cat "${output_file}" >> "${GITHUB_STEP_SUMMARY}"
  fi
}

# dry-run / apply と、モノレポでの複数プロジェクトの sticky-comment を識別するため、
# 実行モード・environment・working-directory のハッシュからデフォルトタグを算出する。
# prefix は呼び出し元の Action ごとに分けて、sync と apply のコメントが混線しないようにする
bm::default_comment_tag() {
  local mode="${1:-apply}"
  local env_label="${2:-dev}"
  local cwd="${3:-.}"
  local prefix="${4:-bm-sync}"
  local hash
  hash=$(printf '%s' "${cwd}" | shasum -a 256 | cut -c1-8)
  printf '%s:%s:%s:%s' "${prefix}" "${mode}" "${env_label}" "${hash}"
}
