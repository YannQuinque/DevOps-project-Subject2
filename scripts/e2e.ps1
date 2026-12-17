param(
    [string]$Release = "e2e",
    [string]$SecretsFile = "secrets.local.yaml",
    [int]$LocalPort = 8080,
    [switch]$Keep
)

$ErrorActionPreference = "Stop"
$base = "http://localhost:$LocalPort"
$pf = $null

function Check($condition, $message) {
    if (-not $condition) { throw "ECHEC : $message" }
    Write-Host "OK   : $message" -ForegroundColor Green
}

function Run($label, [scriptblock]$cmd) {
    Write-Host $label
    & $cmd
    if ($LASTEXITCODE -ne 0) { throw "ECHEC : $label" }
}

try {
    Run "1/5 Installation du chart" {
        helm upgrade --install $Release ./chart -f $SecretsFile
    }

    Run "2/5 Attente de PostgreSQL" {
        kubectl rollout status "deployment/${Release}-postgres" --timeout=180s
    }
    Run "    Attente de l'API" {
        kubectl rollout status "deployment/${Release}-api" --timeout=180s
    }

    Write-Host "3/5 Ouverture du port-forward"
    $pf = Start-Process kubectl -ArgumentList "port-forward", "svc/${Release}-api", "${LocalPort}:80" `
        -PassThru -WindowStyle Hidden

    $ready = $false
    foreach ($i in 1..30) {
        try {
            $h = Invoke-RestMethod "$base/health" -TimeoutSec 2
            if ($h.status -eq "ok") { $ready = $true; break }
        } catch { Start-Sleep -Seconds 2 }
    }
    Check $ready "/health répond ok (API + base joignables)"

    Write-Host "4/5 Tests fonctionnels"
    $body = @{ name = "item-e2e"; description = "cree par le test" } | ConvertTo-Json
    $created = Invoke-RestMethod "$base/items" -Method Post -ContentType "application/json" -Body $body
    Check ($created.name -eq "item-e2e") "POST /items crée un item"

    $list = Invoke-RestMethod "$base/items"
    Check (@($list | Where-Object { $_.id -eq $created.id }).Count -eq 1) "GET /items retrouve l'item"

    $one = Invoke-RestMethod "$base/items/$($created.id)"
    Check ($one.id -eq $created.id) "GET /items/{id} renvoie le bon item"

    Invoke-RestMethod "$base/items/$($created.id)" -Method Delete | Out-Null
    $status = 0
    try { Invoke-RestMethod "$base/items/$($created.id)" | Out-Null }
    catch { $status = $_.Exception.Response.StatusCode.value__ }
    Check ($status -eq 404) "DELETE supprime l'item (404 ensuite)"

    Write-Host "TOUS LES TESTS E2E SONT PASSES" -ForegroundColor Green
}
finally {
    Write-Host "5/5 Nettoyage"
    if ($pf -and -not $pf.HasExited) { Stop-Process -Id $pf.Id -Force }
    if (-not $Keep) { helm uninstall $Release 2>$null | Out-Null }
}