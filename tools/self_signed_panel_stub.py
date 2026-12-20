#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""自签证书假面板：不需要真实的自签 HTTPS 面板，就能测试 App 的「允许自签证书」。

用法（电脑与手机连同一个局域网）：
    python tools/self_signed_panel_stub.py              # 端口 8443
    python tools/self_signed_panel_stub.py --port 9443

启动后终端会打印一个地址，在 App 登录页的「面板地址」里填它，用户名、密码随意。
证书在系统临时目录下自动生成（自签，SAN 含本机局域网 IP 和 127.0.0.1），局域网 IP 变化时重新生成。
Windows 首次监听端口会弹防火墙提示，勾选「专用网络」并允许，手机才连得进来。

不想处理防火墙、或手机与电脑不在同一局域网时，用 USB 反向转发：
    adb reverse tcp:8443 tcp:8443
然后「面板地址」填 https://127.0.0.1:8443，其余步骤相同。

行为：模仿青龙面板的最小接口
    POST /api/user/login、POST /api/login      返回 token
    GET  /api/system、/open/system              返回版本号
    GET  /api/system/config、/open/system/config  返回依赖设置（代理 / 镜像源均为空）
    其它 /api、/open 路径                       集合类路径返回空列表，其余返回空对象

终端逐条打印收到的请求，写请求（POST / PUT 等）同时打印请求体（登录请求体里
有账号密码，不打印）。在 App 里点「允许自签证书」后，原请求会被自动重发，
所以允许之后能看到同一条请求紧接着再出现一次。
"""
import argparse
import datetime
import ipaddress
import json
import os
import socket
import ssl
import sys
import tempfile
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CERT_DIR = os.path.join(tempfile.gettempdir(), "qinglong_self_signed_stub")
CERT_FILE = os.path.join(CERT_DIR, "cert.pem")
KEY_FILE = os.path.join(CERT_DIR, "key.pem")
IP_FILE = os.path.join(CERT_DIR, "ip.txt")

# 返回空列表的集合类路径（其余一律返回空对象）
LIST_MARKERS = (
    "/crons",
    "/envs",
    "/configs",
    "/logs",
    "/subscriptions",
    "/dependencies",
    "/scripts",
    "/apps",
)
LOGIN_PATHS = ("/api/user/login", "/api/login", "/api/user/two-factor/login")
SYSTEM_PATHS = ("/api/system", "/open/system")
CONFIG_PATHS = ("/api/system/config", "/open/system/config")
# 依赖设置（代理 / 镜像源）的初始值，都是空
DEPENDENCE_INFO = {
    "dependenceProxy": "",
    "nodeMirror": "",
    "pythonMirror": "",
    "linuxMirror": "",
}


def lan_ip() -> str:
    """本机在局域网中的地址。

    连一个外部地址只是让系统选出默认网卡，用的是 UDP，不会真的发出数据。
    """
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("223.5.5.5", 80))
        return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        s.close()


def generate_cert(ip: str) -> None:
    try:
        from cryptography import x509
        from cryptography.hazmat.primitives import hashes, serialization
        from cryptography.hazmat.primitives.asymmetric import ec
        from cryptography.x509.oid import NameOID
    except ImportError:
        sys.exit("缺少 cryptography 库，请先执行：pip install cryptography")

    os.makedirs(CERT_DIR, exist_ok=True)
    key = ec.generate_private_key(ec.SECP256R1())
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, ip)])
    now = datetime.datetime.now(datetime.timezone.utc)
    cert = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)  # 自签：签发者就是自己
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=30))
        .add_extension(
            x509.SubjectAlternativeName(
                [
                    x509.IPAddress(ipaddress.ip_address(ip)),
                    x509.IPAddress(ipaddress.ip_address("127.0.0.1")),  # adb reverse
                ]
            ),
            critical=False,
        )
        .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
        .sign(key, hashes.SHA256())
    )
    with open(KEY_FILE, "wb") as f:
        f.write(
            key.private_bytes(
                serialization.Encoding.PEM,
                serialization.PrivateFormat.PKCS8,
                serialization.NoEncryption(),
            )
        )
    with open(CERT_FILE, "wb") as f:
        f.write(cert.public_bytes(serialization.Encoding.PEM))
    with open(IP_FILE, "w", encoding="utf-8") as f:
        f.write(ip)


def ensure_cert(ip: str) -> None:
    ready = os.path.exists(CERT_FILE) and os.path.exists(KEY_FILE)
    if ready:
        try:
            with open(IP_FILE, encoding="utf-8") as f:
                ready = f.read().strip() == ip
        except OSError:
            ready = False
    if not ready:
        generate_cert(ip)
        print(f"已生成自签证书：{CERT_FILE}")


class StubHandler(BaseHTTPRequestHandler):
    server_version = "QinglongStub/1.0"

    def _respond(self, payload: dict) -> None:
        body = dict(payload)
        body.setdefault("code", 200)
        data = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json;charset=UTF-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _body(self) -> str:
        """请求体原文（UTF-8 文本）；没有请求体时返回空串。"""
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0:
            return ""
        try:
            return self.rfile.read(length).decode("utf-8")
        except (OSError, UnicodeDecodeError):
            return ""

    def _reply(self) -> None:
        path = self.path.split("?", 1)[0]
        # 登录请求体里有账号密码，不打印
        body = "" if path in LOGIN_PATHS else self._body()
        line = f"[{time.strftime('%H:%M:%S')}] {self.command} {self.path}"
        if body:
            line += f"  body={body}"
        print(line, flush=True)
        if self.command == "POST" and path in LOGIN_PATHS:
            self._respond(
                {
                    "data": {
                        "token": "stub-token",
                        "token_type": "Bearer",
                        "expiration": int(time.time()) + 30 * 86400,
                    }
                }
            )
        elif path in SYSTEM_PATHS:
            self._respond(
                {"data": {"version": "2.17.11", "branch": "master"}}
            )
        elif path in CONFIG_PATHS:
            self._respond(
                {
                    "data": {
                        "id": 1,
                        "type": "dependence",
                        "info": dict(DEPENDENCE_INFO),
                    }
                }
            )
        elif self.command == "GET" and any(m in path for m in LIST_MARKERS):
            self._respond({"data": []})
        else:
            self._respond({"data": {}})

    do_GET = _reply
    do_POST = _reply
    do_PUT = _reply
    do_DELETE = _reply
    do_PATCH = _reply

    def log_message(self, format, *args):  # 已自行打印，不再输出默认访问日志
        pass


class StubServer(ThreadingHTTPServer):
    daemon_threads = True

    def get_request(self):
        # 握手在 accept() 里完成。标准库会把这里的 OSError（含 ssl.SSLError）
        # 静默忽略，所以先打印一行再原样抛出，交回标准库处理。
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
    parser = argparse.ArgumentParser(description="自签证书假面板（测试 App 的「允许自签证书」）")
    parser.add_argument("--port", type=int, default=8443, help="监听端口，默认 8443")
    parser.add_argument("--host", default="0.0.0.0", help="监听地址，默认所有网卡")
    args = parser.parse_args()

    ip = lan_ip()
    ensure_cert(ip)

    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(CERT_FILE, KEY_FILE)
    server = StubServer((args.host, args.port), StubHandler)
    server.socket = context.wrap_socket(server.socket, server_side=True)

    print("=" * 52)
    print(" 自签证书假面板已启动")
    print(f" App 登录页的「面板地址」填：https://{ip}:{args.port}")
    print(f" 用 adb reverse 时填：https://127.0.0.1:{args.port}")
    print(" 用户名、密码随意；Ctrl+C 停止")
    print("=" * 52, flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
