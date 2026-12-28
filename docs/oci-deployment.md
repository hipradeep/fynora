# OCI Deployment Guide

## Server Details

- **Public IP**: `140.245.228.144`
- **User**: `ubuntu`
- **Hostname**: `testvnic`
- **OS**: Ubuntu 20.04.1 LTS (`x86_64`)
- **Key File (Windows)**: `C:\Users\hipradeep\.ssh\oracle_key.pem`
- **Key File (Repo)**: `docs/oci/oci_pen_key/oracle_key.pem`

## SSH Access

From Windows PowerShell:

```powershell
ssh -i C:\Users\hipradeep\.ssh\oracle_key.pem ubuntu@140.245.228.144
```

From a directory containing `oracle_key.pem`:

```bash
ssh -i oracle_key.pem ubuntu@140.245.228.144
```

## API Endpoint & Port

The Rust API binds to `0.0.0.0:<port>` and serves routes under `/fynora-api`:

```
http://140.245.228.144:<port>/fynora-api/...
```

Before external traffic can reach `<port>`:

1. Add an ingress rule for TCP `<port>` in the OCI VCN Security List (or Network Security Group).
2. Allow TCP `<port>` in the VM firewall (`iptables` / `ufw`) if enabled.

## Deploying `fynora-api`

1. Build a release binary for `x86_64-unknown-linux-gnu` (or `x86_64-unknown-linux-musl` for static linking).
   - Avoid compiling large Rust crates directly on the `VM.Standard.E2.1.Micro` instance; 952 MB RAM will hit OOM during `rustc` linking. Build locally or in CI and copy the binary.
2. Upload the binary via SCP:

```powershell
scp -i C:\Users\hipradeep\.ssh\oracle_key.pem target\x86_64-unknown-linux-musl\release\fynora-api ubuntu@140.245.228.144:~/fynora-api/
```

3. Run as a `systemd` service or inside `tmux`:

```bash
chmod +x ~/fynora-api/fynora-api
PORT=<port> ~/fynora-api/fynora-api
```

4. Verify from local machine:

```powershell
curl http://140.245.228.144:<port>/fynora-api/health
```
