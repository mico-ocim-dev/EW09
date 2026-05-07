# Test Classification Analytics Function
$headers = @{
    "Authorization" = "Bearer $env:SUPABASE_ANON_KEY"
    "apikey" = "$env:SUPABASE_ANON_KEY"
    "Content-Type" = "application/json"
}

try {
    Write-Host "📊 Calling analyze-classifications function..." -ForegroundColor Cyan
    if (-not $env:SUPABASE_URL -or -not $env:SUPABASE_ANON_KEY) {
        throw "Missing SUPABASE_URL or SUPABASE_ANON_KEY environment variables."
    }
    $response = Invoke-WebRequest -Uri "$env:SUPABASE_URL/functions/v1/analyze-classifications" -Method GET -Headers $headers
    
    $data = $response.Content | ConvertFrom-Json
    
    Write-Host "`n✅ Analysis Complete!" -ForegroundColor Green
    Write-Host "`n📈 Summary:" -ForegroundColor Yellow
    Write-Host "  Total Classifications: $($data.summary.totalClassifications)"
    Write-Host "  Low Confidence Cases: $($data.summary.lowConfidenceCount)"
    Write-Host "  Potential Misclassifications: $($data.summary.potentialMisclassificationsCount)"
    
    Write-Host "`n📊 Performance by Type:" -ForegroundColor Yellow
    $data.analysis.byType.PSObject.Properties | ForEach-Object {
        $type = $_.Name
        $stats = $_.Value
        Write-Host "  $type : $($stats.count) cases, Avg: $([math]::Round($stats.avgConfidence * 100, 1))%, Low: $($stats.lowConfidence), High: $($stats.highConfidence)"
    }
    
    if ($data.analysis.potentialMisclassifications.Count -gt 0) {
        Write-Host "`n⚠️ Potential Misclassifications:" -ForegroundColor Red
        $data.analysis.potentialMisclassifications | ForEach-Object {
            Write-Host "  - ID: $($_.id.Substring(0,8))... | Classified: $($_.classifiedAs) → Should be: $($_.suggestedType) | Reason: $($_.reason)"
        }
    }
    
    Write-Host "`n💾 Saving full report to classification-analysis-report.json..." -ForegroundColor Cyan
    $data | ConvertTo-Json -Depth 10 | Out-File -FilePath "classification-analysis-report.json" -Encoding UTF8
    Write-Host "✅ Report saved!" -ForegroundColor Green
    
} catch {
    Write-Host "`n❌ Error: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.Exception
}

