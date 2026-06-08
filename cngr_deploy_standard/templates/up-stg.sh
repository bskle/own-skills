#!/usr/bin/env bash
set -euo pipefail

log_step() { echo; echo "[$1/5] $2"; }
log_info() { echo "  - $1"; }

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="deploy/.env.stg"
COMPOSE_ARGS=(--env-file "$ENV_FILE" -f deploy/docker-compose.yml -f deploy/docker-compose.stg.yml)

log_step 1 "切换至项目目录"
cd "$ROOT_DIR"
log_info "项目目录: $ROOT_DIR"

log_step 2 "预检查并加载 stg 配置"
bash ./deploy/precheck.sh "$ENV_FILE"

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

IMAGE_REF="${IMAGE_REPO}:${IMAGE_TAG}"

log_step 3 "确认当前部署信息"
log_info "环境: $APP_ENV"
log_info "容器名: $CONTAINER_NAME"
log_info "镜像: $IMAGE_REF"
log_info "端口映射: ${HOST_PORT}:${APP_PORT}"
log_info "运行期目录: $RUNTIME_DATA_DIR"

log_step 4 "检查并构建镜像"
if [ "${FORCE_BUILD:-0}" = "1" ]; then
  log_info "检测到 FORCE_BUILD=1，强制重新构建镜像"
  docker compose "${COMPOSE_ARGS[@]}" build
elif docker image inspect "$IMAGE_REF" >/dev/null 2>&1; then
  log_info "本地已存在镜像 $IMAGE_REF，跳过 build"
else
  log_info "本地不存在镜像 $IMAGE_REF，开始构建"
  docker compose "${COMPOSE_ARGS[@]}" build
fi

log_step 5 "启动容器并查看状态"
log_info "正在根据镜像 $IMAGE_REF 启动容器 $CONTAINER_NAME"
docker compose "${COMPOSE_ARGS[@]}" up -d --no-build
docker compose "${COMPOSE_ARGS[@]}" ps
