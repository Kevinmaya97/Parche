$ErrorActionPreference = 'Stop'

$androidDir = $PSScriptRoot
$keystorePath = Join-Path $androidDir 'parche-upload.jks'
$propertiesPath = Join-Path $androidDir 'key.properties'
$keytoolPath = 'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe'

if (-not (Test-Path -LiteralPath $keytoolPath -PathType Leaf)) {
    throw 'No se encontró keytool en Android Studio.'
}
if ((Test-Path -LiteralPath $keystorePath) -or (Test-Path -LiteralPath $propertiesPath)) {
    throw 'Ya existe la clave o key.properties. No se sobrescribirá ninguna credencial.'
}

$randomBytes = New-Object byte[] 36
$generator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
try {
    $generator.GetBytes($randomBytes)
} finally {
    $generator.Dispose()
}
$password = [Convert]::ToBase64String($randomBytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
$env:PARCHE_KEYSTORE_PASSWORD = $password

try {
    & $keytoolPath -genkeypair -noprompt -keystore $keystorePath `
        -storetype JKS -alias 'parche-upload' -keyalg RSA -keysize 4096 `
        -validity 10000 -dname 'CN=Parche Upload, C=CO' `
        '-storepass:env' 'PARCHE_KEYSTORE_PASSWORD' `
        '-keypass:env' 'PARCHE_KEYSTORE_PASSWORD'
    if ($LASTEXITCODE -ne 0) {
        throw "keytool terminó con código $LASTEXITCODE."
    }

    $storeFile = $keystorePath.Replace('\', '/')
    $content = "storeFile=$storeFile`nstorePassword=$password`nkeyAlias=parche-upload`nkeyPassword=$password`n"
    [System.IO.File]::WriteAllText($propertiesPath, $content, [System.Text.UTF8Encoding]::new($false))

    & $keytoolPath -list -v -keystore $keystorePath -alias 'parche-upload' `
        '-storepass:env' 'PARCHE_KEYSTORE_PASSWORD' |
        Select-String 'SHA256:'
    if ($LASTEXITCODE -ne 0) {
        throw 'La verificación de la clave falló.'
    }
} finally {
    Remove-Item Env:PARCHE_KEYSTORE_PASSWORD -ErrorAction SilentlyContinue
    $password = $null
    [Array]::Clear($randomBytes, 0, $randomBytes.Length)
}

Write-Output "Clave creada: $keystorePath"
Write-Output "Configuración privada: $propertiesPath"
Write-Output 'Guarda una copia SEGURA de ambos archivos fuera de este equipo.'
