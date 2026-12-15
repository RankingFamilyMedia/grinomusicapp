"""Passenger entry point for the GrinoBeats FastAPI application.

cPanel Passenger exposes WSGI, while GrinoBeats is implemented as FastAPI
(ASGI). Passenger may preload/fork workers, so a process-global background
event-loop thread is unsafe here. This small bridge runs one ASGI request on
the worker's own event loop and keeps the existing API unchanged.
"""

import asyncio
from pathlib import Path
import sys

APP_ROOT = Path(__file__).resolve().parent
if str(APP_ROOT) not in sys.path:
    sys.path.insert(0, str(APP_ROOT))

from server.app import app as asgi_app, init  # noqa: E402

# Passenger does not reliably run ASGI lifespan events. Initialise the
# existing database and storage folders explicitly for the WSGI adapter.
init()


def _scope(environ):
    headers = []
    for key, value in environ.items():
        if key.startswith("HTTP_") and key not in ("HTTP_CONTENT_TYPE", "HTTP_CONTENT_LENGTH"):
            headers.append((key[5:].lower().replace("_", "-").encode("latin-1"), str(value).encode("latin-1")))
        elif key in ("CONTENT_TYPE", "CONTENT_LENGTH"):
            headers.append((key.lower().replace("_", "-").encode("latin-1"), str(value).encode("latin-1")))

    root_path = environ.get("SCRIPT_NAME", "")
    path = root_path + environ.get("PATH_INFO", "")
    server_port = int(environ.get("SERVER_PORT", "443"))
    client = None
    if environ.get("REMOTE_ADDR"):
        client = (environ.get("REMOTE_ADDR", ""), int(environ.get("REMOTE_PORT", "0") or 0))

    scope = {
        "wsgi_environ": environ,
        "type": "http",
        "asgi": {"version": "3.0", "spec_version": "2.5"},
        "http_version": environ.get("SERVER_PROTOCOL", "HTTP/1.1").split("/", 1)[-1],
        "method": environ.get("REQUEST_METHOD", "GET"),
        "scheme": environ.get("wsgi.url_scheme", "https"),
        "path": path,
        "raw_path": path.encode("utf-8", "surrogateescape"),
        "query_string": environ.get("QUERY_STRING", "").encode("ascii"),
        "root_path": root_path,
        "server": (environ.get("SERVER_NAME", "localhost"), server_port),
        "client": client,
        "headers": headers,
        "extensions": {},
    }
    return scope


def application(environ, start_response):
    body_stream = environ.get("wsgi.input")
    try:
        content_length = int(environ.get("CONTENT_LENGTH", "0") or 0)
    except (TypeError, ValueError):
        content_length = 0
    bytes_read = 0
    sent_eof = False
    sent_disconnect = False
    status = None
    response_headers = []
    response_body = bytearray()

    async def receive():
        nonlocal bytes_read, sent_eof, sent_disconnect
        if sent_eof:
            if not sent_disconnect:
                sent_disconnect = True
                return {"type": "http.disconnect"}
            await asyncio.sleep(0)
            return {"type": "http.disconnect"}

        if content_length <= bytes_read:
            sent_eof = True
            return {"type": "http.request", "body": b"", "more_body": False}

        chunk = body_stream.read(min(65536, content_length - bytes_read)) if body_stream else b""
        chunk = chunk or b""
        bytes_read += len(chunk)
        more_body = bytes_read < content_length
        if not more_body:
            sent_eof = True
        return {"type": "http.request", "body": chunk, "more_body": more_body}

    async def send(message):
        nonlocal status, response_headers
        message_type = message.get("type")
        if message_type == "http.response.start":
            status = f"{message['status']} {__import__('http').HTTPStatus(message['status']).phrase}"
            response_headers = [
                (name.decode("latin-1"), value.decode("latin-1"))
                for name, value in message.get("headers", [])
            ]
        elif message_type == "http.response.body":
            response_body.extend(message.get("body", b""))

    try:
        loop = asyncio.new_event_loop()
        try:
            loop.run_until_complete(asgi_app(_scope(environ), receive, send))
        finally:
            loop.close()

        if status is None:
            status = "500 Internal Server Error"
            response_headers = [("Content-Type", "text/plain; charset=utf-8")]
            response_body = bytearray(b"Server got itself in trouble")
        if not any(name.lower() == "content-length" for name, _ in response_headers):
            response_headers.append(("Content-Length", str(len(response_body))))
        start_response(status, response_headers)
        return [bytes(response_body)]
    except Exception:
        start_response(
            "500 Internal Server Error",
            [("Content-Type", "text/plain; charset=utf-8"), ("Content-Length", "28")],
        )
        return [b"Server got itself in trouble"]
