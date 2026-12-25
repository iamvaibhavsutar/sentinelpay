# 1. Credits, accounts and tools

## 1.1 Your AWS money (from your screenshots, 25 Dec 2026)
- About **$97.58** estimated credit left; **67 days** left on the Free plan (about 2 March 2027).
  Target: finish and record everything by **15 February**.
- The credit rows show expiry in **August 2027**, but the **Free plan** ends after 6 months. Then the
  account is closed unless you upgrade. Upgrading keeps unused credits, but real charges start when they run out.
- **Earn up to $80 more:** Console Home → *Explore AWS* widget. You have the RDS one. Do EC2, Lambda,
  Bedrock and Budgets ($20 each), if the widget still offers them. Terminate the EC2 instance afterwards.
- Never enable AWS Organizations, Control Tower or IAM Identity Center on a Free plan: it upgrades the account.

### Estimated cost per lab hour (ap-south-1, approximate list prices)
| Item | $/hour |
|---|---|
| EKS control plane | 0.100 |
| 2 x m7i-flex.large | 0.202 |
| NAT Gateway | 0.056 |
| Load balancer + public IPv4 | 0.039 |
| RDS db.t4g.micro | 0.018 |
| **Total** | **about 0.42** (plus small data and log charges) |

100 lab hours ≈ $42. Your existing resources cost about $7.86 a month (≈ $16 to March).
97.58 − 42 − 16 ≈ **$39 spare**. Left running 24x7, this stack is about $10 a day and empties the credit in about 8 days.
**Always destroy after a session.** Cheaper mode: `export TF_VAR_private_nodes=false` (no NAT).

First, check for old things that are still billing (your earlier kube-* fleet and bank project):
```bash
aws ec2 describe-instances --region ap-south-1 --query 'Reservations[].Instances[].[Tags[?Key==`Name`]|[0].Value,State.Name]' --output table
aws rds describe-db-instances --region ap-south-1 --query 'DBInstances[].DBInstanceIdentifier'
aws ec2 describe-volumes --region ap-south-1 --query 'Volumes[].[VolumeId,Size,State]' --output table
```

## 1.2 AWS login
Console: top-right account menu → *Security credentials* → *Assign MFA device* (protects the root user).
Then IAM → *Users* → *Create user* `vaibhav-admin` → attach `AdministratorAccess` (lab shortcut; prod uses
least-privilege roles) → *Security credentials* → *Create access key* → *CLI*.
```bash
aws configure            # key, secret, region ap-south-1, output json
aws sts get-caller-identity   # must show your account, not root
```
Never paste keys into Git or chat.

## 1.3 Azure account — create it LATE
The $200 credit lasts only **30 days**. Do all AWS and local work first; sign up around **mid-January**.
1. Open azure.microsoft.com/free → **Try Azure for free** → sign in with a new or existing Microsoft account.
2. Country **India**, verify phone, add a **credit card or non-prepaid debit card** (identity check).
3. Portal → *Subscriptions*: you should see the free trial. Copy the **Subscription ID**.
4. Portal → *Cost Management* → *Budgets* → *Add*: $50 monthly, alerts at 50% and 80% to your email.
5. Note the limits: **4 vCPU total** on a free trial, and no quota increase without upgrading to pay-as-you-go.
   After 30 days, upgrade or the services are disabled. If you upgrade, delete resources you don't need.
```bash
az login
az account set --subscription <SUBSCRIPTION_ID>
export ARM_SUBSCRIPTION_ID=<SUBSCRIPTION_ID>
for p in Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.DBforPostgreSQL Microsoft.Storage Microsoft.Network Microsoft.ManagedIdentity; do az provider register -n $p; done
az vm list-skus -l centralindia --size Standard_B2s --query '[].name' -o tsv   # is the VM size offered?
```

## 1.4 Tools (Ubuntu / WSL)
Install from each project's official page: AWS CLI v2, Azure CLI, Terraform ≥1.10, kubectl 1.36, Helm,
Docker, kind, k6, Python 3.12, Git. Check:
```bash
aws --version; az version; terraform version; kubectl version --client; helm version; docker version; kind version; k6 version
```

## 1.5 GitHub
Create an empty public repo `sentinelpay` under `iamvaibhavsutar`, then:
```bash
cd sentinelpay && git init -b main && git add . && git commit -m "initial platform"
git remote add origin https://github.com/iamvaibhavsutar/sentinelpay.git && git push -u origin main
./scripts/github-ids.sh iamvaibhavsutar sentinelpay   # prints two IDs for Terraform
```
The first CI run fails until Phase 2 sets the variables. That is expected.
