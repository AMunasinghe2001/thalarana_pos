# Demo prices/quantities only. Loads local public configuration without logging keys.
# Re-running skips matching names; existing prices and stock are preserved.
$ErrorActionPreference = 'Stop'
$seedRoot = Split-Path -Parent $PSScriptRoot
$seedConfig = @{}
Get-Content -LiteralPath (Join-Path $seedRoot '.env') | ForEach-Object {
    if ($_ -match '^([^#=]+)=(.*)$') { $seedConfig[$matches[1].Trim()] = $matches[2].Trim() }
}
$seedBase = $seedConfig['SUPABASE_URL'].TrimEnd('/') + '/rest/v1/'
$seedHeaders = @{ apikey = $seedConfig['SUPABASE_ANON_KEY']; Prefer = 'return=representation' }
$seedRows = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'sample_menu.json') | ConvertFrom-Json
$seedCategories = @(Invoke-RestMethod -Uri ($seedBase + 'categories?select=id,name') -Headers $seedHeaders)
$seedItems = @(Invoke-RestMethod -Uri ($seedBase + 'items?select=id,name,category_id,price,stock_quantity') -Headers $seedHeaders)
$addedCategories = 0
$addedItems = 0
foreach ($row in $seedRows) {
    $category = $seedCategories | Where-Object { $_.name -eq $row.category } | Select-Object -First 1
    if (-not $category) {
        $payload = @{ name = $row.category } | ConvertTo-Json -Compress
        $created = @(Invoke-RestMethod -Method Post -Uri ($seedBase + 'categories') -Headers $seedHeaders -ContentType 'application/json' -Body $payload)
        if ($created.Count -ne 1 -or -not $created[0].id) { throw 'Category creation did not return a row. Check Supabase access policies.' }
        $category = $created[0]
        $seedCategories += $category
        $addedCategories++
    }
    $existing = $seedItems | Where-Object { $_.name -eq $row.name -and $_.category_id -eq $category.id } | Select-Object -First 1
    if (-not $existing) {
        $payload = @{ category_id = $category.id; name = $row.name; price = $row.price; stock_quantity = $row.stock; is_available = $true } | ConvertTo-Json -Compress
        $created = @(Invoke-RestMethod -Method Post -Uri ($seedBase + 'items') -Headers $seedHeaders -ContentType 'application/json' -Body $payload)
        if ($created.Count -ne 1 -or -not $created[0].id) { throw 'Item creation did not return a row. Check Supabase access policies.' }
        $seedItems += $created[0]
        $addedItems++
    }
}
$verified = @(Invoke-RestMethod -Uri ($seedBase + 'items?select=id,name,category_id,price,stock_quantity') -Headers $seedHeaders)
foreach ($row in $seedRows) {
    $category = $seedCategories | Where-Object { $_.name -eq $row.category } | Select-Object -First 1
    if (-not ($verified | Where-Object { $_.name -eq $row.name -and $_.category_id -eq $category.id })) { throw 'Seed verification failed: expected menu item was not readable.' }
}
Write-Output "Added $addedCategories categories and $addedItems items. Verified all $($seedRows.Count) sample menu items. Existing values were preserved."
