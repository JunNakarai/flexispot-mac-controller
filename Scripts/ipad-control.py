"""Serve desk controls locally or on a specific LAN address."""
import argparse
from hmac import compare_digest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from ipaddress import IPv4Address
from pathlib import Path
from secrets import token_urlsafe
from subprocess import run, SubprocessError
from threading import Lock

SCRIPTS = Path(__file__).resolve().parent
CLI = SCRIPTS.parent / "dist/bin/flexispot-command"
PORT = 8765
ASSETS = {
    "/": (SCRIPTS / "ipad/index.html", "text/html; charset=utf-8"),
    "/controls.css": (SCRIPTS / "ipad/controls.css", "text/css"),
    "/controls.js": (SCRIPTS / "ipad/controls.js", "text/javascript"),
    "/desk-icon.png": (SCRIPTS / "desk-icon.png", "image/png"),
}
COMMANDS = {
    "/sit": ["sit"],
    "/stand": ["stand"],
    "/preset1": ["preset1"],
    "/preset2": ["preset2"],
    "/up": ["up"],
    "/down": ["down"],
    "/repeat/up": ["--hold-pulse", "up"],
    "/repeat/down": ["--hold-pulse", "down"],
}
movement = Lock()


class Handler(BaseHTTPRequestHandler):
    timeout = 5

    def valid_host(self):
        return self.headers.get("Host") in self.server.allowed_hosts

    def do_GET(self):
        if not self.valid_host() or self.path not in ASSETS:
            return self.send_error(404)
        path, content_type = ASSETS[self.path]
        try:
            body = path.read_bytes()
        except OSError:
            return self.send_error(503)
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "same-origin")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header(
            "Content-Security-Policy",
            "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'",
        )
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if (
            not self.valid_host()
            or self.headers.get("X-Desk") != "1"
            or self.headers.get("Origin") != "http://" + self.headers["Host"]
        ):
            return self.send_error(403)
        key = self.headers.get("X-Desk-Key", "")
        if not key.isascii() or not compare_digest(key, self.server.access_key):
            return self.send_error(403)
        command = COMMANDS.get(self.path)
        if not command:
            return self.send_error(404)
        if not movement.acquire(blocking=False):
            return self.send_error(409)
        try:
            result = run([CLI, *command], check=True, timeout=2, capture_output=True)
        except (OSError, SubprocessError):
            return self.send_error(503)
        finally:
            movement.release()
        self.send_response(204)
        if result.stdout.strip() == b"interrupt":
            self.send_header("X-Desk-Interrupt", "1")
        self.end_headers()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bind", type=IPv4Address, default=IPv4Address("127.0.0.1"))
    parser.add_argument("--key-file", type=Path)
    args = parser.parse_args()
    if args.bind.is_unspecified or args.bind.is_multicast:
        parser.error("--bind requires a specific interface address")
    if not CLI.is_file():
        parser.error(f"Desk CLI is missing: {CLI}")

    access_key = ""
    if args.key_file:
        try:
            access_key = args.key_file.read_text(encoding="ascii").strip()
        except (OSError, UnicodeError) as error:
            parser.error(f"Cannot read key file: {error}")
        if len(access_key) < 32 or not all(c.isalnum() or c in "-_" for c in access_key):
            parser.error("--key-file requires a URL-safe key of at least 32 characters")
    elif not args.bind.is_loopback:
        access_key = token_urlsafe(24)

    host = f"{args.bind}:{PORT}"
    with ThreadingHTTPServer((str(args.bind), PORT), Handler) as server:
        server.allowed_hosts = {host}
        server.access_key = access_key
        if str(args.bind) == "127.0.0.1":
            server.allowed_hosts.add(f"localhost:{PORT}")
        if not args.key_file:
            fragment = f"#{access_key}" if access_key else ""
            print(f"http://{host}/{fragment}", flush=True)
        server.serve_forever()
