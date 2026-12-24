param(
    [Parameter(Mandatory)][string]$Port,
    [ValidateRange(1, 256)][int]$BlockSize = 64
)

$ErrorActionPreference = 'Stop'
$uart = [System.IO.Ports.SerialPort]::new($Port, 115200, 'None', 8, 'One')
$uart.ReadTimeout = 2000
$uart.WriteTimeout = 2000
try {
    $uart.Open()
    $uart.DiscardInBuffer()
    [byte[]]$data = 0..255
    for ($offset = 0; $offset -lt $data.Length; $offset += $BlockSize) {
        $count = [Math]::Min($BlockSize, $data.Length - $offset)
        $uart.Write($data, $offset, $count)
        for ($i = $offset; $i -lt $offset + $count; $i++) {
            $expected = if ($i -ge 97 -and $i -le 122) { $i - 32 } else { $i }
            $actual = $uart.ReadByte()
            if ($actual -ne $expected) {
                throw ("Sent {0:X2}, expected {1:X2}, got {2:X2}" -f $i, $expected, $actual)
            }
        }
    }
    Start-Sleep -Milliseconds 100
    if ($uart.BytesToRead) { throw 'Unexpected extra bytes' }
    Write-Output "PASS $Port 115200 8N1, 256 bytes, block size $BlockSize"
} finally {
    $uart.Dispose()
}
