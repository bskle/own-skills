---
name: deploy-standard
description: Use when creating or reviewing deploy/ directories, docker-compose files, Dockerfiles, or deployment README for internal enterprise Python/FastAPI projects. Triggers on setting up container deployment for a new service, standardizing an existing deploy/ folder, or preparing Jenkins handoff materials for ops team.
---

# 容器部署标准化

## Overview

规范企业内部容器化部署的目录结构、文件命名、脚本行为和文档标准。基于 glossary 服务部署方案的最佳实践，补充日志轮转、资源限制、回滚方案等生产必需项。

**适用场景：** Python/FastAPI 单服务容器部署，单人开发维护，镜像经 Harbor 分发，生产由运维通过 Jenkins 发布。

## 目录结构

```
deploy/
├── Dockerfile
├── .dockerignore
├── docker-compose.yml            # 基础服务编排
├── docker-compose.dev.yml        # dev 覆盖
├── docker-compose.stg.yml        # stg 覆盖（147）
├── docker-compose.prd.yml        # prd 覆盖（159）
├── .env.dev / .env.stg / .env.prd
├── precheck.sh                   # 启动前预检查
├── up-dev.sh / up-stg.sh / up-prd.sh
├── check-api.sh                  # 部署后冒烟验证
├── healthcheck.py                # 容器健康检查
└── README.deploy.md
```

## 文件规范

### docker-compose.yml（基础编排）

**只定义服务本体，端口/GPU/重启策略放 overlay。**

必须包含：日志轮转、资源限制、健康检查、网络声明。

```yaml
services:
  myservice:
    container_name: "${CONTAINER_NAME}"
    image: "${IMAGE_REPO}:${IMAGE_TAG}"
    restart: unless-stopped
    environment:
      APP_HOST: ${APP_HOST:-0.0.0.0}
      APP_PORT: ${APP_PORT:-8000}
      TZ: ${TZ:-Asia/Shanghai}
    ports:
      - "${HOST_PORT}:${APP_PORT}"
    volumes:
      - ${RUNTIME_DATA_DIR}:/app/data/runtime
    logging:
      driver: "json-file"
      options:
        max-size: "100m"
        max-file: "3"
    deploy:
      resources:
        limits:
          cpus: "${CPU_LIMIT:-2}"
          memory: "${MEMORY_LIMIT:-4g}"
        reservations:
          cpus: "0.5"
          memory: "512m"
    healthcheck:
      test: ["CMD", "python", "/app/deploy/healthcheck.py"]
      interval: 15s
      timeout: 5s
      retries: 5
      start_period: 20s
    networks:
      - czy-docker-net

networks:
  czy-docker-net:
    external: true
```

### 环境 Overlay 文件

dev：`restart: "no"`，bind mount 业务数据（`:ro`），无 GPU。
stg：`restart: unless-stopped`，GPU 0/1。
prd：`restart: always`，GPU 2/3，生产用 `docker-compose`（独立工具）。

### 环境变量分类

| 分类 | 含义 | 示例 |
|------|------|------|
| 维护变量 | 每次发版可能改 | `IMAGE_TAG` |
| 固定变量 | 项目初期确定 | `HOST_PORT`, `CONTAINER_NAME`, `IMAGE_REPO`, `APP_ENV`, `APP_PORT` |
| 默认变量 | 保留但通常不改 | `REDIS_URL`, `ENABLE_CACHE_SWEEPER` |

**约束：**
- `.env.stg` 与 `.env.prd` 的 `IMAGE_REPO` 必须一致
- `IMAGE_TAG` 与 git tag 一致
- 私密信息不进 `.env.*`，通过宿主机 `/etc/` 目录独立文件注入

### Dockerfile

- 固定基础镜像主版本（`python:3.10-slim`），禁止 `latest`
- 必须设 `PYTHONDONTWRITEBYTECODE=1` `PYTHONUNBUFFERED=1`
- 用 `uv sync --frozen --no-dev`
- 生产镜像以非 root 用户运行

```dockerfile
FROM python:3.10-slim

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1
ENV UV_LINK_MODE=copy
ENV APP_HOST=0.0.0.0
ENV APP_PORT=8000

WORKDIR /app
RUN pip install --no-cache-dir uv==0.9.10

COPY pyproject.toml uv.lock README.md /app/
COPY backend /app/backend
COPY deploy/healthcheck.py /app/deploy/healthcheck.py

RUN mkdir -p /app/data/runtime
RUN uv sync --frozen --no-dev

RUN useradd --create-home appuser && chown -R appuser:appuser /app
USER appuser

EXPOSE 8000
CMD ["sh", "-lc", "uv run --no-sync uvicorn backend.wsgi:app --host ${APP_HOST:-0.0.0.0} --port ${APP_PORT:-8000}"]
```

