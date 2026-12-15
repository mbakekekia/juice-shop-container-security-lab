#!/bin/sh
# Smoke test: original Juice Shop (already running on :3000) vs hardened image (started on :3001).
# Usage: sh smoke-test.sh   (needs docker, curl, jq)
docker rm -f jsh-test >/dev/null 2>&1
docker run -d --name jsh-test -p 127.0.0.1:3001:3000 juice-shop-hardened:latest >/dev/null
for i in $(seq 1 60); do curl -sf -o /dev/null http://127.0.0.1:3001/ && break; sleep 3; done
B64() { printf '%s' "$1" | base64 -w0 | tr '+/' '-_' | tr -d '='; }
NONE="$(B64 '{"typ":"JWT","alg":"none"}').$(B64 '{"data":{"id":1,"email":"admin@juice-sh.op","role":"admin"},"iat":1700000000}')."
EMAIL="smoke$(date +%s)@lab.test"; PW="T$(head -c9 /dev/urandom | base64 | tr -dc A-Za-z0-9)1!"
for P in 3000 3001; do
  U=http://127.0.0.1:$P
  echo "== port $P"
  echo "home page:           $(curl -s -o /dev/null -w %{http_code} $U/)"
  echo "register:            $(curl -s -o /dev/null -w %{http_code} -H 'Content-Type: application/json' -d "{\"email\":\"$EMAIL\",\"password\":\"$PW\",\"passwordRepeat\":\"$PW\"}" $U/api/Users/)"
  TOK=$(curl -s -H 'Content-Type: application/json' -d "{\"email\":\"$EMAIL\",\"password\":\"$PW\"}" $U/rest/user/login | jq -r '.authentication.token // empty')
  echo "login (JWT issued):  $([ -n "$TOK" ] && echo yes || echo NO)"
  echo "API with real token: $(curl -s -o /dev/null -w %{http_code} -H "Authorization: Bearer $TOK" $U/api/Cards/)"
  echo "API with no token:   $(curl -s -o /dev/null -w %{http_code} $U/api/Cards/)"
  echo "API with forged alg=none token: $(curl -s -o /dev/null -w %{http_code} -H "Authorization: Bearer $NONE" $U/api/Cards/)"
  echo "search (SQL injection, code flaw kept on purpose): $(curl -s -o /dev/null -w %{http_code} "$U/rest/products/search?q=%27))--")"
done
docker logs jsh-test 2>&1 | grep -iE "error|exception" | head -5
docker rm -f jsh-test >/dev/null   # clean up the test container
