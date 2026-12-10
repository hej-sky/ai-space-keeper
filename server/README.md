# AI SpaceKeeper 更新接口服务

自有服务器（`update.spacekeeper.cn`）的更新接口程序。**架构约定：服务器只承担「更新接口」**——提供 `version.json` / `tools.json` 两个配置文件与少量运维 API；**安装包本体不上服务器**，Windows 安装包挂 Gitee/GitHub 发行版，绿色包与 Linux 包走仓库 raw 直链。

## 技术栈

- **Node.js ≥ 18**（原生内置模块：http / fs / path），**零第三方依赖**——不执行 `npm install`，拷贝即用
- 单文件 `server.js`，Windows / Linux 服务器通吃

## 目录结构（部署后）

```
ai-spacekeeper-server/
├─ server.js               # 服务本体（唯一代码文件）
├─ package.json            # 元数据（npm start 可启动）
├─ public/
│  └─ update/
│     ├─ version.json      # 检测更新清单（scripts/publish-server.ps1 生成）
│     └─ tools.json        # 工具库覆盖层（同上）
└─ logs/                   # 可选：--log 参数开启文件日志后自动创建
```

## 快速启动

```bash
node server.js                       # 默认 8080 端口，站点根 ./public
node server.js --port 80             # 指定端口
node server.js --log ./logs          # 开启文件日志
```

详细部署（systemd / nssm / Nginx 反代 / 上传流程 / 校验）见仓库 `docs/服务器部署指南.md`。

## 接口一览

| 方法 | 路径 | 说明 |
|---|---|---|
| GET / HEAD | `/update/version.json` | 检测更新清单（客户端主源；no-cache） |
| GET / HEAD | `/update/tools.json` | 工具库覆盖层 |
| GET | `/api/version` | 版本信息 JSON（附加 serverTime） |
| GET | `/api/tools` | 工具库 JSON |
| GET | `/api/health` | 健康检查（探活/监控） |
| GET | `/` | 服务信息 |
| 其他 | — | 404（本服务只做更新接口） |
