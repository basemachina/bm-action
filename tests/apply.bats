#!/usr/bin/env bats

load 'helpers/common'

setup() {
  setup_common
  export INPUT_ENVIRONMENT_ID="env-x"
  export INPUT_CONFIG=""
  export INPUT_DRY="auto"
  export INPUT_REF=""
  export INPUT_WITH_SHARED="false"
  export GITHUB_EVENT_NAME="push"
  export BM_MOCK_CALL_LOG="${BATS_TEST_TMPDIR}/mock-call.log"
  cd "${BATS_TEST_TMPDIR}"
}

@test "environment-id 未指定ならエラー" {
  export INPUT_ENVIRONMENT_ID=""
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"environment-id input は必須です"* ]]
}

@test "dry に invalid 値を指定するとエラー" {
  export INPUT_DRY="invalid"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"dry input は 'auto' / 'true' / 'false'"* ]]
}

@test "with-shared に invalid 値を指定するとエラー" {
  export INPUT_WITH_SHARED="invalid"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"with-shared input は 'true' / 'false'"* ]]
}

@test "ref の前後に空白があるとエラー" {
  export INPUT_REF=" main"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"ref input の前後に空白を含めないでください"* ]]

  export INPUT_REF="main "
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"ref input の前後に空白を含めないでください"* ]]
}

@test "基本の引数は beta apply <environment-id>" {
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" == *"args: beta apply env-x"* ]]
  [[ "$output" != *"--dry"* ]]
  [[ "$output" != *"--config"* ]]
  [[ "$output" != *"--ref"* ]]
  [[ "$output" != *"--with-shared"* ]]
}

@test "pull_request event かつ dry=auto で --dry が付く" {
  export GITHUB_EVENT_NAME="pull_request"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" == *"--dry"* ]]
}

@test "push event かつ dry=auto で --dry が付かない" {
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" != *"--dry"* ]]
}

@test "dry=true は push でも --dry が付く" {
  export INPUT_DRY="true"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" == *"--dry"* ]]
}

@test "dry=false は pull_request でも --dry が付かない" {
  export GITHUB_EVENT_NAME="pull_request"
  export INPUT_DRY="false"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" != *"--dry"* ]]
}

@test "config 指定で --config が付く" {
  export INPUT_CONFIG="custom/basemachina.config.ts"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" == *"--config custom/basemachina.config.ts"* ]]
}

@test "ref 指定で --ref が付く" {
  export INPUT_REF="refs/heads/main"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" == *"--ref refs/heads/main"* ]]
}

@test "with-shared=true で --with-shared が付く" {
  export INPUT_WITH_SHARED="true"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" == *"--with-shared"* ]]
}

@test "log group title は実行コマンド相当になる" {
  export INPUT_DRY="true"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::group::bm beta apply env-x --dry"* ]]
}

@test "install 済み CLI が 1.12.0 未満ならエラー" {
  export BM_CLI_VERSION="1.11.9"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"apply action には @basemachina/cli 1.12.0 以降が必要です"* ]]
  [[ "$output" == *"1.11.9"* ]]
  [ ! -f "${BM_MOCK_CALL_LOG}" ]
}

@test "install 済み CLI が 1.12.0 なら通る" {
  export BM_CLI_VERSION="1.12.0"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" == *"args: beta apply env-x"* ]]
}

@test "install 済み CLI が prerelease バージョンなら notice を出して通る" {
  export BM_CLI_VERSION="0.0.1-dev.20260803034543.gf8c0f86"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::notice::"* ]]
  [[ "$output" == *"prerelease"* ]]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" == *"args: beta apply env-x"* ]]
}

@test "install 済み CLI のバージョンが判定できなければ warning を出して通る" {
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning::"* ]]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" == *"args: beta apply env-x"* ]]
}

@test "bm beta apply 失敗時も apply.sh 自体は 0 で返り exit_code output に値が入る" {
  export BM_MOCK_EXIT_CODE=1
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${GITHUB_OUTPUT}"
  [[ "$output" == *"exit_code=1"* ]]
}

@test "成功時は exit_code=0 が output に入る" {
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${GITHUB_OUTPUT}"
  [[ "$output" == *"exit_code=0"* ]]
}

@test "出力ファイルは bm-apply-output.txt / bm-apply-output.md に書かれる" {
  export BM_MOCK_OUTPUT="apply result"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat bm-apply-output.txt
  [[ "$output" == *"apply result"* ]]
  run cat bm-apply-output.md
  [[ "$output" == *"apply result"* ]]
  [ ! -f bm-sync-output.txt ]
  [ ! -f bm-sync-output.md ]
}

@test "comment_tag は bm-apply prefix と環境 ID とディレクトリハッシュから算出される" {
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${GITHUB_OUTPUT}"
  [[ "$output" == *"comment_tag=bm-apply:apply:env-x:"* ]]
}

@test "dry-run の comment_tag は apply と別 header になる" {
  export INPUT_DRY="true"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${GITHUB_OUTPUT}"
  [[ "$output" == *"comment_tag=bm-apply:dry:env-x:"* ]]
}

@test "service-account-email を設定すると BM_SERVICE_ACCOUNT_EMAIL が CLI に伝播する" {
  export BM_SERVICE_ACCOUNT_EMAIL="sa@example.com"
  run "${PROJECT_ROOT}/scripts/apply.sh"
  [ "$status" -eq 0 ]
  run cat "${BM_MOCK_CALL_LOG}"
  [[ "$output" == *"env.BM_SERVICE_ACCOUNT_EMAIL=sa@example.com"* ]]
}
