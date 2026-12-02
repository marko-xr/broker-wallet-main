# Task 02D H4: NON-DESTRUCTIVE smoke of the staging Worker's Delete Account entry
# points behind the staging gate. OWNER-RUN: the STAGING_TEST_KEY is typed into a
# hidden prompt, kept in memory only, sent only to the staging workers.dev address
# and never printed.
#
#   pwsh -File staging-acceptance/delete_account_smoke.ps1
#
# Every request carries either no session or a made-up one, so each must be
# refused before any account is read or changed: no account exists for it, no
# code is sent, nothing is deleted. Expected answers are fixed error codes.
$ErrorActionPreference = 'Stop'
$base = 'https://r2-profile-upload-staging.mohammed-developer-code.workers.dev'

$secure = Read-Host -AsSecureString 'Staging gate key (STAGING_TEST_KEY, hidden)'
$plain = [System.Net.NetworkCredential]::new('', $secure).Password
if ([string]::IsNullOrEmpty($plain)) { throw 'no key entered' }
Write-Host ("key received ({0} characters, not shown)" -f $plain.Length)

$fakeJwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIwMDAwMDAwMC0wMDAwLTQwMDAtODAwMC0wMDAwMDAwMDAwMDAifQ.not-a-signature'
$cases = @(
  @{ Name = 'gate accepts the key, delete without a session'; Path = '/account/delete'; Auth = $null; Body = '{"password":"x"}'; Want = '401 session_expired' },
  @{ Name = 'challenge without a session'; Path = '/account/delete/challenge'; Auth = $null; Body = '{"method":"apple"}'; Want = '401 session_expired' },
  @{ Name = 'delete with a made-up session (Supabase Auth refuses it)'; Path = '/account/delete'; Auth = "Bearer $fakeJwt"; Body = '{"method":"google","idToken":"x"}'; Want = '401 session_expired' },
  @{ Name = 'Apple challenge with a made-up session'; Path = '/account/delete/challenge'; Auth = "Bearer $fakeJwt"; Body = '{"method":"apple"}'; Want = '401 session_expired' }
)

$failures = 0
foreach ($case in $cases) {
  $headers = @{ 'X-Broker-Wallet-Staging-Key' = $plain; 'Content-Type' = 'application/json' }
  if ($case.Auth) { $headers['Authorization'] = $case.Auth }
  $response = Invoke-WebRequest -Method Post -Uri ($base + $case.Path) -Headers $headers -Body $case.Body -SkipHttpErrorCheck -TimeoutSec 30
  $code = $null
  try { $code = ($response.Content | ConvertFrom-Json).error } catch { $code = '?' }
  $got = "$($response.StatusCode) $code"
  $ok = $got -eq $case.Want
  if (-not $ok) { $failures++ }
  Write-Host ("{0} {1}: got {2}, want {3}" -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $case.Name, $got, $case.Want)
}
$plain = $null
$secure.Dispose()
Write-Host ($(if ($failures -eq 0) { 'SMOKE: PASS' } else { "SMOKE: FAIL ($failures)" }))
