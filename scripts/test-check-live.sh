#!/usr/bin/env bash
# Tests scripts/check-live.sh against a stand-in server on this machine (no real deploy). Each case names the
# behaviour it checks; the expected answers come from plan.md "The outside check".
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
a=$(printf 'a%.0s' {1..40}) b=$(printf 'b%.0s' {1..40})

# The stand-in answers from files in $work: "ready" (the status of /health/ready), "health" (the body of /health),
# "me" (the status of /v1/me). A file named "ready-after" holds a count of /health/ready calls to answer 503 before
# answering as "ready" says, for a deployment that takes over late.
cat >"$work/server.py" <<'EOF'
import http.server, os, sys
work = sys.argv[1]
def read(name):
    with open(os.path.join(work, name)) as f: return f.read().strip()
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def answer(self, status, body=""):
        self.send_response(int(status)); self.send_header("Content-Type", "application/json"); self.end_headers()
        self.wfile.write(body.encode())
    def do_GET(self):
        if self.path == "/health/ready":
            late = os.path.join(work, "ready-after")
            left = int(read("ready-after")) if os.path.exists(late) else 0
            if left > 0:
                with open(late, "w") as f: f.write(str(left - 1))
                return self.answer(503, '{"status":"not_ready","missing":["jobs_not_running"]}')
            return self.answer(read("ready"))
        if self.path == "/health": return self.answer(200, read("health"))
        if self.path == "/v1/me": return self.answer(read("me"))
        self.answer(404)
server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
print(server.server_address[1], flush=True)
server.serve_forever()
EOF
python3 "$work/server.py" "$work" >"$work/port" &
server_pid=$!
trap 'kill "$server_pid" 2>/dev/null; wait "$server_pid" 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 50); do [ -s "$work/port" ] && break; sleep 0.1; done
url="http://127.0.0.1:$(cat "$work/port")"
failures=0

# serve <ready> <health body> <me>: what the stand-in answers next.
serve() { echo "$1" >"$work/ready"; echo "$2" >"$work/health"; echo "$3" >"$work/me"; rm -f "$work/ready-after"; }

# expect pass|fail <name> <expected commit> [text the output must contain]
expect() {
  local want=$1 name=$2 commit=$3 text=${4:-} got
  if CHECK_LIVE_ATTEMPTS=3 CHECK_LIVE_PAUSE=0 "$here/check-live.sh" "$url" "$commit" >"$work/out" 2>&1; then
    got=pass
  else
    got=fail
  fi
  if [ "$got" = "$want" ] && { [ -z "$text" ] || grep -qF -- "$text" "$work/out"; }; then
    echo "ok   $name"
  else
    echo "FAIL $name (expected $want${text:+ saying \"$text\"}, got $got)"
    sed 's/^/     /' "$work/out"
    failures=$((failures + 1))
  fi
}

serve 200 "{\"status\":\"ok\",\"commit\":\"$a\"}" 401
expect pass "ready, the deployed commit, and /v1/me refused: passes" "$a" "runs $a"
expect fail "another commit answers (another project's token): fails, naming both" "$b" "answers with commit $a, expected $b"
serve 200 '{"status":"ok"}' 401
expect fail "a server without the commit field (an old deploy) fails" "$a" "answers with commit (none)"
serve 200 'not json' 401
expect fail "an answer that isn't JSON fails" "$a" "answers with commit (none)"
serve 503 "{\"status\":\"ok\",\"commit\":\"$a\"}" 401
expect fail "never ready fails" "$a" "answers 503, not 200"
serve 200 "{\"status\":\"ok\",\"commit\":\"$a\"}" 200
expect fail "/v1/me answering without a token fails" "$a" "answers 200, not 401"
serve 200 "{\"status\":\"ok\",\"commit\":\"$a\"}" 401
echo 2 >"$work/ready-after"
expect pass "a deployment that becomes ready on the third try passes" "$a" "runs $a"
expect fail "a short SHA is refused" "aaaaaaa" "isn't a full 40-character commit SHA"

[ "$failures" -eq 0 ] && echo "All check-live checks passed." || { echo "$failures check(s) failed."; exit 1; }
