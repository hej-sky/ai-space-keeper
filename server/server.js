// AI SpaceKeeper 更新接口服务（自有服务器 · 更新接口模式）
// ============================================================
// 职责：只提供「更新接口」——版本清单、工具库覆盖层的读取，以及少量
//       便于运维的 JSON API。安装包本体不上服务器（托管在 Gitee/GitHub
//       发行版与仓库 raw），本服务只吐配置文件。
//
// 运行时：Node.js ≥ 18，零第三方依赖（纯内置模块），Windows/Linux 通吃。
// 启动：  node server.js [--port 8080] [--root ./public] [--log ./logs]
// 反代：  生产环境建议 Nginx 监听 80/443 反代到本服务（见 docs/服务器部署指南.md）
// ============================================================

'use strict';

const http = require('http');
const fs = require('fs');
const path = require('path');

// ---------- 参数解析 ----------
const args = process.argv.slice(2);
function argOf(name, fallback) {
    const i = args.indexOf(name);
    if (i >= 0 && i + 1 < args.length) return args[i + 1];
    const envKey = 'AISK_' + name.replace('--', '').toUpperCase().replace('-', '_');
    if (process.env[envKey]) return process.env[envKey];
    return fallback;
}

const PORT = parseInt(argOf('--port', process.env.PORT || '8080'), 10);
const ROOT = path.resolve(argOf('--root', path.join(__dirname, 'public')));
const LOG_DIR = argOf('--log', ''); // 空则仅输出到控制台

if (!Number.isInteger(PORT) || PORT <= 0 || PORT > 65535) {
    console.error('[启动失败] 端口非法：' + argOf('--port', ''));
    process.exit(1);
}

// ---------- 简易文件日志 ----------
function log(level, msg) {
    const line = `[${new Date().toISOString()}] [${level}] ${msg}`;
    console.log(line);
    if (!LOG_DIR) return;
    try {
        if (!fs.existsSync(LOG_DIR)) fs.mkdirSync(LOG_DIR, { recursive: true });
        fs.appendFileSync(path.join(LOG_DIR, 'server.log'), line + '\n');
    } catch (e) { /* 日志失败不影响服务 */ }
}

// ---------- 工具 ----------
function send(res, status, body, type, extra) {
    const headers = Object.assign({
        'Content-Type': type || 'application/json; charset=utf-8',
        'X-Content-Type-Options': 'nosniff',
        'X-Server': 'ai-spacekeeper-update',
    }, extra || {});
    if (typeof body === 'string') headers['Content-Length'] = Buffer.byteLength(body);
    res.writeHead(status, headers);
    res.end(body);
}

function sendJson(res, status, obj, extra) {
    send(res, status, JSON.stringify(obj, null, 2), 'application/json; charset=utf-8', extra);
}

// 静态读取：仅允许 ROOT 内的白名单相对路径（防目录遍历）
function serveStatic(res, relPath, cacheSeconds) {
    const full = path.normalize(path.join(ROOT, relPath));
    if (!full.startsWith(ROOT)) {                       // 越界拒绝（../ 遍历防护）
        log('warn', '路径越界拒绝：' + relPath);
        return sendJson(res, 403, { error: 'forbidden' });
    }
    fs.readFile(full, (err, data) => {
        if (err) {
            log('warn', '读取失败：' + relPath + ' — ' + (err.code || err.message));
            return sendJson(res, 404, { error: 'not found', path: '/' + relPath.replace(/\\/g, '/') });
        }
        // 配置文件要求客户端每次拿到新鲜数据：短缓存 + 协商
        send(res, 200, data.toString('utf8'), 'application/json; charset=utf-8', {
            'Cache-Control': 'max-age=' + (cacheSeconds || 0) + ', must-revalidate',
        });
        log('info', '200 ' + relPath + ' (' + data.length + 'B)');
    });
}

function readJsonFile(relPath) {
    try {
        return JSON.parse(fs.readFileSync(path.join(ROOT, relPath), 'utf8'));
    } catch (e) {
        return null;
    }
}

const startedAt = Date.now();

// ---------- 路由 ----------
const server = http.createServer((req, res) => {
    const url = new URL(req.url, 'http://localhost');
    const p = url.pathname;
    log('info', req.method + ' ' + p + '  from ' + (req.socket.remoteAddress || '?'));

    // 更新接口（客户端主源，路径行为与静态托管完全兼容）
    if ((p === '/update/version.json' || p === '/update/tools.json') && (req.method === 'GET' || req.method === 'HEAD')) {
        return serveStatic(res, 'update' + p.slice('/update'.length), 0);
    }

    // JSON API：版本信息（附加服务器时间，便于排查检测更新链路）
    if (p === '/api/version' && req.method === 'GET') {
        const m = readJsonFile('update/version.json');
        if (!m) return sendJson(res, 503, { error: 'version.json 未就绪', hint: '先运行 scripts/publish-server.ps1 并上传 update/' });
        return sendJson(res, 200, Object.assign({}, m, { serverTime: new Date().toISOString() }));
    }

    // JSON API：工具库覆盖层
    if (p === '/api/tools' && req.method === 'GET') {
        const t = readJsonFile('update/tools.json');
        if (!t) return sendJson(res, 503, { error: 'tools.json 未就绪' });
        return sendJson(res, 200, t);
    }

    // JSON API：健康检查（运维监控 / 负载均衡探活）
    if (p === '/api/health' && req.method === 'GET') {
        return sendJson(res, 200, {
            ok: true,
            uptimeSeconds: Math.floor((Date.now() - startedAt) / 1000),
            node: process.version,
        });
    }

    // 服务信息（浏览器直接访问站点根时）
    if (p === '/' && (req.method === 'GET' || req.method === 'HEAD')) {
        return sendJson(res, 200, {
            service: 'AI SpaceKeeper 更新接口',
            endpoints: ['/update/version.json', '/update/tools.json', '/api/version', '/api/tools', '/api/health'],
            note: '安装包托管在 Gitee/GitHub 发行版，本服务只提供更新配置',
        });
    }

    // 其余一律 404（本服务只做更新接口，不做通用文件站）
    return sendJson(res, 404, { error: 'not found' });
});

server.listen(PORT, () => {
    log('info', `AI SpaceKeeper 更新接口已启动：http://0.0.0.0:${PORT}（站点根 ${ROOT}）`);
    log('info', '接口：/update/version.json /update/tools.json /api/version /api/tools /api/health');
});

process.on('uncaughtException', (e) => log('error', 'uncaught: ' + (e.stack || e.message)));
process.on('unhandledRejection', (e) => log('error', 'unhandledRejection: ' + e));
