#!/usr/bin/env python3
"""Small DNS/verified-HTTPS test; never reads saved network credentials."""
import json
import socket
import time
from urllib.request import urlopen

result = {}
for host, url in [('www.kernel.org', 'https://www.kernel.org/'),
                  ('mirrors.huaweicloud.com', 'https://mirrors.huaweicloud.com/alpine/')]:
    started = time.monotonic()
    try:
        addresses = socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)
        with urlopen(url, timeout=20) as response:
            sample = response.read(65536)
            result[host] = {'dns_results': len(addresses), 'http_status': response.status,
                            'bytes_read': len(sample), 'seconds': round(time.monotonic()-started, 2)}
    except Exception as exc:
        result[host] = {'error': str(exc)}
print(json.dumps(result, indent=2))
raise SystemExit(0 if any(item.get('http_status') == 200 for item in result.values()) else 1)
