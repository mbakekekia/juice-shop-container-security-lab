# Patched ("hardened") build of OWASP Juice Shop, for a before/after comparison.
# It keeps the app's intentional *code* vulnerabilities (they are the training
# content) but fixes the *known-vulnerable components* Trivy reports.

# 1. Take the published app and patch its npm dependencies
FROM node:24-trixie-slim AS patch
COPY --from=bkimminich/juice-shop:latest /juice-shop /juice-shop
COPY patch-deps.sh patch-code.sh /tmp/
RUN sh /tmp/patch-deps.sh && sh /tmp/patch-code.sh

# 2. Put it on a freshly rebuilt distroless base (current Debian 13 security fixes)
FROM gcr.io/distroless/nodejs24-debian13:latest
WORKDIR /juice-shop
COPY --from=patch --chown=65532:0 /juice-shop .
USER 65532
EXPOSE 3000
CMD ["/juice-shop/build/app.js"]