### .dockerignore

```dockerignore
__pycache__/
*.py[cod]
.venv/
*.egg-info/
.git/
.gitignore
.vscode/
.idea/
.DS_Store
Thumbs.db
*.tmp
*.log
data/runtime/
```

### precheck.sh

必须校验：必填变量非空、`APP_ENV ∈ {dev, stg, prd}`、端口为整数、路径为绝对路径、多 env 文件时 IMAGE_REPO/TAG 一致。

模板：[templates/precheck.sh](templates/precheck.sh)

### up-*.sh

每种环境一个脚本，结构统一：进根目录 → precheck → 显示部署信息 → 构建/拉取 → up → ps。

- **dev**：直接 build + up
- **stg**：本地有镜像则跳过 build，`FORCE_BUILD=1` 强制重建
- **prd**：从 Harbor pull + up，使用 `docker-compose`（独立工具）

模板：[templates/up-stg.sh](templates/up-stg.sh)

### check-api.sh

部署后用 curl 验证核心接口（HTTP 200 + JSON 返回）。最少覆盖 `/health` + 2~3 个业务接口。

### healthcheck.py

独立脚本，`urllib` 调 `http://127.0.0.1:${APP_PORT}/health`，HTTP 200 返回 0。

---

## README.deploy.md 模板

```markdown
# 部署说明

## 服务器
| 服务器 | 配置 | 内网 IP |
|--------|------|---------|
| 测试 | stg, 147 | 10.110.13.147 |
| 生产 | prd, 159 | 10.110.10.159 |

## 文件说明
[表格：文件名、用途、说明]

## 环境变量
### 维护变量
### 固定变量
### 默认变量

## 部署流程
### 发布上线
1. 147 build → up → 验证 → push Harbor
2. 147 从 Harbor pull 再验证
3. 159 pull + up → 验证
4. 提交 Jenkins

### 回滚
1. `docker images | grep <service>` 查可用版本
2. 改 `.env.prd` 的 `IMAGE_TAG` 为目标版本
3. Jenkins 重跑 prd 部署
4. 验证服务恢复

### 提交 Jenkins
**stg 远程 shell：**
cd /项目目录/<service>
./deploy/up-stg.sh
docker compose --env-file deploy/.env.stg -f deploy/docker-compose.yml push
docker compose --env-file deploy/.env.stg -f deploy/docker-compose.yml pull
docker compose --env-file deploy/.env.stg -f deploy/docker-compose.yml up -d
docker compose --env-file deploy/.env.stg -f deploy/docker-compose.yml ps

**prd 远程 shell：**
cd /项目目录/<service>
./deploy/up-prd.sh

### 维护命令
[进入容器执行的运维命令]
```

---

## 检查清单

新建 deploy/ 或部署前逐项确认：

- [ ] `docker-compose.yml` 含 `logging`（json-file + max-size + max-file）
- [ ] `docker-compose.yml` 含 `deploy.resources.limits`（CPU + Memory）
- [ ] `.dockerignore` 存在且排除了 `.venv/` `.git/` `__pycache__/`
- [ ] `Dockerfile` 基础镜像有主版本号，非 `latest`
- [ ] `Dockerfile` 最终以非 root 用户运行
- [ ] `.env.*` 按 dev/stg/prd 三环境各一份
- [ ] `precheck.sh` 校验变量类型（int/bool/path/枚举值）
- [ ] `up-*.sh` 三种环境各一份
- [ ] `check-api.sh` 覆盖 `/health` + 核心业务接口
- [ ] `healthcheck.py` 存在且 compose 中引用
- [ ] `README.deploy.md` 含：文件说明、变量分类表、部署流程、回滚方案、Jenkins 片段
- [ ] `IMAGE_REPO` 在 stg 和 prd 中一致
- [ ] 私密信息不进 `.env.*`

## 常见遗漏

| 遗漏 | 后果 | 预防 |
|------|------|------|
| 未配日志轮转 | 磁盘写爆 | compose 必加 `logging` |
| 未设资源限制 | OOM 影响整机 | compose 必加 `deploy.resources.limits` |
| 无 `.dockerignore` | build context 过大 | 创建 deploy/ 时一起创建 |
| 无回滚方案 | 事故时无法快速恢复 | README 必写回滚步骤 |
| prd 用 `docker compose` | 生产命令报错 | 确认 `docker-compose version` |
| `IMAGE_TAG` 用 `latest` | 无法追溯版本 | 使用 git tag 或版本号+SHA |
