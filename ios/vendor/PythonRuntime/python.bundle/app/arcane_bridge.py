# -*- coding: utf-8 -*-
"""ArcaneIOS 嵌入式 CPython 3.13 桥（Swift/ObjC 直接驱动，不依赖 Dart 的 dart_bridge）。

Swift 侧通过 ArcanePythonRuntime 调用：
    call(key, path, ext, method, argsJSON) -> str
实际加载/调用复用 BieCuiLe iOS 打包的 runner.py + base/spider.py（TVBox/Python 源协议）。
"""
import os
import sys

_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

# iOS 上 OpenSSL 读不到系统证书链：urllib / requests 统一用 certifi 的证书。
try:
    import certifi
    os.environ.setdefault('SSL_CERT_FILE', certifi.where())
    os.environ.setdefault('REQUESTS_CA_BUNDLE', certifi.where())
except Exception:  # noqa: BLE001
    pass


def ping():
    return sys.version.split()[0]


def call(key, path, ext, method, args_json):
    import runner  # 延迟导入：首次真正调用源时才加载 requests/lxml 等第三方库
    return runner.call(key, path, ext, method, args_json)


def release(key):
    import runner
    return runner.release(key)
