#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""自签证书 WebDAV 测试服务：测 App 的 WebDAV「允许自签证书」开关和证书确认弹窗。

用法（USB 反向转发，不依赖 WiFi 和防火墙）：
    python tools/self_signed_webdav_stub.py             # 监听 127.0.0.1:9443
    adb reverse tcp:9443 tcp:9443
然后在 App「WebDAV 备份」页把「服务器地址」临时改成 https://127.0.0.1:9443/dav
（账号、应用密码不用改，本服务不校验），测完把地址改回去。

证书与 self_signed_panel_stub.py 共用（自签，SAN 含 127.0.0.1），文件在系统临时目录。

行为：内存里的最小 WebDAV，够走通连接测试、列目录、上传、下载、删除
    OPTIONS   200（DAV: 1, 2）
    PROPFIND  207 multistatus（Depth 0 / 1）
    MKCOL     201（已存在 405）
    PUT       201，内容只存在内存里，进程退出即丢
    GET/HEAD  200 / 404
    DELETE    204

终端只打印「方法 路径 → 状态码」。App 发来的 Authorization 头里是用户真实的
WebDAV 账号密码，所以请求头和请求体一律不打印、不落盘。
"""
import argparse
import ssl
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlsplit

# 与假面板脚本同目录：直接复用它的证书
from self_signed_panel_stub import CERT_FILE, KEY_FILE, ensure_cert, lan_ip

# path → bytes；目录不单独存，按路径前缀推导
FILES = {}
DIRS = set()


class WebDavHandler(BaseHTTPRequestHandler):
    server_version = "QinglongWebdavStub/1.0"

    def _status(self, code: int, body: bytes = b"", ctype: str = "text/plain; charset=utf-8") -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body and self.command != "HEAD":
            self.wfile.write(body)
        print(f"[{time.strftime('%H:%M:%S')}] {self.command} {self.path} -> {code}", flush=True)

    def _read_body(self) -> bytes:
        length = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(length) if length > 0 else b""

    def _path(self) -> str:
        return unquote(urlsplit(self.path).path)

    @staticmethod
    def _response_entry(path: str, is_dir: bool, size: int) -> str:
        res = "<d:collection/>" if is_dir else ""
        length = "" if is_dir else f"<d:getcontentlength>{size}</d:getcontentlength>"
        return (
            "<d:response>"
            f"<d:href>{path}</d:href>"
            "<d:propstat><d:prop>"
            f"<d:resourcetype>{res}</d:resourcetype>{length}"
            "</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>"
            "</d:response>"
        )

    def do_OPTIONS(self) -> None:
        self.send_response(200)
        self.send_header("DAV", "1, 2")
        self.send_header("Allow", "OPTIONS, PROPFIND, MKCOL, PUT, GET, HEAD, DELETE")
        self.send_header("Content-Length", "0")
        self.end_headers()
        print(f"[{time.strftime('%H:%M:%S')}] OPTIONS {self.path} -> 200", flush=True)

    def do_PROPFIND(self) -> None:
        self._read_body()
        path = self._path().rstrip("/") or "/"
        depth = (self.headers.get("Depth") or "0").strip()
        is_dir = path in DIRS or any(f.startswith(path + "/") for f in FILES)
        entries = [self._response_entry(path, is_dir, len(FILES.get(path, b"")))]
        if depth != "0":
            prefix = path + "/"
            for f in sorted(FILES):
                if f.startswith(prefix) and "/" not in f[len(prefix):]:
                    entries.append(self._response_entry(f, False, len(FILES[f])))
        body = ('<?xml version="1.0" encoding="utf-8"?>'
                '<d:multistatus xmlns:d="DAV:">' + "".join(entries) + "</d:multistatus>").encode("utf-8")
        self._status(207, body, "application/xml; charset=utf-8")

    def do_MKCOL(self) -> None:
        self._read_body()
        path = self._path().rstrip("/")
        if path in DIRS:
            self._status(405)
            return
        DIRS.add(path)
        self._status(201)

    def do_PUT(self) -> None:
        body = self._read_body()
        path = self._path()
        created = path not in FILES
        FILES[path] = body
        # 上级目录一并记下，列目录时能认出是集合
        parent = path.rsplit("/", 1)[0]
        if parent:
            DIRS.add(parent)
        self._status(201 if created else 204)

    def _get(self, head: bool) -> None:
        path = self._path()
        data = FILES.get(path)
        if data is None:
            # BaseHTTPRequestHandler 没有统一的 HEAD 入口，这里直接发状态
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            print(f"[{time.strftime('%H:%M:%S')}] {self.command} {self.path} -> 404", flush=True)
            return
        if head:
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            print(f"[{time.strftime('%H:%M:%S')}] HEAD {self.path} -> 200", flush=True)
            return
        self._status(200, data, "application/octet-stream")

    def do_GET(self) -> None:
        self._get(head=False)

    def do_HEAD(self) -> None:
        self._get(head=True)

    def do_DELETE(self) -> None:
        path = self._path().rstrip("/")
        for f in [f for f in FILES if f == path or f.startswith(path + "/")]:
            del FILES[f]
        DIRS.discard(path)
        self._status(204)

    def log_message(self, format, *args):  # 已自行打印；请求头含账号密码，绝不输出
        pass


class WebDavServer(ThreadingHTTPServer):
    daemon_threads = True

    def get_request(self):
        # 客户端拒绝证书时 accept() 里会抛 SSL 错误，标准库会静默忽略；先打一行再抛回
        try:
            return super().get_request()
        except (ssl.SSLError, ConnectionError):
            print(
                f"[{time.strftime('%H:%M:%S')}] 握手失败：客户端拒绝了证书"
                "（App 里尚未允许自签证书时的预期现象）",
                flush=True,
            )
            raise


def main() -> None:
    parser = argparse.ArgumentParser(description="自签证书 WebDAV 测试服务")
    parser.add_argument("--port", type=int, default=9443, help="监听端口，默认 9443")
    parser.add_argument("--host", default="127.0.0.1", help="监听地址，默认 127.0.0.1（配合 adb reverse）")
    args = parser.parse_args()

    ensure_cert(lan_ip())
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(CERT_FILE, KEY_FILE)
    server = WebDavServer((args.host, args.port), WebDavHandler)
    server.socket = context.wrap_socket(server.socket, server_side=True)

    print("=" * 52)
    print(" 自签证书 WebDAV 测试服务已启动")
    print(f" App 的「服务器地址」临时填：https://127.0.0.1:{args.port}/dav")
    print(" 账号、应用密码不用改；测完记得把地址改回去")
    print("=" * 52, flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
