[CmdletBinding()]
param(
    [Parameter(Position = 0, ValueFromPipeline = $true)]
    [AllowEmptyString()]
    [string]$Task,

    [string]$TaskFile,

    [string]$Workdir = (Get-Location).Path,

    [string]$SessionId,

    [string]$PermissionMode = 'workspace-write',

    [ValidateSet('ask', 'never')]
    [string]$ApprovalPolicy = 'never',

    [string[]]$AddDir = @(),

    [switch]$Json = $true,

    [switch]$Help
)

begin {
    $pipelineText = [System.Collections.Generic.List[string]]::new()
}

process {
    if ($null -ne $Task) {
        $pipelineText.Add($Task)
    }
}

end {
    function Resolve-HarnessInstall {
        $candidates = [System.Collections.Generic.List[string]]::new()
        if ($env:DEEPSEEK_HARNESS_EXE) {
            $candidates.Add($env:DEEPSEEK_HARNESS_EXE)
        }
        if ($env:LOCALAPPDATA) {
            $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\DeepSeek Harness\DeepSeek Harness.exe'))
        }
        if ($env:ProgramFiles) {
            $candidates.Add((Join-Path $env:ProgramFiles 'DeepSeek Harness\DeepSeek Harness.exe'))
        }
        $programFilesX86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
        if ($programFilesX86) {
            $candidates.Add((Join-Path $programFilesX86 'DeepSeek Harness\DeepSeek Harness.exe'))
        }

        $uninstallRoots = @(
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
        )
        foreach ($entry in Get-ItemProperty $uninstallRoots -ErrorAction SilentlyContinue) {
            if ($entry.DisplayName -like 'DeepSeek Harness*' -and $entry.InstallLocation) {
                $candidates.Add((Join-Path $entry.InstallLocation 'DeepSeek Harness.exe'))
            }
        }

        foreach ($candidate in $candidates | Select-Object -Unique) {
            if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
                continue
            }
            $installDir = Split-Path -Parent $candidate
            $appArchive = Join-Path $installDir 'resources\app.asar'
            if (Test-Path -LiteralPath $appArchive -PathType Leaf) {
                return [PSCustomObject]@{
                    Executable = (Resolve-Path -LiteralPath $candidate).Path
                    Archive = (Resolve-Path -LiteralPath $appArchive).Path
                }
            }
        }
        throw 'DeepSeek Harness was not found. Install it or set DEEPSEEK_HARNESS_EXE to its executable path.'
    }

    function Import-DeepSeekCredential {
        if ($env:DEEPSEEK_API_KEY) {
            return
        }

        $codexConfig = Join-Path $env:USERPROFILE '.codex\config.toml'
        if (-not (Test-Path -LiteralPath $codexConfig -PathType Leaf)) {
            throw 'DEEPSEEK_API_KEY is not set and ~/.codex/config.toml is unavailable.'
        }

        $python = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -eq $python) {
            throw 'Python 3 with tomllib is required to read the optional DeepSeek credential from ~/.codex/config.toml.'
        }

        $reader = @'
import sys
try:
    import tomllib
except ImportError:
    raise SystemExit(2)
with open(sys.argv[1], "rb") as stream:
    config = tomllib.load(stream)
token = config.get("model_providers", {}).get("deepseek", {}).get("experimental_bearer_token", "")
if token and token != "PROXY_MANAGED":
    sys.stdout.write(token)
'@
        $apiKey = (& $python.Source -c $reader $codexConfig 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -eq 2) {
            throw 'The available Python installation does not provide tomllib; use Python 3.11+ or set DEEPSEEK_API_KEY.'
        }
        if ($LASTEXITCODE -ne 0) {
            throw 'Unable to read the optional DeepSeek credential from ~/.codex/config.toml.'
        }
        if ([string]::IsNullOrWhiteSpace($apiKey)) {
            throw 'No usable DeepSeek credential was found. Set DEEPSEEK_API_KEY or configure model_providers.deepseek in ~/.codex/config.toml.'
        }
        $env:DEEPSEEK_API_KEY = $apiKey
    }

    $install = Resolve-HarnessInstall
    $entryPoint = "$($install.Archive)\dsh\node_modules\@deepseek-ai\dsh\lib\bin.js"

    if ($TaskFile) {
        $resolvedTaskFile = (Resolve-Path -LiteralPath $TaskFile -ErrorAction Stop).Path
        $prompt = Get-Content -LiteralPath $resolvedTaskFile -Raw
    }
    else {
        $prompt = $pipelineText -join [Environment]::NewLine
    }
    if (-not $Help -and [string]::IsNullOrWhiteSpace($prompt)) {
        throw 'Provide -Task, pipeline text, or -TaskFile.'
    }

    $resolvedWorkdir = (Resolve-Path -LiteralPath $Workdir -ErrorAction Stop).Path
    $arguments = [System.Collections.Generic.List[string]]::new()
    $arguments.Add('--expose-internals')
    $arguments.Add($entryPoint)
    $arguments.Add('--profile')
    $arguments.Add('headless')
    if ($Help) {
        $arguments.Add('--help')
    }
    else {
        if ($Json) {
            $arguments.Add('--json')
        }
        if ($SessionId) {
            $arguments.Add('--session-id')
            $arguments.Add($SessionId)
        }
        $arguments.Add('--permission-mode')
        $arguments.Add($PermissionMode)
        $arguments.Add('--approval-policy')
        $arguments.Add($ApprovalPolicy)
        foreach ($additionalDirectory in $AddDir) {
            $arguments.Add('--add-dir')
            $arguments.Add((Resolve-Path -LiteralPath $additionalDirectory -ErrorAction Stop).Path)
        }
        $arguments.Add($prompt)
    }

    $previousElectronRunAsNode = $env:ELECTRON_RUN_AS_NODE
    $previousDeepSeekApiKey = $env:DEEPSEEK_API_KEY
    try {
        $env:ELECTRON_RUN_AS_NODE = '1'
        if (-not $Help) {
            Import-DeepSeekCredential
        }
        Push-Location -LiteralPath $resolvedWorkdir
        try {
            & $install.Executable @arguments 2>&1 | ForEach-Object { $_ }
            $exitCode = $LASTEXITCODE
            if ($exitCode -ne 0) {
                throw "DeepSeek Harness exited with code $exitCode."
            }
        }
        finally {
            Pop-Location
        }
    }
    finally {
        if ($null -eq $previousElectronRunAsNode) {
            Remove-Item Env:ELECTRON_RUN_AS_NODE -ErrorAction SilentlyContinue
        }
        else {
            $env:ELECTRON_RUN_AS_NODE = $previousElectronRunAsNode
        }
        if ($null -eq $previousDeepSeekApiKey) {
            Remove-Item Env:DEEPSEEK_API_KEY -ErrorAction SilentlyContinue
        }
        else {
            $env:DEEPSEEK_API_KEY = $previousDeepSeekApiKey
        }
    }
}
