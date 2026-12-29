# Builds HandsFlight.exe and its tests with the Build Tools of Visual Studio 2022. Nothing is downloaded.
#   powershell -ExecutionPolicy Bypass -File Windows\build.ps1          builds into Windows\build
#   ... -Core                                                           also builds hands-core.exe with Swift and puts it beside
#   ... -Test                                                           also runs the tests that need no desktop
param([switch]$Core, [switch]$Test)
$ErrorActionPreference = 'Stop'
# Windows writes over no program that runs.
$running = Get-Process HandsFlight, hands-core -ErrorAction SilentlyContinue | Where-Object { $_.Path -and (Split-Path $_.Path) -eq (Join-Path $PSScriptRoot 'build') }
if ($running) { throw 'HandsFlight is running. Quit it, then build again.' }
$finder = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $finder)) { throw 'Visual Studio 2022 or its Build Tools are missing.' }
$msbuild = & $finder -latest -products * -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\amd64\MSBuild.exe' | Select-Object -First 1
if (-not $msbuild) { throw 'MSBuild is missing. Install the Build Tools with ".NET desktop build tools".' }
foreach ($project in 'Shell\HandsFlight.csproj', 'Tests\HandsTests.csproj') {
    & $msbuild (Join-Path $PSScriptRoot $project) -nologo -verbosity:minimal -p:Configuration=Release
    if ($LASTEXITCODE -ne 0) { throw "$project did not build." }
}
$build = Join-Path $PSScriptRoot 'build'
$exe = Get-Item (Join-Path $build 'HandsFlight.exe')
"$($exe.FullName): $([math]::Round($exe.Length / 1KB)) KB"

if ($Core) {
    # A terminal that was open while Swift was installed does not know it yet.
    foreach ($scope in 'Machine', 'User') {
        if (-not $env:SDKROOT) { $env:SDKROOT = [Environment]::GetEnvironmentVariable('SDKROOT', $scope) }
        $env:Path += ';' + [Environment]::GetEnvironmentVariable('Path', $scope)
    }
    if (-not (Get-Command swift -ErrorAction SilentlyContinue)) { throw 'Swift is missing. Install it from swift.org, then open a new terminal.' }
    $dumpbin = & $finder -latest -products * -find 'VC\Tools\MSVC\**\bin\Hostx64\x64\dumpbin.exe' | Select-Object -First 1
    if (-not $dumpbin) { throw 'The C++ tools are missing. Add "MSVC x64/x86 build tools" to the Build Tools.' }
    $package = Join-Path $PSScriptRoot '..\Modules\HandsCoreProgram'
    # PowerShell takes a warning of another program for an error of its own as soon as the output goes into a file.
    $ErrorActionPreference = 'Continue'
    swift build --package-path $package -c release --product hands-core
    $ErrorActionPreference = 'Stop'
    if ($LASTEXITCODE -ne 0) { throw 'hands-core did not build.' }
    $made = swift build --package-path $package -c release --show-bin-path
    Copy-Item (Join-Path $made 'hands-core.exe') $build -Force

    # Exactly the DLLs of the Swift runtime that are needed, found by asking each file what it needs.
    $runtime = $env:Path -split ';' | Where-Object { $_ -and (Test-Path (Join-Path $_ 'swiftCore.dll')) } | Select-Object -First 1
    if (-not $runtime) { throw 'The Swift runtime (swiftCore.dll) is not on the Path.' }
    # And those of the C++ runtime. They are not part of Windows, so a computer without development tools may not have them.
    $second = & $finder -latest -products * -find 'VC\Redist\MSVC\**\x64\Microsoft.VC*.CRT\vcruntime140.dll' | Where-Object { $_ -notmatch '\\(onecore|debug_nonredist)\\' } | Select-Object -Last 1
    if (-not $second) { throw 'The files of the C++ runtime are missing. Add "C++ 2022 Redistributable Update" to the Build Tools.' }
    $places = $runtime, (Split-Path $second)
    $ask = New-Object System.Collections.Queue
    $ask.Enqueue((Join-Path $build 'hands-core.exe'))
    $copied = @{}
    while ($ask.Count) {
        foreach ($line in & $dumpbin /nologo /dependents $ask.Dequeue()) {
            $name = $line.Trim()
            if ($name -notmatch '^\S+\.dll$' -or $copied[$name]) { continue }
            $from = $places | ForEach-Object { Join-Path $_ $name } | Where-Object { Test-Path $_ } | Select-Object -First 1
            if (-not $from) { continue }
            Copy-Item $from $build -Force
            $copied[$name] = $true
            $ask.Enqueue($from)
        }
    }
    "hands-core.exe and the $($copied.Count) files of the Swift and C++ runtimes that it needs are in $build"
}

if ($Test) {
    & (Join-Path $build 'HandsTests.exe') plain
    if ($LASTEXITCODE -ne 0) { throw 'Tests failed.' }
}
