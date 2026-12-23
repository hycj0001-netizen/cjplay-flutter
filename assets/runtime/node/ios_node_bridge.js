'use strict';
// [cjplay fork] iOS 进程内 NodeMobile 启动包装。
//
// 在同一个 Node 里加载 LaiCuiBa 的 js_site_host.js（TVBox `.js` 站点的行-JSON
// 宿主：init/homeContent/categoryContent/detailContent/searchContent/playerContent），
// 但 iOS 上没有桌面 node.exe 的 stdin/stdout 管道，所以把协议搬到 loopback
// TCP：Dart（lib/services/ios_node_runtime.dart）连 127.0.0.1:port 发一行请求
// JSON，收一行应答 JSON。js_site_host.js 本身不改：
//   * process.stdin 换成内存 PassThrough（readline 仍从它建接口）；
//   * 拦截 fs.writeSync(1, …)：js_site_host.js 的 reply() 用它直写协议行，
//     这里把它们交给当前等待的 TCP 连接；源里的 console.log 走 stderr（fd 2）
//     不受影响；
//   * 监听成功后把端口写进 argv[2] 指定的文件，Dart 轮询该文件。
//
// argv: ["node", ios_node_bridge.js, <port file>, <dataDir>,
//        <catControlPort>, <catToken>, <catTmpDir>]
// 后三个参数让同一个 Node 进程里再 require LaiCuiBa 的 cat_host.js（猫源宿主：
// 每源一个 worker_threads Worker，fastify/HTTP 源服务器 + 127.0.0.1 控制口
// /ping /load /unload，带 x-token）。NodeMobile 一个进程只能启动一次，所以
// TVBox `.js` 站点（js_site_host）与猫源（cat_host）必须共用这次 Node 启动。
const fs = require('fs');
const net = require('net');
const path = require('path');
const { PassThrough } = require('stream');

const HERE = __dirname;
const PORT_FILE = process.argv[2];
const DATA_DIR = process.argv[3] || process.env.LCB_JS_DATA || path.join(HERE, 'data');
process.env.LCB_JS_DATA = DATA_DIR;
try { fs.mkdirSync(DATA_DIR, { recursive: true }); } catch (e) {}

// 1) stdin：js_site_host.js 加载时会对 process.stdin 建 readline 接口。
const stdin = new PassThrough();
try {
  Object.defineProperty(process, 'stdin', { value: stdin, configurable: true });
} catch (e) {
  try { process.stdin = stdin; } catch (e2) {}
}

// 2) 协议输出：reply() 用 fs.writeSync(1, line) 直写 fd 1。require 之前替换
//    fs.writeSync，fd 1 的写入按行交给等待中的 TCP 连接，其它 fd 原样透传。
const realWriteSync = fs.writeSync.bind(fs);
let waiting = null;
let outBuffer = '';

function onProtocolLine(line) {
  if (waiting) {
    const deliver = waiting;
    waiting = null;
    deliver(line);
  }
}

fs.writeSync = function (fd, data, ...rest) {
  if (Number(fd) !== 1) return realWriteSync(fd, data, ...rest);
  const text = typeof data === 'string'
    ? data
    : Buffer.from(data.buffer || data, data.byteOffset || 0, data.byteLength || undefined).toString('utf8');
  outBuffer += text;
  let idx;
  while ((idx = outBuffer.indexOf('\n')) >= 0) {
    const line = outBuffer.slice(0, idx);
    outBuffer = outBuffer.slice(idx + 1);
    if (line.trim()) onProtocolLine(line);
  }
  return Buffer.byteLength(text);
};

// 3) 加载真正的宿主。它读取 process.argv[1]（默认数据目录回退）与 LCB_JS_DATA。
const hostScript = path.join(HERE, 'js_site_host.js');
process.argv[1] = hostScript;
try {
  require(hostScript);
} catch (e) {
  try { fs.writeFileSync(PORT_FILE + '.error', String((e && e.stack) || e)); } catch (e2) {}
  throw e;
}

// 3b) 猫源宿主：cat_host.js 从 process.argv.slice(2) 取
//     [controlPort, token, tmpDir, watch, messagePort]。临时替换 argv 后 require，
//     让它把控制口开在 Dart 预先分配的 127.0.0.1:catPort。它的失败只记录到
//     `<portFile>.cat_error`，不拖垮同进程的 `.js` 站点宿主。
const CAT_PORT = Number(process.argv[4]) || 0;
const CAT_TOKEN = process.argv[5] || '';
const CAT_TMP = process.argv[6] || DATA_DIR;
if (CAT_PORT > 0) {
  const savedArgv = process.argv;
  process.argv = [
    savedArgv[0] || 'node',
    path.join(HERE, 'cat_host.js'),
    String(CAT_PORT),
    CAT_TOKEN,
    CAT_TMP,
    '0',
    '0',
  ];
  try {
    try { fs.mkdirSync(CAT_TMP, { recursive: true }); } catch (e) {}
    require(path.join(HERE, 'cat_host.js'));
  } catch (e) {
    try { fs.writeFileSync(PORT_FILE + '.cat_error', String((e && e.stack) || e)); } catch (e2) {}
  } finally {
    process.argv = savedArgv;
  }
}

// 4) TCP 行协议。chain 保证一次只有一个请求进入宿主、应答与连接一一对应。
let chain = Promise.resolve();
const server = net.createServer((sock) => {
  sock.setEncoding('utf8');
  let buffer = '';
  sock.on('data', (chunk) => {
    buffer += chunk;
    let idx;
    while ((idx = buffer.indexOf('\n')) >= 0) {
      const line = buffer.slice(0, idx).trim();
      buffer = buffer.slice(idx + 1);
      if (!line) continue;
      chain = chain.then(() => new Promise((resolve) => {
        let settled = false;
        const done = () => { if (!settled) { settled = true; resolve(); } };
        const guard = (reply) => {
          clearTimeout(timer);
          try { sock.write(reply + '\n'); } catch (e) {}
          done();
        };
        const timer = setTimeout(() => {
          // 宿主长时间没应答：回一个错误行，避免整条队列永远卡住。
          try {
            sock.write(JSON.stringify({ id: null, ok: false, error: 'node host reply timeout' }) + '\n');
          } catch (e) {}
          if (waiting === guard) waiting = null;
          done();
        }, 120000);
        waiting = guard;
        stdin.write(line + '\n');
      }));
    }
  });
  sock.on('error', () => {});
});
server.on('error', (e) => {
  try { fs.writeFileSync(PORT_FILE + '.error', String((e && e.stack) || e)); } catch (e2) {}
});
server.listen(0, '127.0.0.1', () => {
  try { fs.writeFileSync(PORT_FILE, String(server.address().port)); } catch (e) {}
});
process.on('uncaughtException', (e) => {
  try { fs.writeFileSync(PORT_FILE + '.error', String((e && e.stack) || e)); } catch (e2) {}
});
