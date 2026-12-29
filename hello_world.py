"""Small WSGI service served by Gunicorn."""

import json
import os

VERSION = os.environ.get("APP_VERSION", "0.0.0")
REVISION = os.environ.get("GIT_SHA", "local")


def app(environ, start_response):
    path = environ["PATH_INFO"]
    method = environ["REQUEST_METHOD"]
    status = "200 OK"
    headers = [("Content-Type", "application/json")]

    if method not in ("GET", "HEAD"):
        status = "405 Method Not Allowed"
        headers.append(("Allow", "GET, HEAD"))
        result = {"error": "Method not allowed"}
    elif path == "/health":
        result = {"status": "ok", "version": VERSION}
    elif path == "/":
        result = {"message": "Hello, world!", "version": VERSION, "commit": REVISION}
    else:
        status = "404 Not Found"
        result = {"error": "Not found"}

    body = json.dumps(result).encode()
    headers.append(("Content-Length", str(len(body))))
    start_response(status, headers)
    return [b"" if method == "HEAD" else body]


# Each Gunicorn worker reports its identity in the task's CloudWatch log stream.
if __name__ == "__main__" or "APP_VERSION" in os.environ:
    print(json.dumps({"version": VERSION, "commit": REVISION}), flush=True)
