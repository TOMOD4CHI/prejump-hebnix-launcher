"""Runs the plugin on Lua 5.4 against a fake Hebnix host. Needs: pip install lupa
The live search test talks to prejump.com; skip it with --offline."""
import json, os, pathlib, re, sys, urllib.error, urllib.request
from lupa import lua54

ROOT = pathlib.Path(__file__).resolve().parent.parent / "hebnix-plugin" / "prejump"
VALID_KEYS = set("abcdefghijklmnopqrstuvwxyz0123456789") | {"up", "down", "left", "right", "enter", "escape",
    "tab", "space", "backspace", "page up", "page down", "home", "end", "f7", "f8", "num -"} | {f"num {i}" for i in range(10)}
CODE = "C14D-16A4-3598-DECE"


class Host:
    def __init__(self, store=None, request=None):
        self.t, self.store = 1000.0, dict(store or {})
        self.focused, self.in_match, self.down, self.gui, self.decodes = False, False, set(), False, 0
        self.sent, self.toasts, self.http, self.logs = [], [], [], []
        self.file = request
        self.window = False
        lua = self.lua = lua54.LuaRuntime(unpack_returned_tuples=True, encoding=None)
        self.null = lua.eval("setmetatable({}, {__name='null'})")
        h = lua.table()
        def put(name, fn): h[name.encode()] = fn
        s = lambda b: b.decode() if isinstance(b, bytes) else b
        put("monotonic_seconds", lambda: self.t)
        put("unix_millis", lambda: self.t * 1000)
        put("log", lambda *a: self.logs.append(a))
        put("toast", lambda text, *_: self.toasts.append(s(text)))
        put("get_string", lambda k, d=None: self.store.get(s(k), s(d)).encode())
        put("get_number", lambda k, d=0: self.store.get(s(k), d))
        put("get_bool", lambda k, d=False: self.store.get(s(k), d))
        put("set", lambda k, v: self.store.__setitem__(s(k), s(v)))
        put("json_decode", self.decode)
        put("is_gui_open", lambda: self.gui)
        put("json_encode", lambda v: json.dumps(self.to_py(v)).encode())
        put("in_match", lambda: self.in_match)
        put("is_bind_pressed", lambda k: s(k) in self.down)
        put("read_file", lambda p: self.file)
        put("http_get_async", lambda i, u, hd=None: self.http.append((s(i), s(u), {s(k): s(v) for k, v in hd.items()})))
        put("capture_bind_async", lambda *_: True)
        put("capture_bind_result", lambda: (b"idle", None))
        h[b"input"] = lua.table_from({b"send": self.send})
        h[b"window"] = lua.table_from({b"is_open": lambda: self.window, b"open": lambda *_: setattr(self, "window", True),
                                       b"close": lambda: setattr(self, "window", False)})
        lua.globals()[b"hebnix"] = h
        lua.execute(f'package.path = "{ROOT.as_posix()}/?.lua;" .. package.path'.encode())
        self.p = lua.execute((ROOT / "main.lua").read_bytes())
        self.p[b"on_load"]()

    def send(self, *keys):   # same order of checks as lua_api.rs
        if self.in_match: raise RuntimeError("hebnix.input.send is disabled while a match is in progress")
        if not self.focused: raise RuntimeError("hebnix.input.send requires Rocket League to be focused")
        for k in keys:
            assert k.decode() in VALID_KEYS, k
            self.sent.append((self.t, k.decode()))

    def decode(self, b):
        self.decodes += 1
        return self.to_lua(json.loads(b))

    def to_lua(self, v):
        if v is None: return self.null
        if isinstance(v, str): return v.encode()
        if isinstance(v, list): return self.lua.table_from([self.to_lua(x) for x in v])
        if isinstance(v, dict): return self.lua.table_from({k.encode(): self.to_lua(x) for k, x in v.items()})
        return v

    def to_py(self, v):
        if isinstance(v, bytes): return v.decode()
        if lua54.lua_type(v) == "table":
            keys = list(v.keys())
            if keys and keys == list(range(1, len(keys) + 1)): return [self.to_py(v[k]) for k in keys]
            return {k.decode(): self.to_py(v[k]) for k in keys}
        return v

    def run(self, seconds):
        for _ in range(int(seconds / 0.033)):
            self.t += 0.033
            self.p[b"on_tick"]()

    def tap(self, key):
        self.down.add(key); self.run(0.1); self.down.discard(key); self.run(0.3)

    def event(self, kind): self.p[b"on_game_event"](kind.encode(), None)
    def keys(self): return [k for _, k in self.sent]

    def ui(self, callback, click=None, text=""):
        """Draws one frame. `click` is the label of the button to press."""
        seen, clicked = [], []
        s = lambda b: b.decode() if isinstance(b, bytes) else b
        u = self.lua.table()
        def button(label):
            seen.append(s(label))
            if s(label) == click and not clicked: clicked.append(1); return True
            return False
        def combo(k, l, opts): return self.store.setdefault(s(k), s(opts[1])).encode()
        fns = dict(button=button, label=lambda x: seen.append(s(x)), colored_label=lambda c, x: seen.append(s(x)),
            heading=lambda x: seen.append(s(x)), separator=lambda: None, text_input=lambda *_: text.encode(), combo_box=combo,
            checkbox=lambda k, l, d=False: self.store.get(s(k), d), slider=lambda k, l, a, b, d=None: d,
            copy_to_clipboard=lambda x: seen.append("copied " + s(x)), horizontal=lambda f: f(u), collapsing=lambda l, f: f(u))
        for k, f in fns.items(): u[k.encode()] = f
        self.p[callback.encode()](u)
        if click: assert clicked, f"no button {click!r} in {seen}"
        return seen

    def answer_http(self):
        id_, url, headers = self.http.pop(0)
        try:
            r = urllib.request.urlopen(urllib.request.Request(url, headers=headers | {"User-Agent": "Mozilla/5.0"}), timeout=15)
            status, body = r.status, r.read()
        except urllib.error.HTTPError as e: status, body = e.code, b""
        self.p[b"on_http_response"](id_.encode(), status, body)
        return status


