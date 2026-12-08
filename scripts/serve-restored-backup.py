"""Read-only, token-protected single-file transfer on the host's private LAN."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
import secrets
import json

source = Path(r'E:\mrr-w29-backup\upload\arch-root.img.zst')
token = secrets.token_hex(24)
url_path = '/' + token + '/arch-root.img.zst'
bind = '192.168.1.141'
port = 18092
metadata = Path(r'E:\mrr-w29-backup\restore-latest-20261205\transfer.json')
metadata.write_text(json.dumps({'url': f'http://{bind}:{port}{url_path}'}) + '\n')

class Handler(BaseHTTPRequestHandler):
    def do_HEAD(self):
        self.send_file(False)

    def do_GET(self):
        self.send_file(True)

    def send_file(self, body):
        if self.path != url_path:
            self.send_error(404)
            return
        size = source.stat().st_size
        start = 0
        header = self.headers.get('Range')
        if header:
            match = re.fullmatch(r'bytes=(\d+)-', header)
            if not match or int(match[1]) >= size:
                self.send_error(416)
                return
            start = int(match[1])
        self.send_response(206 if header else 200)
        self.send_header('Content-Type', 'application/octet-stream')
        self.send_header('Content-Length', str(size-start))
        self.send_header('Accept-Ranges', 'bytes')
        if header:
            self.send_header('Content-Range', f'bytes {start}-{size-1}/{size}')
        self.end_headers()
        if body:
            with source.open('rb') as stream:
                stream.seek(start)
                while chunk := stream.read(1024 * 1024):
                    self.wfile.write(chunk)

    def log_message(self, fmt, *args):
        print(f'{self.client_address[0]} transfer request', flush=True)

print(f'Read-only restore server: {bind}:{port}', flush=True)
ThreadingHTTPServer((bind, port), Handler).serve_forever()
