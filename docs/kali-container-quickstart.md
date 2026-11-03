# Kali Container Quickstart

Build the repeatable Kali image:

```powershell
docker build -f linux/kali/Dockerfile -t superpower-shell-kali .
```

Run it with the repo mounted into `/workspace`:

```powershell
docker run --rm -it -v ${PWD}:/workspace superpower-shell-kali
```

Inspect the Kali package profiles and toolkit readiness:

```bash
bash ./linux/kali/list-package-profiles.sh
bash ./linux/kali/toolkit-self-check.sh --script-root ./linux
```

Plan package installation on a Kali, Debian, or Ubuntu host:

```bash
bash ./linux/kali/bootstrap-kali-toolkit.sh
```

Apply the plan explicitly:

```bash
bash ./linux/kali/bootstrap-kali-toolkit.sh --install --confirm-token I_UNDERSTAND_THE_RISK
```

Run the broader suite and generate the markdown report:

```bash
bash ./linux/tasks/run-linux-security-suite.sh --output-dir output/run-linux-security-suite
bash ./linux/tasks/generate-linux-security-report.sh --input-dir output/run-linux-security-suite
```

Use the authorized recon helpers only for approved lab targets:

```bash
bash ./linux/recon/authorized-dns-enum.sh --target demo.lab.internal
bash ./linux/recon/authorized-http-fingerprint.sh --target demo.lab.internal
bash ./linux/recon/authorized-tls-review.sh --target demo.lab.internal
bash ./linux/recon/authorized-surface-map.sh --target demo.lab.internal --enable-port-scan --acknowledge-authorized-use AUTHORIZED_LAB_USE
```

Inside the container, the Linux toolkit is also copied to `/opt/superpower-shell/linux`.
