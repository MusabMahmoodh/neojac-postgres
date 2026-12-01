"""Calls two instances of the test app and checks their replies.

usage: calls.py write <space> <port> <port>     adds and counts at both at once, and prints what must be kept
       calls.py read <space> <port> <port>      checks that both instances have it
"""
import json, sys, threading, urllib.error, urllib.request

mode, space, ports = sys.argv[1], sys.argv[2], [int(p) for p in sys.argv[3:5]]


def call(port, function, /, **args):
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/__jac/call/{space}/api/{function}",
        json.dumps({"args": args}).encode(), {"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, json.load(r)["data"]
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()[:200]


def check(what, ok, detail=""):
    print(f"{'ok' if ok else 'FAILED'}: {what} {detail}")
    if not ok:
        sys.exit(1)


if mode == "write":
    check("one instance adds", call(ports[0], "add", name="first") == (200, 1))
    check("the other sees it", call(ports[1], "names") == (200, ["first"]))
    check("and counts", call(ports[1], "hit") == (200, 1))
    kept, replies, lock = ["first"], {}, threading.Lock()

    def work(k):
        for i in range(10):
            name = f"w{k}-{i}"
            for what, got in (("add", call(ports[k % 2], "add", name=name)), ("hit", call(ports[k % 2], "hit"))):
                with lock:
                    replies[(what, got[0])] = replies.get((what, got[0]), 0) + 1
                    if (what, got[0]) == ("add", 200):
                        kept.append(name)
                    if got[0] not in (200, 409):
                        print("unexpected reply:", what, got)

    threads = [threading.Thread(target=work, args=(k,)) for k in range(6)]
    [t.start() for t in threads]
    [t.join() for t in threads]
    check("each call was kept or refused whole", all(code in (200, 409) for _, code in replies), str(replies))
    hits = 1 + replies.get(("hit", 200), 0)
    with open("expected.json", "w") as f:
        json.dump({"names": sorted(kept), "hits": [hits]}, f)
want = json.load(open("expected.json"))
for port in ports:
    status, names = call(port, "names")
    check("every add that succeeded is there once, and no other", status == 200 and sorted(names) == want["names"],
          f"({len(names)} of {len(want['names'])})")
    check("no count was lost", call(port, "hits") == (200, want["hits"]), str(want["hits"]))
