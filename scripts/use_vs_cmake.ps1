$env:Path = ($env:Path -split ';' | Where-Object { $_ -and $_ -notmatch 'mingw64' }) -join ';'
$vsCmake = "C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin"
$env:Path = "$vsCmake;$env:Path"
$env:CMAKE_GENERATOR = "Visual Studio 17 2022"
Write-Host "Visual Studio CMake activated." -ForegroundColor Green
