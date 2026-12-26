#requires -Version 5.1

function Get-SeedeepsForwarder([string]$Path) {
    $expected = '2B75065870A9D11478F8EBCEAE95D4B76274F860FEC96786E8077FDCBEC8D0D9'
    $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($item -and !$item.PSIsContainer -and !($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
        (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash -eq $expected) {
        return $item.FullName
    }
}
