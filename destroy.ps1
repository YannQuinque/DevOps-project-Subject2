$ErrorActionPreference = "Stop"

if (-not $env:ARM_SUBSCRIPTION_ID) { throw "Variable ARM_SUBSCRIPTION_ID non définie" }

Write-Host "==> Suppression de toute l'infrastructure"
terraform -chdir=infra destroy -auto-approve -input=false
if ($LASTEXITCODE -ne 0) { throw "Échec : terraform destroy" }

kubectl config use-context minikube
Write-Host "==> Infrastructure supprimée"