ROUTE = json.dumps({"nav": [["down", 0.5], ["enter", 1.0]], "confirm": [["enter", 0.5]]})
EXPECTED = ["down", "enter", "c", "num 1", "num 4", "d", "num -", "num 1", "num 6", "a", "num 4", "num -",
            "num 3", "num 5", "num 9", "num 8", "num -", "d", "e", "c", "e", "enter"]

def request(host_t=1000.0, id="a", code=CODE, **kw):
    return json.dumps({"v": 1, "id": id, "code": code, "name": "flip reset", "sentAt": host_t * 1000, **kw}).encode()

def test_record_then_launch():
    h = Host(); h.focused = True
    h.ui("on_settings", "Record")
    h.tap("f8"); h.tap("down"); h.run(1); h.tap("enter"); h.tap("f8")
    for c in "abcd": h.tap(c)                       # typing a code is not part of the route
    h.tap("f8"); h.tap("enter"); h.in_match = True; h.run(1)   # pack opens: recording ends itself
    saved = json.loads(h.store["route"])
    assert [k for k, _ in saved["nav"]] == ["down", "enter"] and [k for k, _ in saved["confirm"]] == ["enter"], saved
    assert 1.2 < saved["nav"][1][1] < 1.7, saved
    assert h.sent == []
    h.in_match = False; h.event("GameLeft")
    h.file = request(h.t); h.run(4); assert h.sent == [], "must let the menu load"
    h.run(10); assert h.keys() == EXPECTED, h.keys()

def test_mouse_only_recording_is_rejected():
    h = Host(); h.focused = True; h.ui("on_settings", "Record")
    for _ in range(4): h.tap("f8")
    assert "route" not in h.store and "Nothing recorded" in h.toasts[-1]

def test_browser_request_waits_for_focus():
    h = Host({"route": ROUTE}); h.file = request(h.t); h.run(5)
    assert h.sent == []; h.focused = True; h.run(6); assert h.keys() == EXPECTED, h.keys()
    h.run(5); assert len(h.sent) == len(EXPECTED), "same request must not run twice"

def test_never_in_match_or_podium():
    h = Host({"route": ROUTE}); h.focused = h.in_match = True; h.file = request(h.t); h.run(10); assert not h.sent
    h.in_match = False; h.event("MatchEnded"); h.run(10); assert not h.sent
    h.event("GameLeft"); h.run(5); assert not h.sent; h.run(6); assert h.keys() == EXPECTED

def test_focus_loss_aborts():
    h = Host({"route": ROUTE}); h.focused = True; h.file = request(h.t); h.run(3.0)
    n = len(h.sent); assert 0 < n < len(EXPECTED), n
    h.focused = False; h.run(1); h.focused = True; h.run(10)
    assert len(h.sent) == n and "Launch stopped" in h.toasts[-1]

