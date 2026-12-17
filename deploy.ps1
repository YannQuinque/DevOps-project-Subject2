$ErrorActionPreference = "Stop"

$Release     = "app"
$SecretsFile = "chart/secrets-prod.yaml"

function Assert-Success($Step) {
    if ($LASTEXITCODE -ne 0) { throw "Échec : $Step" }
}

# Prérequis
foreach ($tool in "terraform", "az", "kubectl", "helm") {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "$tool n'est pas installé" }
}
if (-not $env:ARM_SUBSCRIPTION_ID) { throw "Variable ARM_SUBSCRIPTION_ID non définie" }
if (-not (Test-Path $SecretsFile)) { throw "Fichier $SecretsFile introuvable" }

# 1. Infrastructure
Write-Host "==> Création du cluster AKS (5 à 10 minutes)"
terraform -chdir=infra init -input=false
Assert-Success "terraform init"
terraform -chdir=infra apply -auto-approve -input=false
Assert-Success "terraform apply"

$ResourceGroup = terraform -chdir=infra output -raw resource_group_name
$Cluster       = terraform -chdir=infra output -raw cluster_name

# 2. Connexion au cluster
Write-Host "==> Connexion au cluster $Cluster"
az aks get-credentials --resource-group $ResourceGroup --name $Cluster --overwrite-existing
Assert-Success "az aks get-credentials"

# 3. Application
Write-Host "==> Déploiement du chart Helm"
helm upgrade --install $Release ./chart -f $SecretsFile --wait --timeout 10m
Assert-Success "helm upgrade --install"

kubectl get pods,svc
$Ip = kubectl get service "$Release-api" -o jsonpath="{.status.loadBalancer.ingress[0].ip}"
Write-Host "==> Déploiement terminé : http://$Ip/docs"