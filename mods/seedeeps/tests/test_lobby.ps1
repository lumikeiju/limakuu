#requires -Version 5.1

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../windows/seedeeps-lobby.ps1')

$code = '3.38472.123-example-two-three-four.0123456789abcdef0123456789abcdef'
$invite = ConvertFrom-SeedeepsInvite $code
if ($invite.Count -ne 3 -or $invite.Port -ne 38472 -or $invite.Key.Length -ne 16 -or
    (ConvertFrom-SeedeepsInvite $code.Replace('38472', '65536')) -or
    (ConvertFrom-SeedeepsInvite "$code;calc")) {
    throw 'Invalid invitation validation.'
}

$offer = '2026-01-01T01:00:00Z  INFO   38473 -> 127.0.0.1:38472'
if (!(Test-SeedeepsPortOffer $offer 38473 38472) -or
    (Test-SeedeepsPortOffer ($offer + "`nINFO 40001 -> 127.0.0.1:80") 38473 38472) -or
    (Test-SeedeepsPortOffer ($offer.Replace('127.0.0.1', '10.0.0.1')) 38473 38472) -or
    (Test-SeedeepsPortOffer '' 38473 38472)) {
    throw 'The expected single loopback mapping was not enforced.'
}

$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('seedeeps-lobby-' + [Guid]::NewGuid())))
$lobby = @{
    Token = 'a' * 32; Revision = 0; Sequence = 0L
    State = Join-Path $fixture.FullName 'pair-state.txt'; Action = Join-Path $fixture.FullName 'pair-action.txt'
    Status = 'idle'; Code = '-'
}
try {
    if (Update-SeedeepsLobby $lobby) { throw 'An idle lobby produced an action.' }
    [IO.File]::WriteAllText($lobby.Action, "$($lobby.Token) 1 create -`n")
    $action = Update-SeedeepsLobby $lobby
    if ($action.Name -ne 'create' -or [IO.File]::Exists($lobby.Action)) { throw 'The action was not consumed.' }
    [IO.File]::WriteAllText($lobby.Action, "$($lobby.Token) 1 create -`n")
    if (Update-SeedeepsLobby $lobby) { throw 'A repeated action was accepted.' }
    [IO.File]::WriteAllText($lobby.Action, "$('b' * 32) 2 cancel -`n")
    if (Update-SeedeepsLobby $lobby) { throw 'An action for a different companion was accepted.' }
    Set-SeedeepsLobbyStatus $lobby offer $code
    $null = Update-SeedeepsLobby $lobby
    if ([IO.File]::ReadAllText($lobby.State) -notmatch " 1 offer $code\s*$") { throw 'The offer was not published.' }
    Set-SeedeepsLobbyStatus $lobby connected
    $null = Update-SeedeepsLobby $lobby
    $line = [IO.File]::ReadAllText($lobby.State)
    if ($line -notmatch ' 2 connected -\s*$' -or $line.Contains($code)) { throw 'The completed offer was not cleared.' }
} finally {
    [IO.File]::Delete($lobby.Action)
    [IO.File]::Delete($lobby.State)
    $fixture.Delete()
}
Write-Host 'seedeeps lobby companion tests passed'

