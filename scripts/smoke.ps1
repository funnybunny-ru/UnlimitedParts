$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force artifacts | Out-Null

$results = New-Object 'System.Collections.Generic.List[object]'
$server = $null
$startupError = $null

function Invoke-SmokeCheck {
    param(
        [string]$Name,
        [scriptblock]$Check
    )

    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $status = 'PASS'
    $detail = 'OK'

    try {
        & $Check
    } catch {
        $status = 'FAIL'
        $detail = $_.Exception.Message
    } finally {
        $timer.Stop()
    }

    $results.Add([pscustomobject]@{
        Name   = $Name
        Status = $status
        TimeMs = $timer.ElapsedMilliseconds
        Detail = $detail
    })

    return ($status -eq 'PASS')
}

try {
    $listener = [System.Net.Sockets.TcpListener]::new(
        [System.Net.IPAddress]::Loopback, 0
    )
    $listener.Start()
    try {
        $port = $listener.LocalEndpoint.Port
    } finally {
        $listener.Stop()
    }

    $url = "http://127.0.0.1:$port"
    $server = Start-Process -FilePath dotnet -ArgumentList @(
        'artifacts/publish/LabWeb.dll', '--urls', $url
    ) -PassThru -RedirectStandardOutput 'artifacts/server-out.log' `
        -RedirectStandardError 'artifacts/server-err.log'

    $healthy = Invoke-SmokeCheck 'GET /health' {
        $response = $null
        for ($i = 0; $i -lt 20; $i++) {
            if ($server.HasExited) {
                throw 'Application exited. See server-err.log.'
            }

            try {
                $response = Invoke-WebRequest "$url/health" `
                    -TimeoutSec 2 -UseBasicParsing
                break
            } catch {
                if ($i -eq 19) { throw }
                Start-Sleep -Seconds 1
            }
        }

        if ($response.StatusCode -ne 200 -or $response.Content -ne 'ok') {
            throw 'Expected HTTP 200 and body ok.'
        }
    }

    if ($healthy) {
        $null = Invoke-SmokeCheck 'GET /' {
            $homeResponse = Invoke-WebRequest "$url/" `
                -TimeoutSec 5 -UseBasicParsing

            if ($homeResponse.StatusCode -ne 200 -or
                $homeResponse.Content -notmatch 'Unlimited Parts') {
                throw 'Expected HTTP 200 and text Unlimited Parts.'
            }
        }
    } else {
        $results.Add([pscustomobject]@{
            Name   = 'GET /'
            Status = 'SKIP'
            TimeMs = $null
            Detail = 'Health check failed.'
        })
    }
} catch {
    $startupError = $_.Exception.Message
} finally {
    if ($null -ne $server -and -not $server.HasExited) {
        Stop-Process -Id $server.Id -ErrorAction SilentlyContinue
    }
}

# If setup fails, mark any checks that never ran as skipped.
foreach ($name in @('GET /health', 'GET /')) {
    if ($name -notin $results.Name) {
        $results.Add([pscustomobject]@{
            Name   = $name
            Status = 'SKIP'
            TimeMs = $null
            Detail = 'Test setup failed.'
        })
    }
}

$passed  = @($results | Where-Object { $_.Status -eq 'PASS' }).Count
$failed  = @($results | Where-Object { $_.Status -eq 'FAIL' }).Count
$skipped = @($results | Where-Object { $_.Status -eq 'SKIP' }).Count

$report = @(
    '## HTTP smoke tests'
    ''
    "Total: $($results.Count) | Passed: $passed | Failed: $failed | Skipped: $skipped"
    ''
    '| Check | Result | Duration | Details |'
    '|---|---|---:|---|'
)

foreach ($result in $results) {
    $duration = if ($null -eq $result.TimeMs) { '-' } else { "$($result.TimeMs) ms" }
    $detail = $result.Detail -replace '\r?\n', ' ' -replace '\|', '/'
    $report += "| $($result.Name) | $($result.Status) | $duration | $detail |"
    Write-Host "$($result.Status): $($result.Name) ($duration)"
}

if ($startupError) {
    $report += @('', "Test setup error: $startupError")
}

$report | Set-Content -Path artifacts/test-results.txt -Encoding UTF8

if ($env:GITHUB_STEP_SUMMARY) {
    $report | Out-File -FilePath $env:GITHUB_STEP_SUMMARY -Encoding utf8 -Append
}

if ($startupError -or $failed -gt 0 -or $skipped -gt 0) {
    throw 'Smoke tests did not pass. See the run summary and http-test-results.'
}
