# -*- coding: utf-8 -*-
"""cjplay iOS: in-process request/response bridge over LaiCuiBa's py_host.py.

The desktop host drives py_host.py over stdin/stdout (one JSON request per line).
On iOS there is no subprocess; lib/services/ios_python_runtime.dart loads the
embedded CPython via Dart FFI and calls `handle(request_json)` synchronously on a
background isolate. `py_host._handle` replies through `_reply(payload)`; we swap
`_reply` for a capture function, so one call yields exactly one reply dict.
Requests are serialized on the Dart side.
"""
import json
import os
import sys

_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

import py_host as _ph  # noqa: E402

_last = {}


def _capture(payload):
    global _last
    _last = payload


# py_host sets sys.stdout to stderr and keeps `_out = sys.stdout.buffer`; replacing
# _reply means nothing is written to that protocol stream in-process.
_ph._reply = _capture


def handle(request_json):
    """request_json: one JSON object string; returns one JSON reply string."""
    global _last
    _last = {}
    try:
        request = json.loads(request_json)
    except Exception as error:  # noqa: BLE001
        return json.dumps(
            {'id': None, 'ok': False, 'error': 'bad request: %s' % error},
            ensure_ascii=False,
        )
    _ph._handle(request)
    payload = _last
    if not payload:
        payload = {'id': request.get('id'), 'ok': False, 'error': 'no reply'}
    return json.dumps(payload, ensure_ascii=False)


def ping():
    return sys.version
