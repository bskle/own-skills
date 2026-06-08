#!/usr/bin/env bash
set -euo pipefail

warn() { echo "警告: $*"; }
fail() { echo "错误: $*"; exit 1; }

is_int() { [[ "$1" =~ ^[0-9]+$ ]]; }
is_bool_like() {
  case "${1,,}" in true|false|1|0|yes|no|on|off) return 0 ;; *) return 1 ;; esac
}
is_abs_path() { [[ "$1" == /* ]]; }

validate_loaded_env() {
  local required_vars=(
    CONTAINER_NAME IMAGE_REPO IMAGE_TAG APP_ENV
    APP_PORT HOST_PORT RUNTIME_DATA_DIR
  )

  local missing=()
  for v in "${required_vars[@]}"; do
    if [ -z "${!v:-}" ]; then
      missing+=("$v")
    fi
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "错误: 缺少必填环境变量:"
    for v in "${missing[@]}"; do echo "  - $v"; done
    exit 1
  fi

  case "${APP_ENV,,}" in
    dev|stg|prd) ;;
    *) fail "APP_ENV 仅支持 dev/stg/prd，当前值: $APP_ENV" ;;
  esac

  for p in APP_PORT HOST_PORT; do
    if ! is_int "${!p}"; then
      fail "$p 必须为整数，当前值: ${!p}"
    fi
  done

  if ! is_abs_path "$RUNTIME_DATA_DIR"; then
    fail "RUNTIME_DATA_DIR 必须为绝对路径，当前值: $RUNTIME_DATA_DIR"
  fi

  if [ ! -d "$RUNTIME_DATA_DIR" ]; then
    mkdir -p "$RUNTIME_DATA_DIR"
    warn "RUNTIME_DATA_DIR 不存在，已自动创建: $RUNTIME_DATA_DIR"
  fi
}

if [ "$#" -lt 1 ]; then
  echo "用法: $0 <env-file> [更多env文件...]"
  exit 2
fi

declare -a checked_files=()
declare -a checked_image_repos=()
declare -a checked_image_tags=()

for f in "$@"; do
  if [ ! -f "$f" ]; then
    fail "env file not found: $f"
  fi

  unset CONTAINER_NAME IMAGE_REPO IMAGE_TAG APP_ENV APP_PORT HOST_PORT RUNTIME_DATA_DIR

  set -a
  # shellcheck disable=SC1090
  source "$f"
  set +a

  validate_loaded_env

  checked_files+=("$f")
  checked_image_repos+=("$IMAGE_REPO")
  checked_image_tags+=("$IMAGE_TAG")
done

if ! docker compose version >/dev/null 2>&1 && ! docker-compose version >/dev/null 2>&1; then
  fail "未检测到 docker compose 或 docker-compose 命令。"
fi

if [ "${#checked_files[@]}" -ge 2 ]; then
  base_file="${checked_files[0]}"
  base_repo="${checked_image_repos[0]}"
  base_tag="${checked_image_tags[0]}"
  for i in "${!checked_files[@]}"; do
    if [ "${checked_image_repos[$i]}" != "$base_repo" ]; then
      fail "IMAGE_REPO 不一致: $base_file=$base_repo, ${checked_files[$i]}=${checked_image_repos[$i]}"
    fi
    if [ "${checked_image_tags[$i]}" != "$base_tag" ]; then
      fail "IMAGE_TAG 不一致: $base_file=$base_tag, ${checked_files[$i]}=${checked_image_tags[$i]}"
    fi
  done
fi

echo "通过: 部署环境预检查通过。"
