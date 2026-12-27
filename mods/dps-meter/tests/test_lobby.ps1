#requires -Version 5.1

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../windows/dps-meter-lobby.ps1')

$code = '3.38472.123-example-two-three-four.0123456789abcdef0123456789abcdef'
$invite = ConvertFrom-DpsMeterInvite $code
if ($invite.Count -ne 3 -or $invite.Port -ne 38472 -or $invite.Key.Length -ne 16 -or
    (ConvertFrom-DpsMeterInvite $code.Replace('38472', '65536')) -or
    (ConvertFrom-DpsMeterInvite "$code;calc")) {
    throw 'Invalid invitation validation.'
}

$offer = '2026-01-01T01:00:00Z  INFO   38473 -> 127.0.0.1:38472'
if (!(Test-DpsMeterPortOffer $offer 38473 38472) -or
    (Test-DpsMeterPortOffer ($offer + "`nINFO 40001 -> 127.0.0.1:80") 38473 38472) -or
    (Test-DpsMeterPortOffer ($offer.Replace('127.0.0.1', '10.0.0.1')) 38473 38472) -or
    (Test-DpsMeterPortOffer '' 38473 38472)) {
    throw 'The expected single loopback mapping was not enforced.'
}

$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('dps-meter-lobby-' + [Guid]::NewGuid())))
$lobby = @{
    Token = 'a' * 32; Revision = 0; Sequence = 0L
    State = Join-Path $fixture.FullName 'pair-state.txt'; Action = Join-Path $fixture.FullName 'pair-action.txt'
    Status = 'idle'; Code = '-'
}
try {
    if (Update-DpsMeterLobby $lobby) { throw 'An idle lobby produced an action.' }
    [IO.File]::WriteAllText($lobby.Action, "$($lobby.Token) 1 create -`n")
    $action = Update-DpsMeterLobby $lobby
    if ($action.Name -ne 'create' -or [IO.File]::Exists($lobby.Action)) { throw 'The action was not consumed.' }
    [IO.File]::WriteAllText($lobby.Action, "$($lobby.Token) 1 create -`n")
    if (Update-DpsMeterLobby $lobby) { throw 'A repeated action was accepted.' }
    [IO.File]::WriteAllText($lobby.Action, "$('b' * 32) 2 cancel -`n")
    if (Update-DpsMeterLobby $lobby) { throw 'An action for a different companion was accepted.' }
    Set-DpsMeterLobbyStatus $lobby offer $code
    $null = Update-DpsMeterLobby $lobby
    if ([IO.File]::ReadAllText($lobby.State) -notmatch " 1 offer $code\s*$") { throw 'The offer was not published.' }
    Set-DpsMeterLobbyStatus $lobby connected
    $null = Update-DpsMeterLobby $lobby
    $line = [IO.File]::ReadAllText($lobby.State)
    if ($line -notmatch ' 2 connected -\s*$' -or $line.Contains($code)) { throw 'The completed offer was not cleared.' }

    $locked = [IO.File]::Open($lobby.State, 'Open', 'Read', 'Read')
    try {
        $replacement = 'complete replacement'
        $replaced = Write-DpsMeterSnapshot $lobby.State $replacement
        $reader = [IO.StreamReader]::new($locked)
        if ($reader.ReadToEnd() -cne $line) { throw 'An open reader saw a partially written snapshot.' }
        $expected = if ($replaced) { $replacement } else { $line }
        if ([IO.File]::ReadAllText($lobby.State) -cne $expected) { throw 'The published snapshot was incomplete.' }
    } finally { $locked.Dispose() }
    if (!(Write-DpsMeterSnapshot $lobby.State $replacement) -or
        [IO.File]::ReadAllText($lobby.State) -cne $replacement -or [IO.File]::Exists($lobby.State + '.next')) {
        throw 'Snapshot publication did not recover after the reader closed.'
    }
} finally {
    [IO.File]::Delete($lobby.Action)
    [IO.File]::Delete($lobby.State)
    [IO.File]::Delete($lobby.State + '.next')
    $fixture.Delete()
}
Write-Host 'dps-meter lobby companion tests passed'
