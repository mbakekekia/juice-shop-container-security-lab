# Container Security Lab: Scanning OWASP Juice Shop with Trivy

[![Trivy security scan](https://github.com/mbakekekia/juice-shop-container-security-lab/actions/workflows/trivy.yml/badge.svg)](https://github.com/mbakekekia/juice-shop-container-security-lab/actions/workflows/trivy.yml)

A home lab where I built an isolated Docker environment, deployed a deliberately
vulnerable web application, and used **Trivy** to find, rank and explain the
known vulnerabilities in its container image. I then **built a patched image
that cuts the findings from 150 to 47** (criticals 7 → 1, highs 42 → 0) and
proved the app still works.

**Skills shown:** Linux administration · Docker & Docker Compose · container
management with Portainer · vulnerability scanning (Trivy) · CVE triage and
risk prioritisation · remediation planning · dependency patching · multi-stage
Docker builds · GitHub Actions (DevSecOps) · technical write-up

---

## 1. Lab architecture

```mermaid
flowchart LR
    W["Windows 11 host"] -->|VirtualBox NAT| VM["Ubuntu 26.04 LTS VM<br/>(Ubuntu Lab)"]
    VM --> D["Docker Engine 29.9<br/>Compose v5.6"]
    D --> J["OWASP Juice Shop<br/>127.0.0.1:3000"]
    D --> P["Portainer CE (LTS)<br/>127.0.0.1:9443"]
    VM --> T["Trivy 0.76.2<br/>image scanner"]
    T -. scans .-> J
```

| Component | Role |
|---|---|
| **VirtualBox VM (Ubuntu)** | Isolates the vulnerable app from my real machine and network. |
| **Docker Engine** | Runs the applications as containers. |
| **OWASP Juice Shop** | An intentionally insecure web shop used for security training. |
| **Portainer CE** | Web dashboard to manage containers, images and volumes. |
| **Trivy** | Open-source scanner that checks image packages against CVE databases. |

## 2. What I did

1. **Built the VM** – Ubuntu in VirtualBox, NAT networking only, so nothing in
   the lab is reachable from my home network.
2. **Installed Docker** with the official convenience script, verified it with
   `hello-world`, and added my user to the `docker` group.
3. **Deployed Portainer** to manage the Docker host through a web UI
   (troubleshot a missing host-port mapping and the initial admin setup along the way).
4. **Deployed OWASP Juice Shop**, bound to `127.0.0.1` so only the VM can reach it.
5. **Installed Trivy** from Aqua Security's signed apt repository.
6. **Scanned the Juice Shop image** on **27 Nov 2026**, and again on
   **14 Dec 2026** to see how the risk changed over time.
7. **Analysed and prioritised** the findings and wrote a remediation plan (below).
8. **Codified the lab** in [`docker-compose.yml`](docker-compose.yml) so anyone
   can rebuild it with one command.
9. **Fixed the components:** built a hardened image, re-scanned it and
   smoke-tested it against the original ([section 6](#6-fixing-it-a-hardened-image-before--after)).
10. **Automated scanning** with a GitHub Actions pipeline ([section 7](#7-automated-scanning-pipeline-devsecops)).

## 3. Reproduce the lab

```bash
# On a Linux host or VM with Docker installed
git clone https://github.com/mbakekekia/juice-shop-container-security-lab.git
cd juice-shop-container-security-lab
docker compose up -d

# Juice Shop:  http://127.0.0.1:3000
# Portainer:   https://127.0.0.1:9443  (create the admin user within 5 minutes)

# Scan the image (Trivy installed)
trivy image --scanners vuln bkimminich/juice-shop
trivy image --scanners vuln --format json -o report.json bkimminich/juice-shop
```

> ⚠️ Juice Shop is **deliberately vulnerable**. Only run it on an isolated
> machine or VM, never on a public network.

## 4. Results

**Image:** `bkimminich/juice-shop:latest` (v20.4.0-SNAPSHOT, built 19 Nov 2026,
Debian 13.7 base, 527 MB)

### Scan of 14 Dec 2026: 150 vulnerabilities

```mermaid
pie showData title Findings by severity (14 Dec 2026)
    "Critical" : 7
    "High" : 42
    "Medium" : 75
    "Low" : 23
    "Unknown" : 3
```

| Layer | Critical | High | Medium | Low | Unknown | Total |
|---|---:|---:|---:|---:|---:|---:|
| OS packages (Debian 13.7) | 0 | 4 | 50 | 20 | 3 | **77** |
| Node.js libraries (npm) | 7 | 38 | 25 | 3 | 0 | **73** |
| **Total** | **7** | **42** | **75** | **23** | **3** | **150** |

**106 of the 150 (71%) already have a fixed version available**, including 6 of
the 7 criticals and all 42 highs.

### The same image, 17 days apart

| Scan date | OS | Node.js | Critical | High | Total |
|---|---:|---:|---:|---:|---:|
| 27 Nov 2026 | 71 | 54 | 7 | 24 | **125** |
| 14 Dec 2026 | 77 | 73 | 7 | 42 | **150** |

The image did not change, yet it gained **25 new findings**, 18 of them high.
New CVEs are published every day, so an image that was "clean enough" at build
time gets riskier while it sits unchanged. **Scanning has to be continuous, not a
one-off gate.**

### Most important findings

| Severity | Package | Installed → Fixed | What it means |
|---|---|---|---|
| Critical | `jsonwebtoken` | 0.1.0 / 0.4.0 → 4.2.2 | CVE-2015-9235: an attacker can alter a login token and skip signature checks, which is an **authentication bypass**. |
| Critical | `crypto-js` | 3.3.0 → 4.2.0 | CVE-2023-46233: PBKDF2 is ~1,000× weaker than specified, so **password hashes are easy to crack**. |
| Critical | `lodash` | 2.4.2 → 4.17.12 | CVE-2019-10744: **prototype pollution**, which can change app behaviour or lead to code execution. |
| Critical | `marsdb` | 0.6.11 → *no fix* | GHSA-5mrr-rgp6-x4gr: **command injection**. The package is abandoned, so it must be replaced. |
| Critical | `tar` | 6.2.1 → 7.5.19 | CVE-2026-59873: denial of service via a gzip bomb (plus 24 more `tar` CVEs, mostly path traversal). |
| High | `express-jwt`, `jws` | → 6.0.0 / 3.2.3 | Authorization bypass and forgeable tokens: more ways around login. |
| High | `libc6`, `libssl3t64`, `libzstd1` | Debian security updates | Privilege escalation in glibc, OpenSSL denial of service, zstd info leak. |

**Pattern:** the most serious problems cluster around **authentication and
crypto** (`jsonwebtoken`, `jws`, `express-jwt`, `crypto-js`). Several are
**intentional** in Juice Shop, because they power its hacking challenges, such as
forging JWTs. In a real product, this is the area I would fix first.

## 5. Remediation plan (as if this were a production app)

| Priority | Action | Fixes |
|---|---|---|
| **P1 – now** | Upgrade `jsonwebtoken` ≥ 9.0.0, `express-jwt` ≥ 6.0.0, `jws` ≥ 3.2.3, `crypto-js` ≥ 4.2.0 | All auth and crypto criticals and highs |
| **P1 – now** | Remove `marsdb` (no fix exists) and replace it with a maintained datastore | Command injection |
| **P2 – this sprint** | Upgrade `lodash` ≥ 4.17.21, `tar` ≥ 8.0.2, `sanitize-html` (latest 2.x), `moment` ≥ 2.29.4, `ws` ≥ 8.23 | 45+ findings |
| **P2 – this sprint** | Rebuild on an updated `debian:13` / distroless Node base (`apt-get upgrade` at build time) | 36 fixable OS findings |
| **P3 – process** | Add Trivy to CI (`--exit-code 1 --severity CRITICAL,HIGH`) and run scheduled weekly re-scans | Stops regressions and catches new CVEs |
| **P3 – hardening** | Run as non-root, read-only root filesystem, drop capabilities, keep `127.0.0.1` binding | Limits damage if exploited |

**Lab hardening I applied:** the services are bound to `127.0.0.1`, and the VM
uses NAT only. I noted that Portainer's mounted `docker.sock` gives it full
control of the host, which is acceptable in a lab but needs strong admin
credentials and restricted access anywhere else.

## 6. Fixing it: a hardened image (before / after)

Finding problems is half the job. To show the remediation plan actually works,
I built a patched copy of the image from [`hardened/`](hardened/), re-scanned it
with the same Trivy version and database, and tested that the app still runs.

**How the [`Dockerfile`](hardened/Dockerfile) works** (multi-stage build):

1. **Patch stage** (`node:24-trixie-slim`): copies the published app out of
   `bkimminich/juice-shop:latest`, then [`patch-deps.sh`](hardened/patch-deps.sh)
   swaps each vulnerable npm package for a fixed version **at exactly the path
   Trivy reported**, including nested copies such as `sqlite3/node_modules/tar`.
2. **Code changes** ([`patch-code.sh`](hardened/patch-code.sh)): the newer JWT
   libraries have breaking API changes, so four lines of `lib/insecurity.js`
   were updated. Most importantly, token verification now **pins the expected
   algorithm** (`algorithms: ['RS256']`). Every edit is checked, and the build fails
   if one doesn't apply.
3. **Runtime stage:** the patched app is copied onto a **freshly rebuilt
   distroless Node 24 / Debian 13.8 base**, which picks up the upstream OS
   security fixes. It still runs as non-root user `65532`, with no shell or
   package manager in the image.

### Results (same scanner, same database, 14 Dec 2026)

| Severity | Original | Hardened | Change |
|---|---:|---:|---:|
| Critical | 7 | **1** | −6 |
| High | 42 | **0** | −42 |
| Medium | 75 | **30** | −45 |
| Low | 23 | **13** | −10 |
| Unknown | 3 | **3** | 0 |
| **Total** | **150** | **47** | **−69%** |
| Fixable ("one upgrade away") | 106 | **3** | −103 |

```mermaid
xychart-beta
    title "Vulnerabilities by severity: original vs hardened"
    x-axis ["Critical", "High", "Medium", "Low"]
    y-axis "Findings" 0 --> 80
    bar [7, 42, 75, 23]
    bar [1, 0, 30, 13]
```

- **OS layer:** 77 → 41. All 36 fixable findings are gone (glibc, OpenSSL, zstd).
  The remaining 41 have no Debian fix yet.
- **Node.js layer:** 73 → 6. The remaining six are accepted risks with a reason:

| Package | Severity | Why it is still there |
|---|---|---|
| `marsdb` 0.6.11 | Critical | No fixed version exists. The fix is to replace the datastore (code change). |
| `notevil` 1.3.3, `hbs` 4.4.0 | Medium | No fixed version exists. |
| `file-type` 16.5.4 | Medium | The fix (v21) is ESM-only and needs a code migration. |
| `glob` 7.2.3 (under `rimraf`) | Medium | The fix (v14) breaks `rimraf` 3's callback API. |
| `messageformat` 2.3.0 | Low | The only fix is a 3.0 *beta*, so I won't ship a pre-release for a Low. |

### Does it still work? Smoke test

[`smoke-test.sh`](hardened/smoke-test.sh) runs the original (port 3000) and the
hardened image (port 3001) side by side:

| Check | Original | Hardened |
|---|---|---|
| Home page | 200 ✅ | 200 ✅ |
| Register a user | 201 ✅ | 201 ✅ |
| Log in (JWT issued) | yes ✅ | yes ✅ |
| API with a valid token | 200 ✅ | 200 ✅ |
| API with no token | 401 ✅ | 401 ✅ |
| **API with a forged `alg: none` admin token** | **200 ❌ accepted** | **401 ✅ rejected** |
| SQL-injection search (code flaw, unchanged) | 200 | 200 |

The forged-token row is the real proof: upgrading `express-jwt` and pinning the
algorithm **closes an authentication bypass** that let anyone pose as admin.
The last row is a reminder that **patching components doesn't fix flaws in
your own code**. SQL injection needs a code fix, and an image scanner can't
find it. That's where application testing (SAST/DAST, pentesting) comes in.

**Trade-offs I made, as I would document them for a team:**
- I kept the app's 1024-bit RSA JWT key (`allowInsecureKeySizes: true`),
  because Juice Shop's challenges depend on it. In production I would generate
  a 2048-bit or larger key pair instead.
- Some Juice Shop hacking challenges (for example JWT forgery) no longer work in
  the hardened image. That's the point: it is the "after" picture, and the
  original image stays available for practice.
- The pipeline later flagged a new critical (`proxy-addr` 2.0.7, CVE-2026-90711)
  that was published after this local scan. The fix is one more `swap` line in
  `patch-deps.sh`, so the process above handles new CVEs the same way.

Reports: [`hardened.txt`](reports/2026-12-14-trivy-juice-shop-hardened.txt) ·
[`hardened.html`](reports/2026-12-14-trivy-juice-shop-hardened.html) ·
[`hardened.json`](reports/2026-12-14-trivy-juice-shop-hardened.json) ·
[`hardened.sarif`](reports/2026-12-14-trivy-juice-shop-hardened.sarif)

### Reproduce

```bash
cd hardened
docker build -t juice-shop-hardened .        # ~10 min on a small VM
trivy image juice-shop-hardened              # compare with bkimminich/juice-shop
sh smoke-test.sh                             # needs the original running on :3000
```

## 7. Automated scanning pipeline (DevSecOps)

The [`trivy.yml`](.github/workflows/trivy.yml) GitHub Actions workflow puts the
lesson from section 4 into practice: **scanning is continuous, not a one-off.**

| Trigger | Why |
|---|---|
| Every push and pull request | Catch problems before they are merged. |
| **Every Monday (schedule)** | Catch *newly published* CVEs in an image that hasn't changed. |
| Manual (`workflow_dispatch`) | Re-scan on demand. |

What each run does:

1. **Scans the Juice Shop image** with a pinned Trivy version (0.76.2, the
   same version used in the lab).
2. **Uploads the results as SARIF to GitHub's Security tab**
   (*Security → Code scanning*), so every finding can be tracked, triaged and
   dismissed, just like in a real security team.
3. **Writes a severity summary** (counts plus every critical finding) to the run's
   summary page.
4. **Keeps the full JSON and table reports** as downloadable artifacts for 30 days.
5. **Runs a security gate** that fails on any *fixable* critical vulnerability.
   Juice Shop is intentionally vulnerable, so in this lab the gate reports
   without blocking. In a real project, removing one line
   (`continue-on-error: true`) turns it into a hard merge blocker.
6. **Scans the repository for leaked secrets** (passwords, API keys, tokens)
   and fails if any are committed.

The workflow follows least-privilege practice: it is read-only by default, and
only the scan job gets `security-events: write` to upload its results.

## 8. Screenshots

| OWASP Juice Shop | Portainer |
|---|---|
| ![Juice Shop](screenshots/juice-shop-home.png) | ![Portainer](screenshots/portainer-login.png) |

**Trivy HTML report:**
![Trivy report](screenshots/trivy-html-report.png)

## 9. Repository contents

```
├── .github/workflows/trivy.yml           # CI: image scan, SARIF upload, gate, secret scan
├── docker-compose.yml                    # rebuild the lab in one command
├── hardened/
│   ├── Dockerfile                        # multi-stage patched build
│   ├── patch-deps.sh                     # swaps vulnerable npm packages for fixed ones
│   ├── patch-code.sh                     # JWT API changes + algorithm pinning
│   └── smoke-test.sh                     # original vs hardened functional test
├── reports/
│   ├── 2026-11-27-trivy-juice-shop.txt   # first scan (table)
│   ├── 2026-12-14-trivy-juice-shop.txt   # second scan (table)
│   ├── 2026-12-14-trivy-juice-shop.html  # second scan (HTML, open in a browser)
│   ├── 2026-12-14-trivy-juice-shop.json  # second scan (machine-readable)
│   ├── 2026-12-14-trivy-juice-shop.sarif # second scan (for GitHub code scanning)
│   └── 2026-12-14-trivy-juice-shop-hardened.{txt,html,json,sarif}  # after patching
└── screenshots/
```

## 10. What I learned

- How container images layer an OS **and** an application dependency tree, and
  why vulnerabilities live in both.
- **Severity alone isn't priority.** A critical denial-of-service in an unused
  code path matters less than a high authentication bypass on the login endpoint.
- "Fixed version available" is the cheapest win. 71% of these findings are one
  upgrade away.
- Vulnerability counts drift upward on an unchanged image, so scanning belongs
  in CI **and** on a schedule.
- **Upgrades break things.** Three of the fixes needed code changes, and the app's
  own startup check rejected new versions until the manifest was updated. That's
  why a smoke test belongs next to every patch.
- **Patching components ≠ secure app.** It removed 69% of the findings but none
  of the app's own code flaws (SQL injection still works).
- Practical Docker troubleshooting: port publishing, volumes, the Docker socket,
  and group permissions.

## Next steps

- [ ] Exploit selected Juice Shop challenges (SQL injection, XSS, JWT forgery) and
      map each one back to the CVEs above
- [x] Add a GitHub Actions workflow that runs Trivy on every push ([done](#7-automated-scanning-pipeline-devsecops))
- [x] Rebuild a hardened Juice Shop image and compare scan results before and after ([done](#6-fixing-it-a-hardened-image-before--after))
- [ ] Replace `marsdb` and `notevil` (no fixes exist) and migrate to ESM `file-type` 21
- [ ] Generate a 2048-bit JWT key pair and build the hardened image in CI

---

*Tools: VirtualBox · Ubuntu 26.04 LTS · Docker 29.9 · Docker Compose v5.6 ·
Portainer CE LTS · Trivy 0.76.2 · OWASP Juice Shop 20.4.0-SNAPSHOT*
