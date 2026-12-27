# Only trust a short-lived, loopback-only end certificate on a disposable CI VM.
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Requires a disposable hosted runner' }
Add-Type -Path "$PSScriptRoot/WinHttpLoopback.cs"
[void][Runtime.InteropServices.NativeLibrary]::Load((Resolve-Path 'build/lml-winhttp-test.dll').Path)
$root = [Security.Cryptography.X509Certificates.X509Store]::new('Root', 'LocalMachine')
$certs = @()
$leaf = $null
try {
    foreach ($name in 'trusted', 'untrusted') {
        $certs += New-SelfSignedCertificate -Type SSLServerAuthentication -Subject "CN=lml-$name" `
            -TextExtension '2.5.29.17={text}IPAddress=127.0.0.1' -CertStoreLocation Cert:\CurrentUser\My `
            -NotAfter (Get-Date).AddHours(1) -KeyExportPolicy NonExportable
    }
    $root.Open('ReadWrite')
    $leaf = [Security.Cryptography.X509Certificates.X509Certificate2]::new($certs[0].RawData)
    $root.Add($leaf)
    [WinHttpLoopback]::Run($certs[0], $certs[1])
} finally {
    if ($leaf) { $root.Remove($leaf) }
    $root.Close()
    foreach ($cert in $certs) { Remove-Item "Cert:\CurrentUser\My\$($cert.Thumbprint)" -DeleteKey }
}
