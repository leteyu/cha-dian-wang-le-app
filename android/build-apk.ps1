param(
  [string]$ProjectRoot = $PSScriptRoot
)

$ErrorActionPreference = "Stop"

$SdkRoot = Join-Path $env:LOCALAPPDATA "Android\Sdk"
$BuildTools = Join-Path $SdkRoot "build-tools\36.0.0"
$AndroidJar = Join-Path $SdkRoot "platforms\android-35\android.jar"
$JbrBin = "C:\Program Files\Android\Android Studio\jbr\bin"

$Aapt2 = Join-Path $BuildTools "aapt2.exe"
$D8 = Join-Path $BuildTools "d8.bat"
$ZipAlign = Join-Path $BuildTools "zipalign.exe"
$ApkSigner = Join-Path $BuildTools "apksigner.bat"
$Javac = Join-Path $JbrBin "javac.exe"
$Keytool = Join-Path $JbrBin "keytool.exe"

$BuildDir = Join-Path $ProjectRoot "build_apk"
$CompiledRes = Join-Path $BuildDir "res_compiled"
$GenDir = Join-Path $BuildDir "gen"
$ClassesDir = Join-Path $BuildDir "classes"
$DexDir = Join-Path $BuildDir "dex"
$OutDir = Join-Path $ProjectRoot "dist"

Remove-Item -Recurse -Force $BuildDir -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $CompiledRes, $GenDir, $ClassesDir, $DexDir, $OutDir | Out-Null

$AppMain = Join-Path $ProjectRoot "app\src\main"
$ResDir = Join-Path $AppMain "res"
$AssetsDir = Join-Path $AppMain "assets"
$Manifest = Join-Path $AppMain "AndroidManifest.xml"
$JavaSrcDir = Join-Path $AppMain "java"

Write-Host "[1/6] Compiling resources with aapt2..."
$ResZip = Join-Path $BuildDir "res.zip"
& $Aapt2 compile --dir $ResDir -o $ResZip
if ($LASTEXITCODE -ne 0) { throw "aapt2 compile failed" }

Write-Host "[2/6] Linking resources with aapt2..."
$UnalignedApk = Join-Path $BuildDir "app-unaligned.apk"
& $Aapt2 link $ResZip `
  -I $AndroidJar `
  --manifest $Manifest `
  --java $GenDir `
  --min-sdk-version 26 `
  --target-sdk-version 35 `
  -o $UnalignedApk
if ($LASTEXITCODE -ne 0) { throw "aapt2 link failed" }

Write-Host "[3/6] Compiling Java sources..."
$JavaFiles = @()
$JavaFiles += (Get-ChildItem -Path $JavaSrcDir -Recurse -Filter "*.java" | ForEach-Object { $_.FullName })
$JavaFiles += (Get-ChildItem -Path $GenDir -Recurse -Filter "*.java" | ForEach-Object { $_.FullName })
& $Javac --release 11 -encoding UTF-8 -cp $AndroidJar -d $ClassesDir $JavaFiles
if ($LASTEXITCODE -ne 0) { throw "javac failed" }

Write-Host "[4/6] Converting bytecode to DEX with d8..."
$ClassFiles = Get-ChildItem -Path $ClassesDir -Recurse -Filter "*.class" | ForEach-Object { $_.FullName }
$env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
& $D8 --min-api 26 --lib $AndroidJar --output $DexDir $ClassFiles
if ($LASTEXITCODE -ne 0) { throw "d8 failed" }

Write-Host "[5/6] Packaging classes.dex & POSIX-path assets into APK & zipaligning..."
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$DexFile = Join-Path $DexDir "classes.dex"
$ZipArchive = [System.IO.Compression.ZipFile]::Open($UnalignedApk, [System.IO.Compression.ZipArchiveMode]::Update)
try {
  $existing = $ZipArchive.GetEntry("classes.dex")
  if ($existing -ne $null) { $existing.Delete() }
  [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($ZipArchive, $DexFile, "classes.dex", [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null

  # Package all assets with strict POSIX forward slashes (avoids Windows aapt2 backslash bug)
  $AssetFiles = Get-ChildItem -Path $AssetsDir -Recurse -File
  foreach ($f in $AssetFiles) {
    $rel = $f.FullName.Substring($AssetsDir.Length + 1).Replace('\', '/')
    $entryName = "assets/$rel"
    $old = $ZipArchive.GetEntry($entryName)
    if ($old -ne $null) { $old.Delete() }
    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($ZipArchive, $f.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
  }
} finally {
  $ZipArchive.Dispose()
}

$AlignedApk = Join-Path $BuildDir "app-aligned.apk"
& $ZipAlign -f -p 4 $UnalignedApk $AlignedApk
if ($LASTEXITCODE -ne 0) { throw "zipalign failed" }

Write-Host "[6/6] Signing APK with apksigner..."
$Keystore = Join-Path $ProjectRoot "chadian-release.keystore"
$StorePass = $env:CHADIAN_STORE_PASS
$KeyPass = if ($env:CHADIAN_KEY_PASS) { $env:CHADIAN_KEY_PASS } else { $StorePass }
$KeyAlias = if ($env:CHADIAN_KEY_ALIAS) { $env:CHADIAN_KEY_ALIAS } else { "chadian" }
if (-not $StorePass) {
  throw "Please set CHADIAN_STORE_PASS (and optionally CHADIAN_KEY_PASS / CHADIAN_KEY_ALIAS) environment variables before building."
}
if (!(Test-Path $Keystore)) {
  & $Keytool -genkeypair -v -keystore $Keystore -storepass $StorePass -keypass $KeyPass -alias $KeyAlias -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=ChaDianWangLe, OU=App, O=ChaDian, L=Beijing, S=Beijing, C=CN"
  if ($LASTEXITCODE -ne 0) { throw "keytool failed" }
}

$SignedApk = Join-Path $OutDir "chadianwangle-v5.0.4-signed.apk"
& $ApkSigner sign --ks $Keystore --ks-pass "env:CHADIAN_STORE_PASS" --key-pass "env:CHADIAN_KEY_PASS" --ks-key-alias $KeyAlias --out $SignedApk $AlignedApk
if ($LASTEXITCODE -ne 0) { throw "apksigner sign failed" }

# Strict POSIX asset path audit (0 backslashes)
$VerifyZip = [System.IO.Compression.ZipFile]::OpenRead($SignedApk)
try {
  $badEntries = $VerifyZip.Entries | Where-Object { $_.FullName -like "*\*" }
  if ($badEntries) { throw "Backslash detected in APK entries: $($badEntries.FullName -join ', ')" }
  Write-Host "POSIX asset path audit PASSED (0 backslashes, total entries: $($VerifyZip.Entries.Count))"
} finally {
  $VerifyZip.Dispose()
}

& $ApkSigner verify --verbose $SignedApk
if ($LASTEXITCODE -ne 0) { throw "apksigner verify failed" }

Write-Host "APK BUILD SUCCESSFUL: $SignedApk"
