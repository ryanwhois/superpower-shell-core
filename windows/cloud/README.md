# Windows Cloud Module

[![Test PowerShell Scripts](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/test-powershell-scripts.yml)
[![Run Test Suite](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml/badge.svg)](https://github.com/ryanwhois/superpower-shell-core/actions/workflows/run-test-suite.yml)

Multi-cloud discovery scripts for AWS, Azure, and GCP that quickly export inventories, IAM posture, storage exposure, and security controls.

## Tools

| Tool                       | Purpose                                               | Key Parameters                                 | Inputs                         | Outputs                     |
| -------------------------- | ----------------------------------------------------- | ---------------------------------------------- | ------------------------------ | --------------------------- |
| AWS EC2 Inventory          | Export EC2 instance metadata.                         | `OutputCsv`                                    | AWS credentials/profile.       | CSV instance inventory.     |
| AWS IAM User Audit         | List IAM users with key rotation age.                 | `OutputCsv`                                    | AWS credentials/profile.       | CSV IAM posture.            |
| AWS S3 Bucket Audit        | Summarize S3 buckets and ACL posture.                 | `OutputCsv`                                    | AWS credentials/profile.       | CSV S3 inventory.           |
| Azure AD User Audit        | Export Azure AD users and roles.                      | `OutputCsv`                                    | Azure login context.           | CSV user inventory.         |
| Azure Resource Inventory   | Inventory Azure resources in a subscription or group. | `SubscriptionId`, `ResourceGroup`, `OutputCsv` | Azure login context.           | CSV resource list.          |
| Azure Storage Inventory    | Enumerate storage accounts and access posture.        | `SubscriptionId`, `OutputCsv`                  | Azure login context.           | CSV storage inventory.      |
| Azure VM Inventory         | Export VM instances and power state.                  | `SubscriptionId`, `OutputCsv`                  | Azure login context.           | CSV VM inventory.           |
| Cloud Backup Status        | Snapshot cloud backup health by provider.             | `Provider`, `OutputCsv`                        | Provider credentials.          | CSV backup status.          |
| Cloud Cost Summary         | Quick cost overview by provider.                      | `Provider`, `OutputCsv`                        | Provider billing APIs.         | CSV cost summary.           |
| Cloud DNS Inventory        | Enumerate DNS zones/records.                          | `Provider`, `OutputCsv`                        | Provider DNS APIs.             | CSV DNS records.            |
| Cloud Inventory Quickstart | Run default cross-cloud inventory in one go.          | *(none)*                                       | Provider contexts set on host. | CSV bundles in working dir. |
| Cloud Inventory Suite      | Orchestrate full multi-cloud inventory run.           | *(none)*                                       | Provider contexts set on host. | Suite of CSV exports.       |
| Cloud Logs Export          | Export recent audit logs by provider.                 | `Provider`, `OutputCsv`                        | Provider log APIs.             | CSV audit log extracts.     |
| Cloud Security Group Audit | List inbound/outbound security group rules.           | `Provider`, `OutputCsv`                        | Provider network APIs.         | CSV SG rules and exposure.  |
| Cloud Tag Audit            | Review tag completeness and hygiene.                  | `Provider`, `OutputCsv`                        | Provider resource listings.    | CSV tag coverage.           |
| Cloud Vulnerability Scan   | Pull vulnerability findings summaries.                | `Provider`, `OutputCsv`                        | Provider vuln/inspector APIs.  | CSV vulnerability results.  |
| GCP IAM User Audit         | Export IAM users and roles.                           | `Project`, `OutputCsv`                         | GCP auth context.              | CSV IAM posture.            |
| GCP List VMs               | Inventory GCP compute instances.                      | `Project`, `OutputCsv`                         | GCP auth context.              | CSV VM inventory.           |
| GCP Storage Bucket Audit   | Summarize bucket exposure and encryption.             | `Project`, `OutputCsv`                         | GCP auth context.              | CSV storage posture.        |

## Examples

### Run Cloud Inventory Quickstart
Fire a default, provider-aware inventory sweep.

```powershell
pwsh ./windows/cloud/cloud-inventory-quickstart.ps1
```

```
AWS EC2 inventory saved to aws-ec2.csv
Azure VM inventory saved to azure-vms.csv
GCP VM inventory saved to gcp-vms.csv
```

### Audit Cloud Security Groups
Export security group exposure for AWS.

```powershell
pwsh ./windows/cloud/cloud-security-group-audit.ps1 -Provider AWS -OutputCsv aws-sg.csv
```

```
GroupId,Direction,Protocol,PortRange,Source
sg-12345,Inbound,TCP,22,0.0.0.0/0
```

### Inventory Azure Resources
Scope to one subscription and export all resources.

```powershell
pwsh ./windows/cloud/azure-resource-inventory.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -OutputCsv azure-resources.csv
```

```
Name,Type,ResourceGroup,Location,Tags
prod-vnet,Microsoft.Network/virtualNetworks,rg-network,westus2,env=prod
```

## Navigation

- [Windows Toolkit Modules](../README.md)
- [Repository README](../../README.md)
- [Documentation Index](../../docs/README.md)
- [Linux Toolkit Modules](../../linux/README.md)
