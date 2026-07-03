#!/usr/bin/env python3
"""Tiny static server for the architecture diagram viewer.

Serves the repo root so that diagram-viewer/index.html can fetch
../ARCHITECTURE_DIAGRAMS.md. Opens the viewer in your browser.

Usage:
    python3 diagram-viewer/serve.py [PORT]     # default 8000
"""
import http.server
import functools
import os
import socketserver
import sys
import webbrowser

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8000
REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        # Never cache, so edits to the markdown show up on refresh.
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, fmt, *args):
        sys.stderr.write("  %s\n" % (fmt % args))


def main():
    handler = functools.partial(Handler, directory=REPO_ROOT)
    socketserver.TCPServer.allow_reuse_address = True
    url = f"http://localhost:{PORT}/diagram-viewer/"
    with socketserver.TCPServer(("127.0.0.1", PORT), handler) as httpd:
        print(f"\n  Architecture diagrams → {url}")
        print("  Serving repo root:", REPO_ROOT)
        print("  Press Ctrl+C to stop.\n")
        try:
            webbrowser.open(url)
        except Exception:
            pass
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            print("\n  Stopped.")


if __name__ == "__main__":
    main()
