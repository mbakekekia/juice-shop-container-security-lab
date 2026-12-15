#!/bin/sh
# Swaps vulnerable npm packages inside an already-built Juice Shop for fixed
# versions, in place. Each package is installed in a throwaway folder (with its
# own dependencies) and moved to exactly the path Trivy reported.
set -eu
NM=/juice-shop/node_modules

swap() { # swap <npm spec> <path under node_modules>
  spec=$1; target=$NM/$2
  name=$(echo "$spec" | sed -E 's/^(@?[^@]+)@.*/\1/')
  tmp=$(mktemp -d)
  (cd "$tmp" && npm init -y >/dev/null && \
   npm install "$spec" --omit=dev --ignore-scripts --no-audit --no-fund --loglevel=error >/dev/null)
  rm -rf "$target"; mkdir -p "$(dirname "$target")"
  mv "$tmp/node_modules/$name" "$target"
  rm -rf "$tmp/node_modules/.bin" "$tmp/node_modules/.package-lock.json"
  if [ -n "$(ls -A "$tmp/node_modules")" ]; then         # its own dependencies
    mkdir -p "$target/node_modules"
    cp -a "$tmp/node_modules/." "$target/node_modules/"
  fi
  rm -rf "$tmp"
  # top-level package: record the new version in package.json, so the app's own
  # startup check (validateDependencies) accepts it and the manifest stays truthful
  case "$2" in */*node_modules*) ;; *)
    node -e "const f='/juice-shop/package.json',p=require(f),n='$name',v=require('$target/package.json').version;
      for (const k of ['dependencies','optionalDependencies']) if (p[k] && p[k][n]) p[k][n]=v;
      require('fs').writeFileSync(f, JSON.stringify(p, null, 2)+'\\n')" ;;
  esac
  echo "patched $2 -> $(node -p "require('$target/package.json').version")"
}

# Critical / High
swap crypto-js@^4.2.0            crypto-js
swap jsonwebtoken@^9.0.2         jsonwebtoken                 # code change: see patch-code.sh
swap jws@^4.0.1                  jws                          # code change: see patch-code.sh
swap express-jwt@^8.5.1          express-jwt                  # code change; drops nested jsonwebtoken 0.1.0 + moment 2.0.0
swap sanitize-html@^2.18.0       sanitize-html                # drops nested lodash 2.4.2
swap base64url@^3.0.1            base64url
swap engine.io@^6.6.13           engine.io                    # brings a fixed ws
swap ws@^8.23.0                  ethers/node_modules/ws
swap ws@^8.23.0                  socket.io-adapter/node_modules/ws
swap tar@^8.0.2                  sqlite3/node_modules/tar     # only used when sqlite3 is installed
# Medium / Low
swap glob@^14.0.6                sqlite3/node_modules/glob
swap uuid@^11.1.1                uuid
swap @tootallnate/once@^2.0.1    @tootallnate/once
