#!/bin/sh
# Source changes the newer JWT libraries need. Each sed must match, or the build fails.
set -eu
cd /juice-shop/build
apply() { # apply <file> <sed expression> <text that must exist afterwards>
  sed -i "$2" "$1"; grep -qF "$3" "$1" || { echo "patch failed: $1"; exit 1; }
}
# express-jwt 8: named export, and algorithms must be pinned (stops alg=none / HS256 key confusion)
apply lib/insecurity.js \
  "s|(0, express_jwt_1.default)(({ secret: exports.publicKey }))|(0, express_jwt_1.expressjwt)({ secret: exports.publicKey, algorithms: ['RS256'] })|" \
  "algorithms: ['RS256']"
apply lib/insecurity.js \
  "s|(0, express_jwt_1.default)({ secret: '' + Math.random() })|(0, express_jwt_1.expressjwt)({ secret: '' + Math.random(), algorithms: ['HS256'] })|" \
  "algorithms: ['HS256']"
# jws 4: verify() needs the expected algorithm
apply lib/insecurity.js \
  "s|jws_1.default.verify(token, exports.publicKey)|jws_1.default.verify(token, 'RS256', exports.publicKey)|" \
  "jws_1.default.verify(token, 'RS256', exports.publicKey)"
# jsonwebtoken 9 refuses the app's 1024-bit RSA key. Juice Shop ships that key on
# purpose; a real fix is a new 2048+ bit key pair (left as a documented finding).
apply lib/insecurity.js \
  "s|{ expiresIn: '6h', algorithm: 'RS256' }|{ expiresIn: '6h', algorithm: 'RS256', allowInsecureKeySizes: true }|" \
  "allowInsecureKeySizes: true"
echo "code patched"
