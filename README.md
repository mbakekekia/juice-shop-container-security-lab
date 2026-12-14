# Container Security Lab: Scanning OWASP Juice Shop with Trivy

[![Trivy security scan](https://github.com/mbakekekia/juice-shop-container-security-lab/actions/workflows/trivy.yml/badge.svg)](https://github.com/mbakekekia/juice-shop-container-security-lab/actions/workflows/trivy.yml)

A home lab where I built an isolated Docker environment, deployed a deliberately
vulnerable web application, and used **Trivy** to find, rank and explain the
known vulnerabilities in its container image.

**Skills shown:** Linux administration · Docker & Docker Compose · container
management with Portainer · vulnerability scanning (Trivy) · CVE triage and
risk prioritisation · remediation planning · technical write-up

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

## 6. Automated scanning pipeline (DevSecOps)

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

## 7. Screenshots

| OWASP Juice Shop | Portainer |
|---|---|
| ![Juice Shop](screenshots/juice-shop-home.png) | ![Portainer](screenshots/portainer-login.png) |

**Trivy HTML report:**
![Trivy report](screenshots/trivy-html-report.png)

## 8. Repository contents

```
├── .github/workflows/trivy.yml           # CI: image scan, SARIF upload, gate, secret scan
├── docker-compose.yml                    # rebuild the lab in one command
├── reports/
│   ├── 2026-11-27-trivy-juice-shop.txt   # first scan (table)
│   ├── 2026-12-14-trivy-juice-shop.txt   # second scan (table)
│   ├── 2026-12-14-trivy-juice-shop.html  # second scan (HTML, open in a browser)
│   ├── 2026-12-14-trivy-juice-shop.json  # second scan (machine-readable)
│   └── 2026-12-14-trivy-juice-shop.sarif # second scan (for GitHub code scanning)
└── screenshots/
```

## 9. What I learned

- How container images layer an OS **and** an application dependency tree, and
  why vulnerabilities live in both.
- **Severity alone isn't priority.** A critical denial-of-service in an unused
  code path matters less than a high authentication bypass on the login endpoint.
- "Fixed version available" is the cheapest win. 71% of these findings are one
  upgrade away.
- Vulnerability counts drift upward on an unchanged image, so scanning belongs
  in CI **and** on a schedule.
- Practical Docker troubleshooting: port publishing, volumes, the Docker socket,
  and group permissions.

## Next steps

- [ ] Exploit selected Juice Shop challenges (SQL injection, XSS, JWT forgery) and
      map each one back to the CVEs above
- [x] Add a GitHub Actions workflow that runs Trivy on every push ([done](#6-automated-scanning-pipeline-devsecops))
- [ ] Rebuild a hardened Juice Shop image and compare scan results before and after

---

*Tools: VirtualBox · Ubuntu 26.04 LTS · Docker 29.9 · Docker Compose v5.6 ·
Portainer CE LTS · Trivy 0.76.2 · OWASP Juice Shop 20.4.0-SNAPSHOT*
