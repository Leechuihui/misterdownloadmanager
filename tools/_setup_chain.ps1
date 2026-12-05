$ErrorActionPreference = 'Continue'
$common = @('--accept-package-agreements','--accept-source-agreements','--disable-interactivity','--silent')

function Step($name) { Write-Output "===== $name =====" ; Write-Output ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $name) }

Step 'CMake'
winget install --id Kitware.CMake --exact @common 2>&1 | Select-Object -Last 5
Write-Output "cmake exit=$LASTEXITCODE"

Step 'NASM'
winget install --id NASM.NASM --exact @common 2>&1 | Select-Object -Last 5
Write-Output "nasm exit=$LASTEXITCODE"

Step 'LLVM'
winget install --id LLVM.LLVM --exact @common 2>&1 | Select-Object -Last 5
Write-Output "llvm exit=$LASTEXITCODE"

Step 'VSBuildTools'
winget install --id Microsoft.VisualStudio.2022.BuildTools --exact --override "--wait --quiet --norestart --nocache --add Microsoft.VisualStudio.Workload.VCTools --add Microsoft.VisualStudio.Component.VC.Tools.x86.x64 --add Microsoft.VisualStudio.Component.Windows11SDK.22621 --includeRecommended" @common 2>&1 | Select-Object -Last 10
Write-Output "vs exit=$LASTEXITCODE"

Step 'Rustup'
winget install --id Rustlang.Rustup --exact @common 2>&1 | Select-Object -Last 5
Write-Output "rustup exit=$LASTEXITCODE"

Step 'Done'
Write-Output 'ALL_STEPS_FINISHED'