def test_bad_or_old_requests_ignored():
    for f in (request(1000 - 500), request(code="nope"), request(code="up; enter"), b"{broken", b"[]", request(sentAt="x")):
        h = Host({"route": ROUTE}); h.focused = True; h.file = f; h.run(8); assert not h.sent, f
    h = Host({"route": ROUTE}, request()); h.focused = True; h.run(8); assert not h.sent, "request from before loading"
    h = Host({"route": ROUTE, "browser_launch": False}); h.focused = True; h.file = request(); h.run(8); assert not h.sent

def test_expiry_and_no_route():
    h = Host({"route": ROUTE}); h.file = request(h.t); h.run(130); h.focused = True; h.run(5); assert not h.sent
    h = Host(); h.focused = True; h.file = request(h.t); h.run(5); assert not h.sent and "Record the menu route" in h.toasts[-1]

def test_no_dashes_option():
    h = Host({"route": ROUTE, "type_dashes": False}); h.focused = True; h.file = request(h.t); h.run(10)
    assert h.keys() == [k for k in EXPECTED if k != "num -"]

def test_idle_does_no_repeated_decoding():
    h = Host({"route": ROUTE, "recent": json.dumps([{"code": CODE, "name": "x"}])}, request())
    n = h.decodes; h.run(60)
    for _ in range(100): h.ui("on_window"); h.ui("on_settings")
    assert h.decodes == n, h.decodes - n

def test_window_key_only_in_game_or_hebnix():
    h = Host(); h.tap("f7"); assert not h.window
    h.focused = True; h.tap("f7"); assert h.window
    h.tap("f7"); assert not h.window
    h.focused, h.gui = False, True; h.tap("f7"); assert h.window

def test_paging_keeps_the_search_on_screen():
    h = Host({"site_version": "v", "auto_search": False}); h.ui("on_window", "Search", text="flip")
    body = {"props": {"packs": {"data": [{"code": CODE, "name": "a", "shotCount": None}], "meta": {"current_page": 1, "last_page": 3, "total": 30}}}}
    h.p[b"on_http_response"](h.http.pop()[0].encode(), 200, json.dumps(body).encode())
    h.ui("on_window", "Next page", text="something else")
    assert "search=flip&" in h.http[0][1] and "page=2" in h.http[0][1], h.http

def test_runs_in_lite():
    text = "".join("".join(p.read_text(encoding="utf8").split()) for p in ROOT.rglob("*.lua"))
    for call in ("queue", "party", "settings", "game", "chat.msg", "chat.say", "chat.history", "map", "workshop", "ball"):
        assert "hebnix." + call not in text, call

def test_live_search():
    h = Host({"route": ROUTE, "site_version": "outdated"}); h.focused = True
    h.ui("on_window", text="flip reset"); h.t += 1
    h.ui("on_window", text="flip reset")            # auto search after typing stops
    assert [h.answer_http() for _ in range(3)] == [409, 200, 200], "stale version, refresh, results"
    seen = h.ui("on_window", text="flip reset")
    assert any("packs, page 1 of" in x for x in seen) and seen.count("Launch") >= 5, seen
    h.ui("on_window", "Next page", text="flip reset"); h.answer_http()
    assert any("page 2 of" in x for x in h.ui("on_window", text="flip reset"))
    h.store.update(rank="Champion", tag="Flip reset", sort="Popular this month")
    h.ui("on_window", "Launch best match", text=""); url = h.http[0][1]
    assert "difficulty=Champion&tags%5B%5D=Flip%20reset&sort=most_popular%7Cmonth" in url, url
    h.answer_http(); h.run(8)
    assert len(h.sent) == len(EXPECTED), h.keys()

def test_live_failures_do_not_crash():
    h = Host({"site_version": "x"}); h.ui("on_window", "Search", text="abc")
    h.p[b"on_http_response"](h.http.pop()[0].encode(), 0, b"timeout")
    assert any("No connection" in x for x in h.ui("on_window", text="abc"))
    h.ui("on_window", "Search", text="abc"); h.p[b"on_http_response"](h.http.pop()[0].encode(), 200, b"<html>")
    assert any("does not understand" in x for x in h.ui("on_window", text="abc"))

if __name__ == "__main__":
    failed = 0
    for name, fn in list(globals().items()):
        if name.startswith("test_") and not ("--offline" in sys.argv and name == "test_live_search"):
            try: fn(); print("ok  ", name)
            except Exception as e: failed += 1; print("FAIL", name, type(e).__name__, str(e)[:600])
    sys.exit(failed)
